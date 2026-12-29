import AppKit
import CoreGraphics
import Foundation

enum TerminalSendResult: Sendable {
    case sent
    /// - Parameter isTemporary: 秘密の情報を含むため，しばらくすると消すか．
    case copiedToClipboardFallback(isTemporary: Bool)
    case failed(String)
}

/// ターミナルの文字を読み取った結果．
enum TerminalReadResult: Sendable {
    case read(TerminalOutput)
    /// 読み取る方法がないターミナル．
    case unsupported
    /// クリップボードの内容を元に戻せないため，読み取らなかった．
    case clipboardUnavailable
    case failed
}

enum TerminalObservation: Sendable {
    case terminal(
        bundleID: String,
        contextID: String,
        label: String,
        windowFrame: NSRect?
    )
    case otherApp
    case automationDenied(appName: String)
}

/// ターミナルに「今どのタブか」を問い合わせた結果．
private enum TabQueryResult: Sendable {
    case resolved(contextID: String, label: String, ttyPath: String? = nil)
    case noMatch
    case automationDenied
    case failed
}

private enum AppleScriptRunner {
    /// オートメーションの許可がないときのエラー番号（errAEEventNotPermitted）．
    static let notPermittedError = -1743

    enum Outcome {
        case success(NSAppleEventDescriptor)
        case automationDenied
        case failed
    }

    static func run(_ source: String) -> Outcome {
        guard let script = NSAppleScript(source: source) else { return .failed }
        return run(script)
    }

    static func run(_ script: NSAppleScript) -> Outcome {
        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        guard let errorInfo else { return .success(descriptor) }
        let code = errorInfo[NSAppleScript.errorNumber] as? Int
        return code == notPermittedError ? .automationDenied : .failed
    }

    /// 失敗したときは，空の一覧と区別できるよう nil を返す．
    static func runReturningStrings(_ source: String) -> [String]? {
        guard case .success(let descriptor) = run(source), descriptor.descriptorType == typeAEList else { return nil }
        guard descriptor.numberOfItems > 0 else { return [] }
        let values = (1...descriptor.numberOfItems).compactMap { descriptor.atIndex($0)?.stringValue }
        return values.count == descriptor.numberOfItems ? values : nil
    }

    static func runReturningString(_ source: String) -> String? {
        guard case .success(let descriptor) = run(source) else { return nil }
        return descriptor.stringValue
    }

    static func runReturningBool(_ source: String) -> Bool {
        guard case .success(let descriptor) = run(source) else { return false }
        return descriptor.booleanValue
    }
}

private final class GhosttyScriptWorker: @unchecked Sendable {
    private static let processQueryTimeout: TimeInterval = 1.0

    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.ghostty-ax", qos: .userInteractive)
    private var compiledScript: NSAppleScript?

    func queryActiveTab(completion: @escaping @Sendable (TabQueryResult) -> Void) {
        queue.async { [self] in
            completion(activeTab())
        }
    }

    /// TTY が一致するタブを探す．見つからない場合や，TTY を取得できない古い Ghostty では前面のタブを返す．
    func queryTab(ttyPath: String?, completion: @escaping @Sendable (TabQueryResult) -> Void) {
        queue.async { [self] in
            if let ttyPath,
               case .success(let descriptor) = AppleScriptRunner.run(TerminalScripts.ghosttyFindTab(ttyPath: ttyPath)),
               let found = Self.parseTab(descriptor, idIndex: 1)
            {
                completion(found)
                return
            }
            completion(activeTab())
        }
    }

    func listTabs(completion: @escaping @Sendable ([String]?) -> Void) {
        queue.async {
            completion(AppleScriptRunner.runReturningStrings(TerminalScripts.ghosttyOpenTabs))
        }
    }

    func sendText(
        _ text: String,
        tabID: String,
        submitKey: SubmitKey?,
        activates: Bool,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        queue.async {
            // 貼り付けた後に失敗すると二重に送ることになるため，押すキーは先に決める．
            let key = submitKey.map { Self.resolve($0, tabID: tabID) }
            let source = TerminalScripts.ghosttySend(text: text, tabID: tabID, submitKey: key, activates: activates)
            completion(AppleScriptRunner.runReturningBool(source))
        }
    }

    /// 選択範囲を読み取る．なければ画面を読み取る．
    func readText(tabID: String, completion: @escaping @Sendable (TerminalOutput?) -> Void) {
        queue.async {
            for content in [GhosttyExport.Content.selection, .screen] {
                let export = GhosttyExport()
                // 選択範囲がなくても成功を返すことがあるため，書き出されたファイルがあるかで判断する．
                _ = AppleScriptRunner.runReturningBool(TerminalScripts.ghosttyExport(content, tabID: tabID))
                if let text = export.take(content) {
                    completion(TerminalOutput(text: text, isSelection: content == .selection))
                    return
                }
            }
            completion(nil)
        }
    }

    private static func resolve(_ key: SubmitKey, tabID: String) -> SubmitKey {
        key == .enter ? key : key.resolved(forCommand: foregroundCommand(tabID: tabID))
    }

