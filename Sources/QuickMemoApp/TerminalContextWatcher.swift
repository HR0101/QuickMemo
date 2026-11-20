import AppKit
import CoreGraphics
import Foundation

enum TerminalSendResult: Sendable {
    case sent
    case copiedToClipboardFallback
    case failed(String)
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

private enum GhosttyQueryResult: Sendable {
    case resolved(contextID: String, label: String)
    case noWindows
    case automationDenied
    case failed
}

private final class GhosttyScriptWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.ghostty-ax", qos: .userInteractive)
    private var compiledScript: NSAppleScript?
    private var isQuerying = false

    func queryActiveTab(completion: @escaping @Sendable (GhosttyQueryResult) -> Void) {
        queue.async { [self] in
            if isQuerying { return }
            isQuerying = true
            defer { isQuerying = false }

            let result = executeScript()
            completion(result)
        }
    }

    private func executeScript() -> GhosttyQueryResult {
        if compiledScript == nil {
            let source = """
            tell application "Ghostty"
                if (count of windows) is 0 then return {}
                set w to front window
                set t to selected tab of w
                return {id of w, id of t, name of t}
            end tell
            """
            let script = NSAppleScript(source: source)
            var compileErr: NSDictionary?
            script?.compileAndReturnError(&compileErr)
            compiledScript = script
        }

        guard let script = compiledScript else {
            return .failed
        }

        var errorInfo: NSDictionary?
        let desc = script.executeAndReturnError(&errorInfo)
        if let err = errorInfo {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 {
                return .automationDenied
            }
            // Recompile once in case Ghostty restarted
            compiledScript = nil
            return .failed
        }

        if desc.numberOfItems == 0 {
            return .noWindows
        }

        let tabID = desc.atIndex(2)?.stringValue ?? ""
        let tabName = desc.atIndex(3)?.stringValue ?? "Ghostty"
        guard !tabID.isEmpty else {
            return .failed
        }
        return .resolved(contextID: "ghostty:\(tabID)", label: tabName)
    }

    func sendText(_ text: String, tabID: String?, submit: Bool, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            let cleanTabID = (tabID ?? "").hasPrefix("ghostty:") ? String((tabID ?? "").dropFirst("ghostty:".count)) : (tabID ?? "")
            let targetTabArg = (cleanTabID == "default") ? "" : cleanTabID
            let tabLiteral = EditorTextHelpers.appleScriptStringLiteral(targetTabArg)
            let textLiteral = EditorTextHelpers.appleScriptStringLiteral(text)
            let submitPart = submit ? """
                delay 0.05
                send key "enter" to targetTerm
            """ : ""

            let src = """
            tell application "Ghostty"
                if (count of windows) is 0 then return false
                set targetTerm to missing value
                set wantedTabID to \(tabLiteral)
                if wantedTabID is not "" then
                    repeat with w in windows
                        repeat with t in tabs of w
                            if (id of t) is wantedTabID then
                                set targetTerm to focused terminal of t
                                select tab t
                                activate window w
                                exit repeat
                            end if
                        end repeat
                        if targetTerm is not missing value then exit repeat
                    end repeat
                end if
                if targetTerm is missing value then
                    set targetTerm to focused terminal of selected tab of front window
                end if
                input text \(textLiteral) to targetTerm
                \(submitPart)
                return true
            end tell
            """
            guard let script = NSAppleScript(source: src) else {
                completion(false)
                return
            }
            var err: NSDictionary?
            let desc = script.executeAndReturnError(&err)
            completion(err == nil && desc.booleanValue)
        }
    }
}

