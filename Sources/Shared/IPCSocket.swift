import Darwin
import Foundation

public enum IPCSocketError: Error, LocalizedError {
    case socketPathTooLong(String)
    case insecureDirectory(String)
    case socketCreateFailed(Int32)
    case bindFailed(Int32)
    case listenFailed(Int32)
    case connectFailed(Int32)
    case ioFailed(String)
    case invalidResponse
    case untrustedPeer
    /// 依頼は届いたが，時間内に返事がない．
    case noResponse
    /// 1 回のやり取りの上限を超えている．
    case tooLarge

    /// QuickMemo が起動していないか．サンドボックスなどで止められたときは含まない．
    public var isNotRunning: Bool {
        switch self {
        case .connectFailed(let code): return code == ENOENT || code == ECONNREFUSED
        default: return false
        }
    }

    /// AI CLI のサンドボックスなどで，通信を止められたか．
    public var isBlocked: Bool {
        switch self {
        case .connectFailed(let code), .socketCreateFailed(let code): return code == EPERM || code == EACCES
        default: return false
        }
    }

    private static func systemFailure(_ name: String, _ code: Int32) -> String {
        let reason = String(cString: strerror(code))
        return L10n.tr(ja: "QuickMemo との通信に失敗しました（\(name): \(reason)）", en: "\(name) failed: \(reason)")
    }

    public var errorDescription: String? {
        switch self {
        case _ where isBlocked:
            return L10n.tr(
                ja: "QuickMemo への接続が止められました．AI CLI などのサンドボックスの中では使えないことがあります",
                en: "The connection to QuickMemo was blocked. It may not be available inside a sandbox, such as an AI CLI's"
            )
        case .socketPathTooLong(let path):
            return L10n.tr(ja: "通信に使うファイルのパスが長すぎます: \(path)", en: "Socket path too long: \(path)")
        case .insecureDirectory(let path):
            return L10n.tr(
                ja: "通信に使うフォルダの持ち主か権限が正しくありません: \(path)",
                en: "Socket directory is insecure or not owned by current user: \(path)"
            )
        case .socketCreateFailed(let code):
            return Self.systemFailure("socket()", code)
        case .bindFailed(let code):
            return Self.systemFailure("bind()", code)
        case .listenFailed(let code):
            return Self.systemFailure("listen()", code)
        case .connectFailed(let code):
            return Self.systemFailure("connect()", code)
        case .ioFailed(let detail):
            return L10n.tr(ja: "QuickMemo との通信に失敗しました: \(detail)", en: "Socket I/O error: \(detail)")
        case .invalidResponse:
            return L10n.tr(ja: "QuickMemo の返事を読み取れません", en: "Invalid IPC response")
        case .untrustedPeer:
            return L10n.tr(
                ja: "通信の相手が，ほかのユーザーのプログラムです", en: "The other end of the socket belongs to another user"
            )
        case .noResponse:
            return L10n.tr(
                ja: "QuickMemo から返事がありません．macOS の許可の画面が出ていないか確認してください",
                en: "QuickMemo did not answer. Check whether macOS is asking for permission"
            )
        case .tooLarge:
            let limit = IPCLimits.maxMessageBytes / 1024
            return L10n.tr(
                ja: "一度に扱える大きさ（\(limit) KB）を超えています．文章を分けるか，--page でページを選んでください",
                en: "This is over the \(limit) KB limit for one command. Split the text, or choose a page with --page"
            )
        }
    }
}

public enum IPCLimits {
    /// 1 回の依頼と返事の上限．JSON にしたときの大きさで数える．
    public static let maxMessageBytes = 1_048_576
}

private func makeUnixAddress(path: String) throws -> sockaddr_un {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let pathBytes = Array(path.utf8CString)
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard pathBytes.count <= maxLen else {
        throw IPCSocketError.socketPathTooLong(path)
    }
    withUnsafeMutableBytes(of: &addr.sun_path) { dst in
        pathBytes.withUnsafeBytes { src in
            dst.copyMemory(from: src)
        }
    }
    return addr
}

private func setNoSigPipe(_ fd: Int32) {
    var on: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
}

private func setCloseOnExec(_ fd: Int32) {
    let flags = fcntl(fd, F_GETFD)
    if flags >= 0 {
        _ = fcntl(fd, F_SETFD, flags | FD_CLOEXEC)
    }
}

private func setSocketTimeouts(_ fd: Int32, milliseconds: Int) {
    var tv = timeval(
        tv_sec: milliseconds / 1000,
        tv_usec: __darwin_suseconds_t((milliseconds % 1000) * 1000)
    )
    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
}

/// 接続の相手が，指定したユーザのプロセスか．
private func isPeer(_ fd: Int32, ownedBy uid: uid_t) -> Bool {
    var peerUID = uid_t()
    var peerGID = gid_t()
    return getpeereid(fd, &peerUID, &peerGID) == 0 && peerUID == uid
}