    /// タブで動いているプログラムの名前．調べられなければ nil．
    private static func foregroundCommand(tabID: String) -> String? {
        let script = TerminalScripts.ghosttyForegroundProcess(tabID: tabID)
        guard case .success(let descriptor) = AppleScriptRunner.run(script), descriptor.int32Value > 0 else { return nil }
        let output = ProcessRunner.run(
            executablePath: "/bin/ps",
            arguments: ["-o", "comm=", "-p", String(descriptor.int32Value)],
            timeout: processQueryTimeout
        )
        guard let output, output.succeeded else { return nil }
        return String(data: output.standardOutput, encoding: .utf8)
    }

    private func activeTab() -> TabQueryResult {
        if compiledScript == nil {
            let script = NSAppleScript(source: TerminalScripts.ghosttyActiveTab)
            var compileErr: NSDictionary?
            script?.compileAndReturnError(&compileErr)
            compiledScript = script
        }

        guard let script = compiledScript else {
            return .failed
        }

        switch AppleScriptRunner.run(script) {
        case .automationDenied:
            return .automationDenied
        case .failed:
            // Recompile once in case Ghostty restarted
            compiledScript = nil
            return .failed
        case .success(let descriptor):
            if descriptor.numberOfItems == 0 {
                return .noMatch
            }
            return Self.parseTab(descriptor, idIndex: 2) ?? .failed
        }
    }

    private static func parseTab(_ descriptor: NSAppleEventDescriptor, idIndex: Int) -> TabQueryResult? {
        guard let tabID = descriptor.atIndex(idIndex)?.stringValue, !tabID.isEmpty else { return nil }
        let name = descriptor.atIndex(idIndex + 1)?.stringValue ?? "Ghostty"
        return .resolved(
            contextID: TerminalContextID.ghostty(tabID: tabID), label: name, ttyPath: descriptor.atIndex(idIndex + 2)?.stringValue
        )
    }
}

private final class OrcaQueryWorker: @unchecked Sendable {
    private static let queryTimeout: TimeInterval = 2.0
    /// 作業場所やタブが多くても，一覧の途中で切れないようにする件数．
    private static let queryLimit = "1000"
    private static let sendTimeout: TimeInterval = 5.0

    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.orca-cli", qos: .userInitiated)
    private let orcaBinaryPath: String?

    init() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "/Applications/Orca.app/Contents/Resources/bin/orca",
            "\(home)/Applications/Orca.app/Contents/Resources/bin/orca",
            "\(home)/.local/bin/orca",
            "/opt/homebrew/bin/orca",
            "/usr/local/bin/orca",
        ]
        self.orcaBinaryPath = candidates.first(where: { fm.isExecutableFile(atPath: $0) })
    }

    func queryActiveTab(completion: @escaping @Sendable (OrcaActiveTab?) -> Void) {
        queue.async { [self] in
            // `--worktree active` は画面ではなく実行時のフォルダで決まるため，表示中のワークスペースを先に調べる．
            if let worktrees = runQuery(["worktree", "ps", "--limit", Self.queryLimit, "--json"]),
               let worktreeID = OrcaLayoutParser.parseActiveWorktreeID(from: worktrees)
            {
                let layouts = runQuery([
                    "terminal", "list", "--limit", Self.queryLimit, "--include-visual-layouts", "--json",
                ])
                completion(layouts.flatMap { OrcaLayoutParser.parseActiveTab(from: $0, worktreeID: worktreeID) })
                return
            }
            // isActive を返さない Orca では，従来の方法を使う．
            let layouts = runQuery([
                "terminal", "list", "--worktree", "active", "--include-visual-layouts", "--json",
            ])
            completion(layouts.flatMap { OrcaLayoutParser.parseActiveTab(from: $0) })
        }
    }

    private func runQuery(_ arguments: [String]) -> Data? {
        guard let bin = orcaBinaryPath,
              let output = ProcessRunner.run(
                  executablePath: bin, arguments: arguments, timeout: Self.queryTimeout
              ),
              output.succeeded
        else {
            return nil
        }
        return output.standardOutput
    }

    func readScreen(handle: String, completion: @escaping @Sendable (String?) -> Void) {
        queue.async { [self] in
            completion(runQuery(OrcaCLI.readArguments(handle: handle)).flatMap(OrcaCLI.screenText(fromReadJSON:)))
        }
    }

    func sendText(handle: String, text: String, submit: Bool, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in
            guard let bin = orcaBinaryPath else {
                completion(false)
                return
            }

            let args = OrcaCLI.sendArguments(handle: handle, text: text, submit: submit)
            let output = ProcessRunner.run(executablePath: bin, arguments: args, timeout: Self.sendTimeout)
            completion(output?.succeeded == true)
        }
    }
}

