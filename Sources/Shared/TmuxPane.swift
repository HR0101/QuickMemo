import Darwin
import Foundation

/// 動いている tmux のサーバー．
public struct TmuxServer: Codable, Sendable, Hashable {
    public var socketPath: String
    public var pid: pid_t

    public init(socketPath: String, pid: pid_t) {
        self.socketPath = socketPath
        self.pid = pid
    }

    /// `/tmp` と `/private/tmp` のように，同じソケットを違う書き方で指していても，同じサーバーとして扱う．
    static func resolvedSocketPath(_ path: String) -> String {
        guard let pointer = realpath(path, nil) else { return path }
        defer { free(pointer) }
        return String(cString: pointer)
    }
}

/// tmux のペイン．ペインの番号はサーバーごとに振られ，サーバーを起動し直すと再利用されるため，サーバーと組み合わせて識別する．
public struct TmuxPane: Codable, Sendable, Hashable {
    private static let separator: Character = ":"

    public var server: TmuxServer
    /// `%3` のような，ペインを閉じるまで変わらない番号．
    public var paneID: String

    public init?(server: TmuxServer, paneID: String) {
        guard server.pid > 1, server.socketPath.hasPrefix("/"), Self.isPaneID(paneID) else { return nil }
        self.server = server
        self.paneID = paneID
    }

    /// tmux がペインで動くプログラムに渡す環境変数から作る．`TMUX` は「ソケットの場所,サーバーの PID,セッションの番号」．
    public init?(environment: [String: String]) {
        guard let value = environment["TMUX"], let paneID = environment["TMUX_PANE"] else { return nil }
        // ソケットの場所にもカンマが入ることがあるため，後ろから分ける．
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        let trailingCount = 2
        guard parts.count > trailingCount, let pid = pid_t(parts[parts.count - trailingCount]) else { return nil }
        let socketPath = TmuxServer.resolvedSocketPath(parts.dropLast(trailingCount).joined(separator: ","))
        self.init(server: TmuxServer(socketPath: socketPath, pid: pid), paneID: paneID)
    }

    /// 番号だけの ID など，サーバーが分からないものは nil．
    public init?(contextID: String) {
        guard let value = TerminalContextID.value(of: contextID, prefix: TerminalContextID.tmuxPrefix) else { return nil }
        let partCount = 3
        let parts = value.split(separator: Self.separator, maxSplits: partCount - 1, omittingEmptySubsequences: false)
        guard parts.count == partCount, let pid = pid_t(parts[0]) else { return nil }
        self.init(server: TmuxServer(socketPath: String(parts[2]), pid: pid), paneID: String(parts[1]))
    }

    public var contextID: String {
        TerminalContextID.tmuxPrefix
            + [String(server.pid), paneID, server.socketPath].joined(separator: String(Self.separator))
    }

    /// 環境変数は，tmux の中から起動した別のアプリにも引き継がれる．本当に tmux の中にいるかは，親をたどって確かめる．
    public func contains(_ pid: pid_t) -> Bool {
        ProcessIdentity.ancestors(of: pid).contains(server.pid)
    }

    private static func isPaneID(_ text: String) -> Bool {
        let digits = text.dropFirst()
        return text.hasPrefix("%") && !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
