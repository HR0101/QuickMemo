import AppKit
import Foundation

/// 端末で表示している tmux のペインを調べた結果．
enum TmuxLookup: Sendable {
    case pane(TmuxPaneState)
    /// 端末の前面で tmux が動いていない．
    case notRunning
    case failed
}

/// tmux への問い合わせを，1 つのキューで順に行う．
final class TmuxWorker: @unchecked Sendable {
    /// 表示しているペインを調べ直す間隔（秒）．ターミナルを調べるたびに tmux を起動しないようにする．
    private static let refreshInterval: TimeInterval = 0.5

    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.tmux", qos: .userInitiated)
    /// 最後に調べた結果．キューの中だけで使う．
    private var latest: (client: TmuxClient, state: TmuxPaneState, uptime: TimeInterval)?

    func lookUpVisiblePane(clientTTY: String, completion: @escaping @Sendable (TmuxLookup) -> Void) {
        queue.async { [self] in
            completion(visiblePane(clientTTY: clientTTY))
        }
    }

    private func visiblePane(clientTTY: String) -> TmuxLookup {
        guard let client = TmuxClient(ttyPath: clientTTY) else {
            latest = nil
            return .notRunning
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        if let latest, latest.client == client, uptime - latest.uptime < Self.refreshInterval {
            return .pane(latest.state)
        }
        guard let state = TmuxCLI.visiblePane(of: client) else {
            latest = nil
            return .failed
        }
        latest = (client, state, uptime)
        return .pane(state)
    }

    func queryState(of pane: TmuxPane, completion: @escaping @Sendable (TmuxPaneState?) -> Void) {
        queue.async {
            completion(TmuxCLI.state(of: pane))
        }
    }

    /// - Parameter completion: 送った結果と，送った後のペインの状態．
    func sendText(
        _ text: String, to pane: TmuxPane, submitKey: SubmitKey?, showsPane: Bool,
        completion: @escaping @Sendable (TerminalSendOutcome, TmuxPaneState?) -> Void
    ) {
        queue.async { [self] in
            let outcome = TmuxCLI.send(
                text, to: pane, submitKeys: submitKey.map { SubmitKeys(setting: $0) }, showsPane: showsPane
            )
            // 送ると，表示しているペインが変わることがある．
            latest = nil
            completion(outcome, TmuxCLI.state(of: pane))
        }
    }

    func readScreen(of pane: TmuxPane, completion: @escaping @Sendable (String?) -> Void) {
        queue.async {
            completion(TmuxCLI.screen(of: pane))
        }
    }

    /// 開いているペインのメモ ID と端末．1 つでも答えないサーバーがあれば nil を返す．
    func listPanes(on servers: Set<TmuxServer>, completion: @escaping @Sendable ([String: Set<String>]?) -> Void) {
        queue.async {
            var tabs: [String: Set<String>] = [:]
            for server in servers {
                guard let panes = TmuxCLI.openPanes(on: server) else {
                    completion(nil)
                    return
                }
                for (paneID, ttyPath) in panes {
                    guard let pane = TmuxPane(server: server, paneID: paneID) else { continue }
                    tabs[pane.contextID] = [ttyPath]
                }
            }
            completion(tabs)
        }
    }
}

/// tmux の画面を表示しているアプリ．
@MainActor
enum TmuxHost {
    /// クライアントを起動したアプリを，親のプロセスをたどって探す．
    static func application(ofClient pid: pid_t) -> NSRunningApplication? {
        let ancestors = ProcessIdentity.ancestors(of: pid)
        for ancestor in ancestors {
            if let app = NSRunningApplication(processIdentifier: ancestor), app.activationPolicy == .regular { return app }
        }
        // 端末を，アプリの中にある別のプログラムが動かしていることがある．
        let paths = ancestors.compactMap(ProcessFiles.executablePath(of:))
        return NSWorkspace.shared.runningApplications.first { app in
            guard app.activationPolicy == .regular, let folder = app.bundleURL?.path else { return false }
            return paths.contains { $0.hasPrefix(folder + "/") }
        }
    }
}