private final class AppleTerminalScriptWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.apple-terminal", qos: .userInteractive)

    func queryTerminalApp(completion: @escaping @Sendable (TabQueryResult) -> Void) {
        query(
            TerminalScripts.terminalAppActiveTab,
            defaultLabel: "Terminal",
            makeContextID: TerminalContextID.tty,
            completion: completion
        )
    }

    func queryITerm2(completion: @escaping @Sendable (TabQueryResult) -> Void) {
        query(
            TerminalScripts.iTerm2ActiveSession,
            defaultLabel: "iTerm2",
            makeContextID: TerminalContextID.iTerm2(sessionID:),
            completion: completion
        )
    }

    func listTabs(_ source: String, completion: @escaping @Sendable ([String]?) -> Void) {
        queue.async {
            completion(AppleScriptRunner.runReturningStrings(source))
        }
    }

    func readText(_ source: String, completion: @escaping @Sendable (String?) -> Void) {
        queue.async {
            completion(AppleScriptRunner.runReturningString(source))
        }
    }

    func sendToITerm2(
        text: String,
        sessionID: String,
        submit: Bool,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        queue.async {
            let source = TerminalScripts.iTerm2Send(text: text, sessionID: sessionID, submit: submit)
            completion(AppleScriptRunner.runReturningBool(source))
        }
    }

    private func query(
        _ source: String,
        defaultLabel: String,
        makeContextID: @escaping @Sendable (String) -> String,
        completion: @escaping @Sendable (TabQueryResult) -> Void
    ) {
        queue.async {
            switch AppleScriptRunner.run(source) {
            case .automationDenied:
                completion(.automationDenied)
            case .failed:
                completion(.failed)
            case .success(let descriptor):
                guard let id = descriptor.atIndex(1)?.stringValue, !id.isEmpty else {
                    completion(.noMatch)
                    return
                }
                let name = descriptor.atIndex(2)?.stringValue ?? ""
                completion(.resolved(
                    contextID: makeContextID(id), label: name.isEmpty ? defaultLabel : name,
                    ttyPath: descriptor.atIndex(3)?.stringValue
                ))
            }
        }
    }
}

private final class WezTermWorker: @unchecked Sendable {
    private static let queryTimeout: TimeInterval = 1.5
    private static let sendTimeout: TimeInterval = 5.0
    private static let bundledCLIPath = "Contents/MacOS/wezterm"

    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.wezterm-cli", qos: .userInitiated)

    func listPanes(app: NSRunningApplication, completion: @escaping @Sendable ([Int: String]?) -> Void) {
        let pid = app.processIdentifier
        let cliPath = Self.cliPath(for: app)
        queue.async {
            guard let output = Self.run(cliPath, pid, ["cli", "list", "--format", "json"], Self.queryTimeout),
                  output.succeeded
            else {
                completion(nil)
                return
            }
            completion(WezTermCLI.paneTTYs(fromListJSON: output.standardOutput))
        }
    }

    func readText(paneID: Int, app: NSRunningApplication, completion: @escaping @Sendable (String?) -> Void) {
        let pid = app.processIdentifier
        let cliPath = Self.cliPath(for: app)
        queue.async {
            let output = Self.run(cliPath, pid, WezTermCLI.readArguments(paneID: paneID), Self.queryTimeout)
            guard let output, output.succeeded else {
                completion(nil)
                return
            }
            completion(String(decoding: output.standardOutput, as: UTF8.self))
        }
    }

    func queryFocusedPane(app: NSRunningApplication, completion: @escaping @Sendable (Int?) -> Void) {
        let pid = app.processIdentifier
        let cliPath = Self.cliPath(for: app)
        queue.async {
            guard let output = Self.run(cliPath, pid, ["cli", "list-clients", "--format", "json"], Self.queryTimeout),
                  output.succeeded
            else {
                completion(nil)
                return
            }
            completion(WezTermCLI.focusedPaneID(fromClientsJSON: output.standardOutput, guiPID: pid))
        }
    }

    func sendText(
        _ text: String,
        paneID: Int,
        submit: Bool,
        app: NSRunningApplication,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        let pid = app.processIdentifier
        let cliPath = Self.cliPath(for: app)
        queue.async {
            let target = ["cli", "send-text", "--pane-id", String(paneID)]
            let pasted = Self.run(cliPath, pid, target, Self.sendTimeout, input: text)?.succeeded == true
            guard pasted, submit else {
                completion(pasted)
                return
            }
            // Enter は貼り付けの一部として扱われないよう，別に送る．
            let entered = Self.run(cliPath, pid, target + ["--no-paste"], Self.sendTimeout, input: "\r")
            completion(entered?.succeeded == true)
        }
    }

    private static func cliPath(for app: NSRunningApplication) -> String? {
        app.bundleURL?.appendingPathComponent(bundledCLIPath).path
    }

    private static func run(
        _ cliPath: String?,
        _ guiPID: pid_t,
        _ arguments: [String],
        _ timeout: TimeInterval,
        input: String? = nil
    ) -> ProcessRunner.Output? {
        guard let cliPath else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ProcessRunner.run(
            executablePath: cliPath,
            arguments: arguments,
            extraEnvironment: ["WEZTERM_UNIX_SOCKET": WezTermCLI.socketPath(homeDirectory: home, guiPID: guiPID)],
            standardInput: input,
            timeout: timeout
        )
    }
}

@MainActor
final class TerminalContextWatcher {
    private let ghosttyWorker = GhosttyScriptWorker()
    private let orcaWorker = OrcaQueryWorker()
    private let appleScriptWorker = AppleTerminalScriptWorker()
    private let weztermWorker = WezTermWorker()

