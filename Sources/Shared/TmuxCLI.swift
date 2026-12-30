import Darwin
import Foundation

/// 端末に tmux の画面を表示しているプログラム（tmux のクライアント）．
public struct TmuxClient: Sendable, Equatable {
    private static let programName = "tmux"

    public var ttyPath: String
    public var executablePath: String
    public var socketPath: String

    /// 端末の前面で tmux が動いていなければ nil．
    public init?(ttyPath: String) {
        guard let program = TTYFolder.foregroundProgram(ttyPath: ttyPath), program.name == Self.programName,
              let executablePath = ProcessFiles.executablePath(of: program.pid),
              let socketPath = ProcessFiles.connectedSocketPath(of: program.pid)
        else { return nil }
        self.ttyPath = ttyPath
        self.executablePath = executablePath
        self.socketPath = TmuxServer.resolvedSocketPath(socketPath)
    }
}

/// tmux に尋ねた，ペインの今の状態．
public struct TmuxPaneState: Sendable, Equatable {
    public var pane: TmuxPane
    /// ペインの中の端末．
    public var ttyPath: String
    /// `作業:1.0 vim` のような，tmux での場所と名前．
    public var label: String
    /// ペインを表示している tmux のクライアント．表示されていなければ nil．
    public var clientPID: pid_t?
    public var clientTTY: String?
}

/// `tmux` コマンドの呼び出し．利用者の tmux の設定は変えず，フックも登録しない．
public enum TmuxCLI {
    private static let queryTimeout: TimeInterval = 1
    private static let sendTimeout: TimeInterval = 5
    /// 貼り付けの一部として扱われないように，Enter を押すまで待つ時間（秒）．
    private static let submitDelay: TimeInterval = 0.05
    /// tmux のコマンドの引数には長さの上限（約 16 KB）がある．超えそうな文章は標準入力で渡す．
    static let maxKeyBytes = 8_000
    /// Homebrew で更新すると，動いているサーバーのプログラムは消えることがある．
    private static let fallbackPaths = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/opt/local/bin/tmux"]

    private static let labelFormat = "#{session_name}:#{window_index}.#{pane_index} "
        + "#{?#{||:#{==:#{pane_title},},#{==:#{pane_title},#{host}}},#{window_name},#{pane_title}}"

    // MARK: - 問い合わせ

    /// クライアントが表示しているペイン．tmux が応答しなければ nil．
    public static func visiblePane(of client: TmuxClient) -> TmuxPaneState? {
        let format = "#{client_tty} #{client_pid} #{pid} #{pane_id} #{pane_tty} \(labelFormat)"
        let output = run(client.executablePath, client.socketPath, ["list-clients", "-F", format], timeout: queryTimeout)
        return output.flatMap { parseVisiblePane($0, clientTTY: client.ttyPath, socketPath: client.socketPath) }
    }

    static func parseVisiblePane(_ output: String, clientTTY: String, socketPath: String) -> TmuxPaneState? {
        for line in output.split(separator: "\n") {
            guard let (fields, label) = split(line, count: 5), fields[0] == clientTTY, let serverPID = pid_t(fields[2]),
                  let pane = TmuxPane(server: TmuxServer(socketPath: socketPath, pid: serverPID), paneID: fields[3])
            else { continue }
            return TmuxPaneState(
                pane: pane, ttyPath: fields[4], label: label, clientPID: pid_t(fields[1]), clientTTY: clientTTY
            )
        }
        return nil
    }

    /// ペインの今の状態．閉じられているか，tmux が応答しなければ nil．
    public static func state(of pane: TmuxPane) -> TmuxPaneState? {
        guard let details = details(of: pane) else { return nil }
        let client = latestClient(showing: pane)
        return TmuxPaneState(
            pane: pane, ttyPath: details.ttyPath, label: details.label, clientPID: client?.pid, clientTTY: client?.ttyPath
        )
    }

    /// 開いているペインの番号と端末．
    public static func openPanes(on server: TmuxServer) -> [String: String]? {
        guard let output = run(server, ["list-panes", "-a", "-F", "#{pane_id} #{pane_tty}"], timeout: queryTimeout) else {
            return nil
        }
        return parseOpenPanes(output)
    }