public func ensureSecureSocketDirectory(_ dirPath: String) throws {
    let fm = FileManager.default
    var st = stat()
    if lstat(dirPath, &st) == 0 {
        let isDir = (st.st_mode & S_IFMT) == S_IFDIR
        if !isDir || st.st_uid != getuid() {
            throw IPCSocketError.insecureDirectory(dirPath)
        }
        _ = chmod(dirPath, 0o700)
        return
    }
    try fm.createDirectory(
        atPath: dirPath,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
    )
    if lstat(dirPath, &st) != 0 || (st.st_mode & S_IFMT) != S_IFDIR || st.st_uid != getuid() {
        throw IPCSocketError.insecureDirectory(dirPath)
    }
}

public final class IPCClient: Sendable {
    public let socketPath: String
    private let trustedUID: uid_t

    public init(socketPath: String = QuickMemoPaths.socketPath(), trustedUID: uid_t = getuid()) {
        self.socketPath = socketPath
        self.trustedUID = trustedUID
    }

    public func send(_ request: IPCRequest, timeoutMs: Int = 1500) throws -> IPCResponse {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw IPCSocketError.socketCreateFailed(errno)
        }
        defer { Darwin.close(fd) }

        setNoSigPipe(fd)
        setCloseOnExec(fd)
        setSocketTimeouts(fd, milliseconds: timeoutMs)

        var addr = try makeUnixAddress(path: socketPath)
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else {
            throw IPCSocketError.connectFailed(errno)
        }
        // 別のユーザが用意した通信先に，メモの内容を渡さない．
        guard isPeer(fd, ownedBy: trustedUID) else {
            throw IPCSocketError.untrustedPeer
        }

        let encoder = JSONEncoder()
        var payload = try encoder.encode(request)
        payload.append(0x0A) // newline delimiter
        guard payload.count <= IPCLimits.maxMessageBytes else { throw IPCSocketError.tooLarge }

        try payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var offset = 0
            while offset < rawBuf.count {
                let written = Darwin.write(fd, base.advanced(by: offset), rawBuf.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw IPCSocketError.ioFailed("write failed: \(String(cString: strerror(errno)))")
                }
                offset += written
            }
        }

        var responseData = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            guard responseData.count < IPCLimits.maxMessageBytes else { throw IPCSocketError.tooLarge }
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { throw IPCSocketError.noResponse }
                throw IPCSocketError.ioFailed("read failed: \(String(cString: strerror(errno)))")
            }
            if n == 0 {
                break
            }
            if let newlineIdx = buffer[0..<n].firstIndex(of: 0x0A) {
                responseData.append(contentsOf: buffer[0..<newlineIdx])
                break
            }
            responseData.append(contentsOf: buffer[0..<n])
        }

        guard !responseData.isEmpty else {
            throw IPCSocketError.invalidResponse
        }
        return try JSONDecoder().decode(IPCResponse.self, from: responseData)
    }

    public func isServerReachable() -> Bool {
        do {
            let resp = try send(IPCRequest(command: .ping), timeoutMs: 300)
            return resp.ok
        } catch {
            return false
        }
    }

    /// 起動しているか．返事が遅いだけのときも true を返す．通信を止められたときは，起動しているか分からないため失敗する．
    public func isServerRunning() throws -> Bool {
        do {
            _ = try send(IPCRequest(command: .ping), timeoutMs: 300)
            return true
        } catch let error as IPCSocketError where error.isNotRunning {
            return false
        } catch let error as IPCSocketError where error.isBlocked {
            throw error
        } catch {
            return true
        }
    }

    /// 起動した直後のアプリが受け付けを始めるのを待って送る．
    /// 一度届いた依頼は，返事がなくても後で実行されるため，送り直さない．
    public func sendWhenReady(
        _ request: IPCRequest, readyTimeout: TimeInterval, responseTimeoutMs: Int
    ) throws -> IPCResponse {
        let deadline = Date().addingTimeInterval(readyTimeout)
        while true {
            do {
                return try send(request, timeoutMs: responseTimeoutMs)
            } catch let error as IPCSocketError where error.isNotRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: Self.retryInterval)
            }
        }
    }

    /// 起動を待つ間に，つなぎ直す間隔（秒）．
    private static let retryInterval: TimeInterval = 0.025
}

public final class IPCServer: @unchecked Sendable {
    public typealias RequestHandler = @Sendable (IPCRequest, @escaping @Sendable (IPCResponse) -> Void) -> Void

    public let socketPath: String
    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.ipc", qos: .userInitiated)
    private var serverFD: Int32 = -1
    private var readSource: DispatchSourceRead?
    private let trustedUID: uid_t
    private let handler: RequestHandler