    private static let finderBundleID = "com.apple.finder"

    private var pollTimer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var activePolledBundleID: String?
    /// 応答待ちのターミナル．応答しない間に問い合わせが積み重なり，送信まで待たされるのを防ぐ．
    private var pendingQueries: Set<String> = []
    private(set) var lastTerminalApplication: NSRunningApplication?
    private var cachedOrcaTabTitles: [String: String] = [:]
    private var cachedOrcaTerminalHandles: [String: String] = [:]
    /// メモを開いたターミナルのプロセス．タブ ID はこのプロセスが動いている間だけ有効．
    private var ownersByContext: [String: TerminalOwner] = [:]
    private var workingFolders = WorkingFolders()
    /// 端末を調べ終えた WezTerm のペイン．失敗しても，タブを調べるたびに繰り返さない．
    private var listedPanes: Set<String> = []
    private var terminationObserver: NSObjectProtocol?
    /// 追いかけるメモがない間は，電力を使わないよう，定期的な問い合わせを止める．
    private var isTrackingEnabled = false
    /// 現在のタブが分かるのを待っている処理．
    private var refreshCompletions: [@MainActor (Bool) -> Void] = []

    var onObservation: ((TerminalObservation) -> Void)?
    var onLabelUpdated: ((String, String) -> Void)?
    /// オートメーションの許可がないため，文章を送れなかったことを知らせる．
    var onSendDenied: ((String) -> Void)?
    /// ターミナルが終了し，タブ ID が無効になったメモを知らせる．
    var onTabsInvalidated: (([String]) -> Void)?

    func terminalHandle(for contextID: String) -> String? {
        cachedOrcaTerminalHandles[contextID]
    }

    /// contextID のタブを見つけたときのターミナル．後から起動した同じアプリとは区別する．
    func terminalOwner(for contextID: String) -> TerminalOwner? {
        ownersByContext[contextID]
    }

    /// タブで作業しているフォルダ．分からないときと，SSH の接続先では nil．
    func workingFolder(for contextID: String, isTabClosed: Bool = false) -> String? {
        isTabClosed ? workingFolders.lastFolder(for: contextID) : workingFolders.folder(for: contextID)
    }