    /// 一部でも読み取れなければ，閉じたペインと取り違えないよう nil を返す．
    static func parseOpenPanes(_ output: String) -> [String: String]? {
        var panes: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 2 else { return nil }
            panes[fields[0]] = fields[1]
        }
        return panes
    }

    /// 画面と，その少し前までの出力．
    public static func screen(of pane: TmuxPane) -> String? {
        guard details(of: pane) != nil else { return nil }
        let start = "-\(TerminalOutput.lineLimit)"
        return run(pane.server, ["capture-pane", "-p", "-J", "-S", start, "-t", pane.paneID], timeout: queryTimeout)
    }

    // MARK: - 送信

    /// ペインに貼り付け，必要なら送信するキーを押す．ペインが見つからなければ，何も送らず false を返す．
    /// - Parameters:
    ///   - submitKeys: 送信するときに押すキー．貼り付けるだけなら nil．
    ///   - showsPane: 送ったペインを表示するか．
    public static func send(
        _ text: String, to pane: TmuxPane, submitKeys: SubmitKeys?, showsPane: Bool = true
    ) -> TerminalSendOutcome {
        guard let details = details(of: pane), !details.isDead else { return .failed }
        // 貼り付けた後に失敗すると二重に送ることになるため，押すキーは先に決める．
        let key = submitKeys.map { keys in
            keys.key(for: TTYFolder.foregroundProgram(ttyPath: details.ttyPath).flatMap { AgentCLI.running(as: $0.pid) })
        }
        if details.isInMode {
            // 過去の出力を見ている間は，文字がその画面の操作として働いてしまうため，先に閉じる．
            guard run(pane.server, ["copy-mode", "-q", "-t", pane.paneID], timeout: queryTimeout) != nil else { return .failed }
        }
        guard paste(text, to: pane) else { return .failed }
        if showsPane, !details.isActive {
            // 表示を切り替えられなくても，文章は届いている．
            _ = run(pane.server, ["select-window", "-t", pane.paneID], timeout: queryTimeout)
            _ = run(pane.server, ["select-pane", "-t", pane.paneID], timeout: queryTimeout)
        }
        guard let key else { return .sent }
        Thread.sleep(forTimeInterval: submitDelay)
        let isSubmitted = run(pane.server, keyArguments(key, paneID: pane.paneID), timeout: sendTimeout) != nil
        return isSubmitted ? .sent : .pastedOnly
    }

    private static func paste(_ text: String, to pane: TmuxPane) -> Bool {
        if let arguments = literalArguments(text, paneID: pane.paneID) {
            return run(pane.server, arguments, timeout: sendTimeout) != nil
        }
        // 複数行は，改行のたびに実行されないように，貼り付けとして届ける．利用者がコピーした文字は変えない．
        let buffer = "quickmemo-\(UUID().uuidString)"
        guard run(pane.server, ["load-buffer", "-b", buffer, "-"], input: text, timeout: sendTimeout) != nil else {
            return false
        }
        if run(pane.server, ["paste-buffer", "-d", "-p", "-b", buffer, "-t", pane.paneID], timeout: sendTimeout) != nil {
            return true
        }
        _ = run(pane.server, ["delete-buffer", "-b", buffer], timeout: queryTimeout)
        return false
    }

    /// 1 行の短い文章を，そのまま入力する引数．それ以外は nil．
    static func literalArguments(_ text: String, paneID: String) -> [String]? {
        guard !text.isEmpty, !text.contains(where: \.isNewline), text.utf8.count <= maxKeyBytes else { return nil }
        // 末尾の `;` は，tmux のコマンドの区切りとして取り除かれる．
        let escaped = text.hasSuffix(";") ? text.dropLast() + "\\;" : text
        return ["send-keys", "-l", "-t", paneID, "--", escaped]
    }

    static func keyArguments(_ key: EnterKey, paneID: String) -> [String] {
        guard let code = key.controlSequence else { return ["send-keys", "-t", paneID, "Enter"] }
        // tmux の設定によっては `C-Enter` が Enter になるため，キーを表す文字列を直接送る．
        let bytes = "\u{1b}[\(code)".utf8.map { String($0, radix: 16) }
        return ["send-keys", "-t", paneID, "-H"] + bytes
    }

    // MARK: - ペインとクライアント

    struct Details: Equatable {
        /// プログラムが終わった後も，画面だけが残っているか．
        var isDead: Bool
        /// 過去の出力を見る画面など，入力がプログラムに届かない状態か．
        var isInMode: Bool
        /// ウインドウの中で選ばれているか．
        var isActive: Bool
        var ttyPath: String
        var label: String
    }

    private static func details(of pane: TmuxPane) -> Details? {
        let format = "#{pid} #{pane_dead} #{pane_in_mode} #{&&:#{window_active},#{pane_active}} #{pane_tty} \(labelFormat)"
        let arguments = ["list-panes", "-a", "-f", "#{==:#{pane_id},\(pane.paneID)}", "-F", format]
        return run(pane.server, arguments, timeout: queryTimeout).flatMap { parseDetails($0, serverPID: pane.server.pid) }
    }

    /// 同じソケットで別のサーバーが動いていれば，同じ番号の別のペインなので nil を返す．
    static func parseDetails(_ output: String, serverPID: pid_t) -> Details? {
        guard let line = output.split(separator: "\n").first, let (fields, label) = split(line, count: 5),
              pid_t(fields[0]) == serverPID
        else { return nil }
        let isOn = fields[1...3].map { $0 != "0" }
        return Details(isDead: isOn[0], isInMode: isOn[1], isActive: isOn[2], ttyPath: fields[4], label: label)
    }

    private static func latestClient(showing pane: TmuxPane) -> (pid: pid_t, ttyPath: String)? {
        let format = "#{pane_id} #{client_activity} #{client_pid} #{client_tty}"
        return run(pane.server, ["list-clients", "-F", format], timeout: queryTimeout)
            .flatMap { parseLatestClient($0, paneID: pane.paneID) }
    }

    /// 同じペインを複数の端末で表示していれば，最後に操作したもの．
    static func parseLatestClient(_ output: String, paneID: String) -> (pid: pid_t, ttyPath: String)? {
        output.split(separator: "\n")
            .compactMap { line -> (activity: Int, pid: pid_t, ttyPath: String)? in
                guard let (fields, ttyPath) = split(line, count: 3), fields[0] == paneID, let activity = Int(fields[1]),
                      let pid = pid_t(fields[2])
                else { return nil }
                return (activity, pid, ttyPath)
            }
            .max { $0.activity < $1.activity }
            .map { ($0.pid, $0.ttyPath) }
    }

    /// 空白で区切った項目と，空白を含むことがある残り．
    private static func split(_ line: Substring, count: Int) -> (fields: [String], rest: String)? {
        let parts = line.split(separator: " ", maxSplits: count, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == count + 1 else { return nil }
        return (Array(parts.dropLast()), parts[count])
    }

    // MARK: - 実行

    /// サーバーと版をそろえるため，サーバーと同じプログラムを使う．
    private static func executablePath(for server: TmuxServer) -> String? {
        guard TTYFolder.name(of: server.pid) == "tmux", ProcessIdentity.isOwnedByCurrentUser(server.pid) else { return nil }
        let candidates = [ProcessFiles.executablePath(of: server.pid)].compactMap { $0 } + fallbackPaths
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func run(
        _ server: TmuxServer, _ arguments: [String], input: String? = nil, timeout: TimeInterval
    ) -> String? {
        executablePath(for: server).flatMap { run($0, server.socketPath, arguments, input: input, timeout: timeout) }
    }

    /// 失敗したときと，時間内に終わらなかったときは nil．
    private static func run(
        _ executablePath: String, _ socketPath: String, _ arguments: [String], input: String? = nil, timeout: TimeInterval
    ) -> String? {
        // `-u` がないと，言語の設定がない環境で日本語が `_` に置き換わる．
        let output = ProcessRunner.run(
            executablePath: executablePath, arguments: ["-u", "-S", socketPath] + arguments, standardInput: input,
            timeout: timeout
        )
        guard let output, output.succeeded else { return nil }
        return String(data: output.standardOutput, encoding: .utf8)
    }
}

/// 動いているプログラムが使っているファイル．
public enum ProcessFiles {
    public static func executablePath(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    /// 接続している Unix ドメインソケットの場所．
    static func connectedSocketPath(of pid: pid_t) -> String? {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return nil }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, Int32(descriptors.count * stride))
        guard used > 0 else { return nil }
        for descriptor in descriptors.prefix(Int(used) / stride) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let infoSize = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, infoSize) == infoSize,
                  info.psi.soi_family == AF_UNIX
            else { continue }
            let path = withUnsafeBytes(of: info.psi.soi_proto.pri_un.unsi_caddr.ua_sun.sun_path) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            if path.hasPrefix("/") { return path }
        }
        return nil
    }
}