private final class OrcaQueryWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.orca-cli", qos: .userInitiated)
    private var isQuerying = false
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
            if isQuerying { return }
            isQuerying = true
            defer { isQuerying = false }

            completion(queryActiveTabSync())
        }
    }

    func sendText(handle: String?, text: String, submit: Bool, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in
            guard let bin = orcaBinaryPath else {
                completion(false)
                return
            }
            let targetHandle: String?
            if let handle, !handle.isEmpty {
                targetHandle = handle
            } else {
                targetHandle = queryActiveTabSync()?.activeTerminalHandle
            }
            guard let resolvedHandle = targetHandle, !resolvedHandle.isEmpty else {
                completion(false)
                return
            }

            let payload: String
            if !submit && text.contains("\n") {
                let sanitized = text
                    .replacingOccurrences(of: "\u{1b}[200~", with: "")
                    .replacingOccurrences(of: "\u{1b}[201~", with: "")
                payload = "\u{1b}[200~" + sanitized + "\u{1b}[201~"
            } else {
                payload = text
            }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: bin)
            var args = ["terminal", "send", "--terminal", resolvedHandle, "--text", payload]
            if submit {
                args.append("--enter")
            }
            args.append("--json")
            process.arguments = args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice

            do {
                try process.run()
                process.waitUntilExit()
                completion(process.terminationStatus == 0)
            } catch {
                completion(false)
            }
        }
    }

    private func queryActiveTabSync() -> OrcaActiveTab? {
        guard let bin = orcaBinaryPath else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: bin)
        process.arguments = ["terminal", "list", "--worktree", "active", "--include-visual-layouts", "--json"]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        final class DataBox: @unchecked Sendable {
            private let lock = NSLock()
            private var storage = Data()
            func set(_ data: Data) {
                lock.lock()
                storage = data
                lock.unlock()
            }
            func get() -> Data {
                lock.lock()
                defer { lock.unlock() }
                return storage
            }
        }

        let group = DispatchGroup()
        group.enter()
        let box = DataBox()
        DispatchQueue.global(qos: .utility).async {
            box.set(outPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        let waitResult = group.wait(timeout: .now() + 2.0)
        if waitResult == .timedOut {
            if process.isRunning {
                process.terminate()
            }
            return nil
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return OrcaLayoutParser.parseActiveTab(from: box.get())
    }
}

private final class AppleTerminalScriptWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.apple-terminal", qos: .userInteractive)
    private var isQuerying = false

    func queryTerminalApp(completion: @escaping @Sendable (String?, String?) -> Void) {
        queue.async { [self] in
            if isQuerying { return }
            isQuerying = true
            defer { isQuerying = false }

            let src = """
            tell application "Terminal"
                if (count of windows) is 0 then return {}
                set t to selected tab of front window
                return {tty of t, custom title of t}
            end tell
            """
            guard let script = NSAppleScript(source: src) else {
                completion(nil, nil)
                return
            }
            var err: NSDictionary?
            let desc = script.executeAndReturnError(&err)
            guard err == nil, desc.numberOfItems >= 1 else {
                completion(nil, nil)
                return
            }
            let tty = desc.atIndex(1)?.stringValue
            let title = desc.atIndex(2)?.stringValue
            completion(tty, title)
        }
    }

    func queryITerm2(completion: @escaping @Sendable (String?, String?) -> Void) {
        queue.async { [self] in
            if isQuerying { return }
            isQuerying = true
            defer { isQuerying = false }

            let src = """
            tell application "iTerm2"
                if (count of windows) is 0 then return {}
                tell current session of current window
                    return {unique ID, name}
                end tell
            end tell
            """
            guard let script = NSAppleScript(source: src) else {
                completion(nil, nil)
                return
            }
            var err: NSDictionary?
            let desc = script.executeAndReturnError(&err)
            guard err == nil, desc.numberOfItems >= 1 else {
                completion(nil, nil)
                return
            }
            let sid = desc.atIndex(1)?.stringValue
            let name = desc.atIndex(2)?.stringValue
            completion(sid, name)
        }
    }

    func sendToITerm2(text: String, submit: Bool, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            let textLiteral = EditorTextHelpers.appleScriptStringLiteral(text)
            let newlineFlag = submit ? "YES" : "NO"
            let src = """
            tell application "iTerm2"
                if (count of windows) is 0 then return false
                tell current session of current window
                    write text \(textLiteral) newline \(newlineFlag)
                end tell
                return true
            end tell
            """
            guard let script = NSAppleScript(source: src) else {
                completion(false)
                return
            }
            var err: NSDictionary?
            let desc = script.executeAndReturnError(&err)
            completion(err == nil && desc.booleanValue)
        }
    }
}

@MainActor
final class TerminalContextWatcher {
    static let ghosttyBundleID = "com.mitchellh.ghostty"
    static let orcaBundleID = "com.stablyai.orca"
    static let terminalAppBundleID = "com.apple.Terminal"
    static let iTerm2BundleID = "com.googlecode.iterm2"
    static let weztermBundleID = "com.github.wez.wezterm"

    static let trackedTerminalBundleIDs: Set<String> = [
        ghosttyBundleID,
        orcaBundleID,
        terminalAppBundleID,
        iTerm2BundleID,
        weztermBundleID,
    ]

    private let ghosttyWorker = GhosttyScriptWorker()
    private let orcaWorker = OrcaQueryWorker()
    private let appleScriptWorker = AppleTerminalScriptWorker()

    private var pollTimer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var activePolledBundleID: String?
    private(set) var lastTerminalApplication: NSRunningApplication?
    private var cachedOrcaTabTitles: [String: String] = [:]
    private var cachedOrcaTerminalHandles: [String: String] = [:]

    var onObservation: ((TerminalObservation) -> Void)?
    var onLabelUpdated: ((String, String) -> Void)?

    func terminalHandle(for contextID: String) -> String? {
        cachedOrcaTerminalHandles[contextID]
    }