    /// 作業フォルダを調べるために，タブの端末を覚える．
    private func recordTTY(_ ttyPath: String?, bundleID: String, for contextID: String) {
        workingFolders.observe(contextID, ttyPath: ttyPath)
        // タブを閉じた後にも使えるように，最後のフォルダを更新しておく．
        _ = workingFolders.folder(for: contextID)
        // WezTerm の前面のペインを調べる命令は，端末を返さない．
        guard bundleID == TerminalBundleID.wezterm, let app = Self.runningApplication(bundleID),
              listedPanes.insert(contextID).inserted
        else { return }
        weztermWorker.listPanes(app: app) { [weak self] panes in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for (paneID, ttyPath) in panes ?? [:] {
                        self?.workingFolders.observe(TerminalContextID.wezterm(paneID: paneID), ttyPath: ttyPath)
                    }
                }
            }
        }
    }

    func registerOwner(_ owner: TerminalOwner, for contextID: String) {
        ownersByContext[contextID] = owner
    }

    private func recordOwner(bundleID: String, pid: pid_t?, for contextID: String) {
        guard let pid, ownersByContext[contextID]?.pid != pid else { return }
        ownersByContext[contextID] = TerminalOwner(bundleID: bundleID, pid: pid)
    }

    private func handleTerminatedApplication(_ app: NSRunningApplication?) {
        guard let app, let bundleID = app.bundleIdentifier, TerminalBundleID.tracked.contains(bundleID) else { return }
        let contextIDs = ownersByContext.filter { $0.value.pid == app.processIdentifier }.map(\.key)
        for contextID in contextIDs {
            ownersByContext[contextID] = nil
            cachedOrcaTabTitles[contextID] = nil
            cachedOrcaTerminalHandles[contextID] = nil
        }
        if !contextIDs.isEmpty {
            onTabsInvalidated?(contextIDs)
        }
    }

    /// 開いているタブのメモ ID と端末を調べる．取得できない場合と，対応していないターミナルでは nil を返す．
    /// Orca は休止中のタブが一覧から外れることがあり，Warp はタブを識別できないため対象にしない．
    func listOpenTabs(bundleID: String, completion: @escaping @MainActor ([String: Set<String>]?) -> Void) {
        // 終了したアプリを AppleScript が起動してしまわないよう，動いている場合だけ問い合わせる．
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard running.count == 1, let app = running.first else {
            completion(nil)
            return
        }
        let finish: @Sendable ([String: Set<String>]?) -> Void = { tabs in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    completion(tabs)
                }
            }
        }
        switch bundleID {
        case TerminalBundleID.ghostty:
            ghosttyWorker.listTabs { pairs in
                finish(pairs.flatMap { ClosedTabDetector.groupTabs($0, makeContextID: TerminalContextID.ghostty(tabID:)) })
            }
        case TerminalBundleID.iTerm2:
            appleScriptWorker.listTabs(TerminalScripts.iTerm2OpenSessions) { pairs in
                finish(pairs.flatMap { ClosedTabDetector.groupTabs($0, makeContextID: TerminalContextID.iTerm2(sessionID:)) })
            }
        case TerminalBundleID.terminalApp:
            appleScriptWorker.listTabs(TerminalScripts.terminalAppOpenTabs) { pairs in
                finish(pairs.flatMap { ClosedTabDetector.groupTabs($0, makeContextID: TerminalContextID.tty) })
            }
        case TerminalBundleID.wezterm:
            weztermWorker.listPanes(app: app) { panes in
                finish(panes.map { panes in
                    Dictionary(uniqueKeysWithValues: panes.map { (TerminalContextID.wezterm(paneID: $0.key), [$0.value]) })
                })
            }
        default:
            completion(nil)
        }
    }

    /// - Parameter staysInMemo: 送れた後も，続けて操作できるようにメモを前面に残すか．
    func sendTextToTerminal(
        contextID: String?,
        explicitTerminalHandle: String?,
        text: String,
        submit: Bool,
        staysInMemo: Bool = false,
        completion: @escaping @MainActor (TerminalSendResult) -> Void
    ) {
        let route = TerminalSendRouter.route(
            contextID: contextID,
            terminalHandle: explicitTerminalHandle ?? contextID.flatMap { cachedOrcaTerminalHandles[$0] },
            knownBundleID: contextID.flatMap { ownersByContext[$0]?.bundleID }
        )

        // 送信先が見つからない・応答しない場合は，別のタブへ送らずクリップボードへ切り替える．
        func finish(bundleID: String) -> @Sendable (Bool) -> Void {
            { [weak self] ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let result: TerminalSendResult = ok
                            ? .sent
                            : .copiedToClipboardFallback(isTemporary: TerminalClipboard().write(text))
                        // 送れなかったときは，利用者が自分で貼り付けられるようにターミナルを出す．
                        if !ok || !staysInMemo {
                            Self.activate(bundleID: bundleID)
                        }
                        completion(result)
                        if !ok {
                            AutomationAccess.checkDenial(bundleID: bundleID) { self?.onSendDenied?($0) }
                        }
                    }
                }
            }
        }

        switch route {
        case .ghostty(let tabID):
            ghosttyWorker.sendText(
                text, tabID: tabID, submitKey: submit ? AppPreferences.shared.submitKey : nil, activates: !staysInMemo,
                completion: finish(bundleID: TerminalBundleID.ghostty)
            )

        case .orca(let handle):
            orcaWorker.sendText(
                handle: handle, text: text, submit: submit, completion: finish(bundleID: TerminalBundleID.orca)
            )

        case .iterm2(let sessionID):
            appleScriptWorker.sendToITerm2(
                text: text, sessionID: sessionID, submit: submit, completion: finish(bundleID: TerminalBundleID.iTerm2)
            )

        case .wezterm(let paneID):
            let done = finish(bundleID: TerminalBundleID.wezterm)
            // ペイン ID は WezTerm のプロセスごとに振られる．複数起動しているときは送信先を特定できない．
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: TerminalBundleID.wezterm)
            guard running.count == 1, let app = running.first else {
                done(false)
                return
            }
            weztermWorker.sendText(text, paneID: paneID, submit: submit, app: app, completion: done)

        case .clipboard(let bundleID):
            let isTemporary = TerminalClipboard().write(text)
            if let bundleID {
                Self.activate(bundleID: bundleID)
            } else if (contextID ?? TerminalContextID.global) == TerminalContextID.global {
                lastTerminalApplication?.activate()
            }
            // 非対応ターミナルのメモでは何も前面に出さない．無関係なターミナルに貼り付けてしまうのを防ぐ．
            completion(.copiedToClipboardFallback(isTemporary: isTemporary))
        }
    }

    /// タブに表示されている文字を読み取る．タブを切り替えたり，ターミナルを前面に出したりはしない．
    func readText(
        contextID: String,
        explicitTerminalHandle: String?,
        completion: @escaping @MainActor (TerminalReadResult) -> Void
    ) {
        let route = TerminalReadRoute.route(
            contextID: contextID,
            terminalHandle: explicitTerminalHandle ?? cachedOrcaTerminalHandles[contextID],
            knownBundleID: ownersByContext[contextID]?.bundleID
        )
        guard let route else {
            completion(.unsupported)
            return
        }
        // 終了したアプリを AppleScript が起動してしまわないよう，動いている場合だけ問い合わせる．
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: route.bundleID)
        guard let app = running.first else {
            completion(.failed)
            return
        }
        func finish(_ snapshot: ClipboardSnapshot? = nil) -> @Sendable (TerminalOutput?) -> Void {
            { output in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        snapshot?.restore()
                        completion(output.map { .read($0) } ?? .failed)
                    }
                }
            }
        }
        let finishScreen: @Sendable (String?) -> Void = { [done = finish()] text in
            done(text.map { TerminalOutput(text: $0, isSelection: false) })
        }
        switch route {
        case .ghostty(let tabID):
            guard let snapshot = ClipboardSnapshot(.general) else {
                completion(.clipboardUnavailable)
                return
            }
            ghosttyWorker.readText(tabID: tabID, completion: finish(snapshot))
        case .orca(let handle):
            orcaWorker.readScreen(handle: handle, completion: finishScreen)
        case .iterm2(let sessionID):
            appleScriptWorker.readText(TerminalScripts.iTerm2Text(sessionID: sessionID), completion: finishScreen)
        case .terminalApp(let ttyPath):
            appleScriptWorker.readText(TerminalScripts.terminalAppText(ttyPath: ttyPath), completion: finishScreen)
        case .wezterm(let paneID):
            // ペイン ID は WezTerm のプロセスごとに振られる．複数起動しているときは，どのペインか特定できない．
            guard running.count == 1 else {
                completion(.failed)
                return
            }
            weztermWorker.readText(paneID: paneID, app: app, completion: finishScreen)
        }
    }

    private static func runningApplication(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    private static func activate(bundleID: String) {
        runningApplication(bundleID)?.activate()
    }

    func start() {
        if activationObserver == nil {
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    self?.handleActivatedApplication(app)
                }
            }
        }
        if terminationObserver == nil {
            terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    self?.handleTerminatedApplication(app)
                }
            }
        }
        if let frontApp = NSWorkspace.shared.frontmostApplication {
            handleActivatedApplication(frontApp)
        }
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let obs = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            activationObserver = nil
        }
        if let obs = terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            terminationObserver = nil
        }
    }

    func seedTerminalApplication(bundleID: String?) {
        guard let bundleID, TerminalBundleID.tracked.contains(bundleID) else { return }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            lastTerminalApplication = running
        }
    }

    /// - Parameter recordsUse: 作業フォルダや最後に使ったターミナルとして記録するか．状態を読み取るだけなら false．
    func resolveCLIContext(
        _ hint: TerminalContextHint?,
        recordsUse: Bool = true,
        completion report: @escaping @MainActor (String, String, String?, NSRect?) -> Void
    ) {
        let completion: @MainActor (String, String, String?, NSRect?) -> Void = { [weak self] contextID, label, bundleID, frame in
            if recordsUse {
                self?.workingFolders.recordMemo(contextID, ttyPath: hint?.ttyPath, folder: hint?.workingDirectory)
            }
            report(contextID, label, bundleID, frame)
        }
        guard let hint else {
            if recordsUse, let front = NSWorkspace.shared.frontmostApplication,
               let bid = front.bundleIdentifier,
               TerminalBundleID.tracked.contains(bid)
            {
                seedTerminalApplication(bundleID: bid)
            }
            completion("global", "Quick Memo", hint?.bundleIdentifier, nil)
            return
        }

        if !recordsUse {
            // 最後に使ったターミナルは変えない．
        } else if let bundleID = hint.bundleIdentifier {
            seedTerminalApplication(bundleID: bundleID)
        } else {
            switch hint.terminalKind {
            case .ghostty: seedTerminalApplication(bundleID: TerminalBundleID.ghostty)
            case .orca: seedTerminalApplication(bundleID: TerminalBundleID.orca)
            case .terminalApp: seedTerminalApplication(bundleID: TerminalBundleID.terminalApp)
            case .iterm2: seedTerminalApplication(bundleID: TerminalBundleID.iTerm2)
            case .wezterm: seedTerminalApplication(bundleID: TerminalBundleID.wezterm)
            case .warp: seedTerminalApplication(bundleID: TerminalBundleID.warp)
            case .other: break
            }
        }

        // タブを特定できた場合はその ID，できなければ CLI が渡した代替 ID で確定する．
        func finish(
            _ appName: String,
            _ bundleID: String,
            fallbackID: String
        ) -> @Sendable (TabQueryResult) -> Void {
            { [weak self] result in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let pid = Self.runningApplication(bundleID)?.processIdentifier
                        let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
                        var contextID = hint.fallbackContextID ?? fallbackID
                        var label = hint.label ?? appName
                        switch result {
                        case .resolved(let resolvedID, let resolvedLabel, _):
                            contextID = resolvedID
                            if !resolvedLabel.isEmpty { label = resolvedLabel }
                        case .automationDenied:
                            self?.onObservation?(.automationDenied(appName: appName))
                        case .noMatch, .failed:
                            break
                        }
                        if recordsUse {
                            self?.recordOwner(bundleID: bundleID, pid: pid, for: contextID)
                        }
                        completion(contextID, label, bundleID, frame)
                    }
                }
            }
        }

        switch hint.terminalKind {
        case .orca:
            let ctxID = hint.explicitContextID ?? hint.fallbackContextID ?? "orca:default"
            guard recordsUse else {
                completion(ctxID, cachedOrcaTabTitles[ctxID] ?? hint.label ?? "Orca", TerminalBundleID.orca, nil)
                return
            }
            if let handle = hint.terminalHandle, !handle.isEmpty {
                cachedOrcaTerminalHandles[ctxID] = handle
            }
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: TerminalBundleID.orca).first?.processIdentifier
            let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
            recordOwner(bundleID: TerminalBundleID.orca, pid: pid, for: ctxID)
            let initialLabel = cachedOrcaTabTitles[ctxID] ?? hint.label ?? "Orca"
            completion(ctxID, initialLabel, TerminalBundleID.orca, frame)
            // Refresh tab title and terminal handle in background if Orca can provide it
            orcaWorker.queryActiveTab { [weak self] active in
                guard let active else { return }
                let resolvedID = "orca:\(active.tabID)"
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.cachedOrcaTabTitles[resolvedID] = active.title
                        if let h = active.activeTerminalHandle, !h.isEmpty {
                            self?.cachedOrcaTerminalHandles[resolvedID] = h
                        }
                        self?.onLabelUpdated?(resolvedID, active.title)
                    }
                }
            }

        case .ghostty:
            ghosttyWorker.queryTab(
                ttyPath: hint.ttyPath,
                completion: finish("Ghostty", TerminalBundleID.ghostty, fallbackID: "ghostty:default")
            )

        case .terminalApp:
            let done = finish("Terminal", TerminalBundleID.terminalApp, fallbackID: "terminal:default")
            if let explicitID = hint.explicitContextID {
                done(.resolved(contextID: explicitID, label: ""))
            } else {
                appleScriptWorker.queryTerminalApp(completion: done)
            }

        case .iterm2:
            let done = finish("iTerm2", TerminalBundleID.iTerm2, fallbackID: "iterm2:default")
            if let explicitID = hint.explicitContextID {
                done(.resolved(contextID: explicitID, label: ""))
            } else {
                appleScriptWorker.queryITerm2(completion: done)
            }

        case .wezterm:
            let done = finish("WezTerm", TerminalBundleID.wezterm, fallbackID: "wezterm:default")
            if let explicitID = hint.explicitContextID {
                done(.resolved(contextID: explicitID, label: ""))
            } else if let app = Self.runningApplication(TerminalBundleID.wezterm) {
                weztermWorker.queryFocusedPane(app: app) { paneID in
                    done(paneID.map { .resolved(contextID: TerminalContextID.wezterm(paneID: $0), label: "") } ?? .failed)
                }
            } else {
                done(.failed)
            }

        case .warp:
            finish("Warp", TerminalBundleID.warp, fallbackID: TerminalContextID.warp)(
                .resolved(contextID: TerminalContextID.warp, label: "")
            )

        case .other:
            let ctxID = hint.explicitContextID ?? hint.fallbackContextID ?? "global"
            completion(ctxID, hint.label ?? "Quick Memo", hint.bundleIdentifier, nil)
        }
    }

    private func handleActivatedApplication(_ app: NSRunningApplication?) {
        guard let app, let bundleID = app.bundleIdentifier else { return }

        if bundleID == Bundle.main.bundleIdentifier || app.activationPolicy != .regular {
            stopPolling()
            return
        }

        if TerminalBundleID.tracked.contains(bundleID) {
            lastTerminalApplication = app
            startPolling(for: bundleID, app: app)
            pollOnce(bundleID: bundleID, app: app)
        } else {
            stopPolling()
            // Finder からメモへファイルをドラッグできるように，メモを隠さない．
            if bundleID != Self.finderBundleID {
                onObservation?(.otherApp)
            }
        }
    }

    func setTrackingEnabled(_ isEnabled: Bool) {
        guard isEnabled != isTrackingEnabled else { return }
        isTrackingEnabled = isEnabled
        guard isEnabled else {
            stopPolling()
            return
        }
        // フォーカスを移さずにメモを開くと，ターミナルが前面のままで切り替えの通知が来ない．
        if let app = NSWorkspace.shared.frontmostApplication,
           let bundleID = app.bundleIdentifier,
           TerminalBundleID.tracked.contains(bundleID)
        {
            startPolling(for: bundleID, app: app)
        }
    }

    /// 追従を止めている間に切り替わったタブを調べ，現在のタブとして知らせる．
    /// 調べられなかったときは false を渡す．以前のタブを現在のタブとして扱わないこと．
    func refreshCurrentTab(activeContextID: String?, completion: @escaping @MainActor (Bool) -> Void) {
        guard !isTrackingEnabled,
              let app = terminalToAsk(activeContextID: activeContextID),
              let bundleID = app.bundleIdentifier
        else {
            completion(true)
            return
        }
        refreshCompletions.append(completion)
        guard refreshCompletions.count == 1 else { return }

        let pid = app.processIdentifier
        let frame = Self.frontmostWindowFrame(forPID: pid)
        queryActiveTab(bundleID: bundleID, app: app) { [weak self] result in
            guard let self else { return }
            let isKnown = self.deliver(result, bundleID: bundleID, pid: pid, windowFrame: frame)
            let completions = self.refreshCompletions
            self.refreshCompletions = []
            completions.forEach { $0(isKnown) }
        }
    }

    /// ショートカットはどのアプリからでも使えるため，前面になければ最後に使ったターミナルに問い合わせる．
    private func terminalToAsk(activeContextID: String?) -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication,
           let bundleID = front.bundleIdentifier,
           TerminalBundleID.tracked.contains(bundleID)
        {
            return front
        }
        guard let last = lastTerminalApplication, !last.isTerminated else { return nil }
        // 追従に対応していないターミナルのメモを使っていた場合は，そのメモを現在のものとして扱う．
        guard let activeContextID else { return last }
        return ownersByContext[activeContextID] == nil ? nil : last
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        activePolledBundleID = nil
    }

    private func startPolling(for bundleID: String, app: NSRunningApplication) {
        guard isTrackingEnabled else { return }
        if activePolledBundleID == bundleID && pollTimer != nil {
            return
        }
        stopPolling()
        activePolledBundleID = bundleID

        let interval: TimeInterval
        switch bundleID {
        case TerminalBundleID.ghostty: interval = 0.25
        case TerminalBundleID.orca, TerminalBundleID.wezterm: interval = 0.55
        default: interval = 0.45
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID else {
                    return
                }
                self.pollOnce(bundleID: bundleID, app: app)
            }
        }
    }

    /// 問い合わせ結果を知らせ，現在のタブが分かったかどうかを返す．
    @discardableResult
    private func deliver(_ result: TabQueryResult, bundleID: String, pid: pid_t, windowFrame: NSRect?) -> Bool {
        switch result {
        case .resolved(let contextID, let label, let ttyPath):
            recordOwner(bundleID: bundleID, pid: pid, for: contextID)
            recordTTY(ttyPath, bundleID: bundleID, for: contextID)
            onObservation?(.terminal(
                bundleID: bundleID,
                contextID: contextID,
                label: label,
                windowFrame: windowFrame
            ))
            return true
        case .automationDenied:
            onObservation?(.automationDenied(appName: Self.appName(for: bundleID)))
        case .noMatch:
            onObservation?(.otherApp)
        case .failed:
            break
        }
        return false
    }

    private static func appName(for bundleID: String) -> String {
        switch bundleID {
        case TerminalBundleID.ghostty: return "Ghostty"
        case TerminalBundleID.orca: return "Orca"
        case TerminalBundleID.terminalApp: return "Terminal"
        case TerminalBundleID.iTerm2: return "iTerm2"
        case TerminalBundleID.wezterm: return "WezTerm"
        case TerminalBundleID.warp: return "Warp"
        default: return bundleID
        }
    }

    private func pollOnce(bundleID: String, app: NSRunningApplication) {
        guard pendingQueries.insert(bundleID).inserted else { return }
        let pid = app.processIdentifier
        let frame = Self.frontmostWindowFrame(forPID: pid)
        queryActiveTab(bundleID: bundleID, app: app) { [weak self] result in
            guard let self else { return }
            self.pendingQueries.remove(bundleID)
            // 待っている間に別のアプリへ切り替わっていたら，メモを動かさない．
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID else { return }
            self.deliver(result, bundleID: bundleID, pid: pid, windowFrame: frame)
        }
    }

    /// ターミナルで選ばれているタブを調べる．completion は必ず 1 回呼ぶ．
    private func queryActiveTab(
        bundleID: String,
        app: NSRunningApplication,
        completion: @escaping @MainActor (TabQueryResult) -> Void
    ) {
        let finish: @Sendable (TabQueryResult) -> Void = { result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    completion(result)
                }
            }
        }

        switch bundleID {
        case TerminalBundleID.ghostty:
            ghosttyWorker.queryActiveTab(completion: finish)

        case TerminalBundleID.orca:
            orcaWorker.queryActiveTab { [weak self] active in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        completion(self?.recordOrcaTab(active) ?? .failed)
                    }
                }
            }

        case TerminalBundleID.terminalApp:
            appleScriptWorker.queryTerminalApp(completion: finish)

        case TerminalBundleID.iTerm2:
            appleScriptWorker.queryITerm2(completion: finish)

        case TerminalBundleID.wezterm:
            weztermWorker.queryFocusedPane(app: app) { paneID in
                finish(paneID.map { .resolved(contextID: TerminalContextID.wezterm(paneID: $0), label: "") } ?? .failed)
            }

        case TerminalBundleID.warp:
            completion(.resolved(contextID: TerminalContextID.warp, label: ""))

        default:
            completion(.failed)
        }
    }

    /// 送信に使う端末の情報を覚える．
    private func recordOrcaTab(_ active: OrcaActiveTab?) -> TabQueryResult {
        guard let active else { return .failed }
        let contextID = "orca:\(active.tabID)"
        cachedOrcaTabTitles[contextID] = active.title
        if let handle = active.activeTerminalHandle, !handle.isEmpty {
            cachedOrcaTerminalHandles[contextID] = handle
        }
        return .resolved(contextID: contextID, label: active.title)
    }

    static func frontmostWindowFrame(forPID pid: pid_t) -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else {
            return nil
        }

        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        guard primaryHeight > 0 else { return nil }

        for info in list {
            guard
                let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                ownerPID == pid,
                let layer = info[kCGWindowLayer as String] as? Int,
                layer == 0,
                let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                let qRect = CGRect(dictionaryRepresentation: boundsDict),
                qRect.width >= 150,
                qRect.height >= 120
            else {
                continue
            }
            let cocoaY = primaryHeight - qRect.origin.y - qRect.size.height
            return NSRect(x: qRect.origin.x, y: cocoaY, width: qRect.size.width, height: qRect.size.height)
        }
        return nil
    }
}