    public init(
        socketPath: String = QuickMemoPaths.socketPath(),
        trustedUID: uid_t = getuid(),
        handler: @escaping RequestHandler
    ) {
        self.socketPath = socketPath
        self.trustedUID = trustedUID
        self.handler = handler
    }

    deinit {
        stop()
    }

    public func start() throws {
        let dirPath = (socketPath as NSString).deletingLastPathComponent
        try ensureSecureSocketDirectory(dirPath)

        _ = Darwin.unlink(socketPath)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw IPCSocketError.socketCreateFailed(errno)
        }

        setNoSigPipe(fd)
        setCloseOnExec(fd)

        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = try makeUnixAddress(path: socketPath)
        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRes == 0 else {
            let err = errno
            Darwin.close(fd)
            throw IPCSocketError.bindFailed(err)
        }

        _ = chmod(socketPath, 0o600)

        var boundStat = stat()
        let hasStat = lstat(socketPath, &boundStat) == 0
        let boundDev = boundStat.st_dev
        let boundIno = boundStat.st_ino

        guard Darwin.listen(fd, 16) == 0 else {
            let err = errno
            Darwin.close(fd)
            _ = Darwin.unlink(socketPath)
            throw IPCSocketError.listenFailed(err)
        }

        serverFD = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptPendingConnections()
        }
        source.setCancelHandler { [fd, socketPath, hasStat, boundDev, boundIno] in
            Darwin.close(fd)
            if hasStat {
                var currentStat = stat()
                if lstat(socketPath, &currentStat) == 0,
                   currentStat.st_dev == boundDev,
                   currentStat.st_ino == boundIno {
                    _ = Darwin.unlink(socketPath)
                }
            }
        }
        readSource = source
        source.resume()
    }

    public func stop() {
        if let source = readSource {
            readSource = nil
            source.cancel()
        } else if serverFD >= 0 {
            Darwin.close(serverFD)
            _ = Darwin.unlink(socketPath)
        }
        serverFD = -1
    }

    private func acceptPendingConnections() {
        guard serverFD >= 0 else { return }
        while true {
            var clientAddr = sockaddr_un()
            var clientLen = socklen_t(MemoryLayout<sockaddr_un>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.accept(serverFD, sa, &clientLen)
                }
            }
            if clientFD < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    break
                }
                if errno == EINTR {
                    continue
                }
                break
            }
            handleClient(clientFD)
        }
    }

    private func handleClient(_ clientFD: Int32) {
        guard isPeer(clientFD, ownedBy: trustedUID) else {
            Darwin.close(clientFD)
            return
        }
        setNoSigPipe(clientFD)
        setCloseOnExec(clientFD)
        // Ensure accepted socket is blocking (on macOS accept may inherit or not, explicitly clear O_NONBLOCK)
        let flags = fcntl(clientFD, F_GETFL)
        if flags >= 0 {
            _ = fcntl(clientFD, F_SETFL, flags & ~O_NONBLOCK)
        }
        setSocketTimeouts(clientFD, milliseconds: 1000)

        DispatchQueue.global(qos: .userInitiated).async { [handler] in
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            var foundNewline = false
            while data.count < IPCLimits.maxMessageBytes {
                let n = Darwin.read(clientFD, &buffer, buffer.count)
                if n < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if n == 0 {
                    break
                }
                if let nl = buffer[0..<n].firstIndex(of: 0x0A) {
                    data.append(contentsOf: buffer[0..<nl])
                    foundNewline = true
                    break
                }
                data.append(contentsOf: buffer[0..<n])
            }

            let respond: @Sendable (IPCResponse) -> Void = { response in
                defer { Darwin.close(clientFD) }
                guard var encoded = try? JSONEncoder().encode(response) else { return }
                encoded.append(0x0A)
                if encoded.count > IPCLimits.maxMessageBytes {
                    let refusal = IPCResponse(ok: false, message: IPCSocketError.tooLarge.errorDescription)
                    guard let short = try? JSONEncoder().encode(refusal) else { return }
                    encoded = short + [0x0A]
                }
                encoded.withUnsafeBytes { rawBuf in
                    guard let base = rawBuf.baseAddress else { return }
                    var offset = 0
                    while offset < rawBuf.count {
                        let written = Darwin.write(clientFD, base.advanced(by: offset), rawBuf.count - offset)
                        if written < 0 {
                            if errno == EINTR { continue }
                            break
                        }
                        offset += written
                    }
                }
            }

            guard foundNewline || !data.isEmpty,
                  let request = try? JSONDecoder().decode(IPCRequest.self, from: data)
            else {
                respond(IPCResponse(ok: false, message: IPCResponse.unknownRequestMessage))
                return
            }

            handler(request, respond)
        }
    }
}