    func sendTextToTerminal(
        contextID: String?,
        explicitTerminalHandle: String?,
        text: String,
        submit: Bool,
        completion: @escaping @MainActor (TerminalSendResult) -> Void
    ) {
        let trimmedTargetID = contextID ?? ""
        let targetBundleID: String?
        if trimmedTargetID.hasPrefix("ghostty:") {
            targetBundleID = Self.ghosttyBundleID
        } else if trimmedTargetID.hasPrefix("orca:") || trimmedTargetID.hasPrefix("orca-term:") {
            targetBundleID = Self.orcaBundleID
        } else if trimmedTargetID.hasPrefix("iterm2:") {
            targetBundleID = Self.iTerm2BundleID
        } else if trimmedTargetID.hasPrefix("terminal:") {
            targetBundleID = Self.terminalAppBundleID
        } else {
            targetBundleID = lastTerminalApplication?.bundleIdentifier
        }

        switch targetBundleID {
        case Self.ghosttyBundleID:
            ghosttyWorker.sendText(text, tabID: trimmedTargetID, submit: submit) { ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if ok {
                            NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghosttyBundleID).first?.activate()
                            completion(.sent)
                        } else {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(text, forType: .string)
                            NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghosttyBundleID).first?.activate()
                            completion(.copiedToClipboardFallback)
                        }
                    }
                }
            }

        case Self.orcaBundleID:
            let handle = explicitTerminalHandle ?? cachedOrcaTerminalHandles[trimmedTargetID]
            orcaWorker.sendText(handle: handle, text: text, submit: submit) { ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if ok {
                            NSRunningApplication.runningApplications(withBundleIdentifier: Self.orcaBundleID).first?.activate()
                            completion(.sent)
                        } else {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(text, forType: .string)
                            NSRunningApplication.runningApplications(withBundleIdentifier: Self.orcaBundleID).first?.activate()
                            completion(.copiedToClipboardFallback)
                        }
                    }
                }
            }

        case Self.iTerm2BundleID:
            appleScriptWorker.sendToITerm2(text: text, submit: submit) { ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if ok {
                            NSRunningApplication.runningApplications(withBundleIdentifier: Self.iTerm2BundleID).first?.activate()
                            completion(.sent)
                        } else {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(text, forType: .string)
                            NSRunningApplication.runningApplications(withBundleIdentifier: Self.iTerm2BundleID).first?.activate()
                            completion(.copiedToClipboardFallback)
                        }
                    }
                }
            }

        default:
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            lastTerminalApplication?.activate()
            completion(.copiedToClipboardFallback)
        }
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
    }

    func seedTerminalApplication(bundleID: String?) {
        guard let bundleID, Self.trackedTerminalBundleIDs.contains(bundleID) else { return }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            lastTerminalApplication = running
        }
    }

    func resolveCLIContext(
        _ hint: TerminalContextHint?,
        completion: @escaping @MainActor (String, String, String?, NSRect?) -> Void
    ) {
        guard let hint else {
            if let front = NSWorkspace.shared.frontmostApplication,
               let bid = front.bundleIdentifier,
               Self.trackedTerminalBundleIDs.contains(bid)
            {
                seedTerminalApplication(bundleID: bid)
            }
            completion("global", "Quick Memo", hint?.bundleIdentifier, nil)
            return
        }

        if let bundleID = hint.bundleIdentifier {
            seedTerminalApplication(bundleID: bundleID)
        } else {
            switch hint.terminalKind {
            case .ghostty: seedTerminalApplication(bundleID: Self.ghosttyBundleID)
            case .orca: seedTerminalApplication(bundleID: Self.orcaBundleID)
            case .terminalApp: seedTerminalApplication(bundleID: Self.terminalAppBundleID)
            case .iterm2: seedTerminalApplication(bundleID: Self.iTerm2BundleID)
            case .wezterm: seedTerminalApplication(bundleID: Self.weztermBundleID)
            case .other: break
            }
        }

        switch hint.terminalKind {
        case .orca:
            let ctxID = hint.explicitContextID ?? hint.fallbackContextID ?? "orca:default"
            if let handle = hint.terminalHandle, !handle.isEmpty {
                cachedOrcaTerminalHandles[ctxID] = handle
            }
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.orcaBundleID).first?.processIdentifier
            let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
            let initialLabel = cachedOrcaTabTitles[ctxID] ?? hint.label ?? "Orca"
            completion(ctxID, initialLabel, Self.orcaBundleID, frame)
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
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.ghosttyBundleID).first?.processIdentifier
            let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
            ghosttyWorker.queryActiveTab { result in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        switch result {
                        case .resolved(let contextID, let label):
                            completion(contextID, label, Self.ghosttyBundleID, frame)
                        case .automationDenied:
                            self.onObservation?(.automationDenied(appName: "Ghostty"))
                            let fallback = hint.fallbackContextID ?? "ghostty:default"
                            completion(fallback, hint.label ?? "Ghostty", Self.ghosttyBundleID, frame)
                        case .noWindows, .failed:
                            let fallback = hint.fallbackContextID ?? "ghostty:default"
                            completion(fallback, hint.label ?? "Ghostty", Self.ghosttyBundleID, frame)
                        }
                    }
                }
            }

        case .terminalApp:
            let ctxID = hint.explicitContextID ?? hint.fallbackContextID ?? "terminal:default"
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.terminalAppBundleID).first?.processIdentifier
            let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
            completion(ctxID, hint.label ?? "Terminal", Self.terminalAppBundleID, frame)

        case .iterm2:
            let ctxID = hint.explicitContextID ?? hint.fallbackContextID ?? "iterm2:default"
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.iTerm2BundleID).first?.processIdentifier
            let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
            completion(ctxID, hint.label ?? "iTerm2", Self.iTerm2BundleID, frame)

        case .wezterm:
            let ctxID = hint.explicitContextID ?? hint.fallbackContextID ?? "wezterm:default"
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.weztermBundleID).first?.processIdentifier
            let frame = pid.flatMap { Self.frontmostWindowFrame(forPID: $0) }
            completion(ctxID, hint.label ?? "WezTerm", Self.weztermBundleID, frame)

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

        if Self.trackedTerminalBundleIDs.contains(bundleID) {
            lastTerminalApplication = app
            startPolling(for: bundleID, pid: app.processIdentifier)
            pollOnce(bundleID: bundleID, pid: app.processIdentifier)
        } else {
            stopPolling()
            onObservation?(.otherApp)
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        activePolledBundleID = nil
    }

    private func startPolling(for bundleID: String, pid: pid_t) {
        if activePolledBundleID == bundleID && pollTimer != nil {
            return
        }
        stopPolling()
        activePolledBundleID = bundleID

        let interval: TimeInterval
        switch bundleID {
        case Self.ghosttyBundleID: interval = 0.25
        case Self.orcaBundleID: interval = 0.55
        default: interval = 0.45
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID else {
                    return
                }
                self.pollOnce(bundleID: bundleID, pid: pid)
            }
        }
    }

    private func pollOnce(bundleID: String, pid: pid_t) {
        let frame = Self.frontmostWindowFrame(forPID: pid)
        switch bundleID {
        case Self.ghosttyBundleID:
            ghosttyWorker.queryActiveTab { [weak self] result in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.ghosttyBundleID else {
                            return
                        }
                        switch result {
                        case .resolved(let contextID, let label):
                            self.onObservation?(.terminal(
                                bundleID: Self.ghosttyBundleID,
                                contextID: contextID,
                                label: label,
                                windowFrame: frame
                            ))
                        case .automationDenied:
                            self.onObservation?(.automationDenied(appName: "Ghostty"))
                        case .noWindows:
                            self.onObservation?(.otherApp)
                        case .failed:
                            break
                        }
                    }
                }
            }

        case Self.orcaBundleID:
            orcaWorker.queryActiveTab { [weak self] active in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, let active else { return }
                        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.orcaBundleID else {
                            return
                        }
                        let ctxID = "orca:\(active.tabID)"
                        self.cachedOrcaTabTitles[ctxID] = active.title
                        if let h = active.activeTerminalHandle, !h.isEmpty {
                            self.cachedOrcaTerminalHandles[ctxID] = h
                        }
                        self.onObservation?(.terminal(
                            bundleID: Self.orcaBundleID,
                            contextID: ctxID,
                            label: active.title,
                            windowFrame: frame
                        ))
                    }
                }
            }

        case Self.terminalAppBundleID:
            appleScriptWorker.queryTerminalApp { [weak self] tty, title in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, let tty, !tty.isEmpty else { return }
                        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.terminalAppBundleID else {
                            return
                        }
                        self.onObservation?(.terminal(
                            bundleID: Self.terminalAppBundleID,
                            contextID: "tty:\(tty)",
                            label: (title?.isEmpty == false) ? title! : "Terminal",
                            windowFrame: frame
                        ))
                    }
                }
            }

        case Self.iTerm2BundleID:
            appleScriptWorker.queryITerm2 { [weak self] sid, name in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, let sid, !sid.isEmpty else { return }
                        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.iTerm2BundleID else {
                            return
                        }
                        self.onObservation?(.terminal(
                            bundleID: Self.iTerm2BundleID,
                            contextID: "iterm2:\(sid)",
                            label: (name?.isEmpty == false) ? name! : "iTerm2",
                            windowFrame: frame
                        ))
                    }
                }
            }

        default:
            break
        }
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
