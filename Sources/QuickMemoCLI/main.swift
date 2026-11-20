import Darwin
import Foundation

private func currentTTYPath() -> String? {
    for fd in [STDERR_FILENO, STDOUT_FILENO, STDIN_FILENO] {
        if let cStr = ttyname(fd) {
            let path = String(cString: cStr)
            if !path.isEmpty {
                return path
            }
        }
    }
    if let envTTY = ProcessInfo.processInfo.environment["TTY"], !envTTY.isEmpty {
        return envTTY
    }
    return nil
}

private func detectTerminalContext() -> TerminalContextHint {
    let env = ProcessInfo.processInfo.environment
    let cwdName = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
    let ttyFallback = currentTTYPath().map { "tty:\($0)" }
        ?? env["TMUX_PANE"].flatMap { $0.isEmpty ? nil : "tmux:\($0)" }

    if let paneKey = env["ORCA_PANE_KEY"], !paneKey.isEmpty {
        let tabID = paneKey.split(separator: ":", maxSplits: 1).first.map(String.init) ?? paneKey
        let handle = env["ORCA_TERMINAL_HANDLE"].flatMap { $0.isEmpty ? nil : $0 }
        return TerminalContextHint(
            terminalKind: .orca,
            bundleIdentifier: "com.stablyai.orca",
            explicitContextID: "orca:\(tabID)",
            fallbackContextID: ttyFallback,
            terminalHandle: handle,
            label: cwdName
        )
    }

    if let handle = env["ORCA_TERMINAL_HANDLE"], !handle.isEmpty {
        return TerminalContextHint(
            terminalKind: .orca,
            bundleIdentifier: "com.stablyai.orca",
            explicitContextID: "orca-term:\(handle)",
            fallbackContextID: ttyFallback,
            terminalHandle: handle,
            label: cwdName
        )
    }

    if env["TERM_PROGRAM"] == "ghostty" || env["GHOSTTY_RESOURCES_DIR"] != nil {
        return TerminalContextHint(
            terminalKind: .ghostty,
            bundleIdentifier: "com.mitchellh.ghostty",
            explicitContextID: nil,
            fallbackContextID: ttyFallback ?? "ghostty:default",
            label: cwdName
        )
    }

    if env["TERM_PROGRAM"] == "Apple_Terminal" || env["TERM_SESSION_ID"] != nil {
        let explicit = ttyFallback ?? env["TERM_SESSION_ID"].map { "terminal:\($0)" }
        return TerminalContextHint(
            terminalKind: .terminalApp,
            bundleIdentifier: "com.apple.Terminal",
            explicitContextID: explicit,
            fallbackContextID: ttyFallback,
            label: cwdName
        )
    }

    if env["TERM_PROGRAM"] == "iTerm.app" || env["ITERM_SESSION_ID"] != nil {
        let explicit = env["ITERM_SESSION_ID"].map { "iterm2:\($0)" } ?? ttyFallback
        return TerminalContextHint(
            terminalKind: .iterm2,
            bundleIdentifier: "com.googlecode.iterm2",
            explicitContextID: explicit,
            fallbackContextID: ttyFallback,
            label: cwdName
        )
    }

    if let pane = env["WEZTERM_PANE"], !pane.isEmpty {
        return TerminalContextHint(
            terminalKind: .wezterm,
            bundleIdentifier: "com.github.wez.wezterm",
            explicitContextID: "wezterm:\(pane)",
            fallbackContextID: ttyFallback,
            label: cwdName
        )
    }

    return TerminalContextHint(
        terminalKind: .other,
        bundleIdentifier: nil,
        explicitContextID: ttyFallback ?? "global",
        fallbackContextID: "global",
        label: cwdName
    )
}

private func currentExecutableURL() -> URL? {
    var size: UInt32 = 0
    _ = _NSGetExecutablePath(nil, &size)
    guard size > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
    let rawPath = buffer.withUnsafeBufferPointer { ptr in
        String(cString: ptr.baseAddress!)
    }
    return URL(fileURLWithPath: rawPath).resolvingSymlinksInPath()
}

private func resolveAppBundleURL() -> URL? {
    let fm = FileManager.default
    if let envPath = ProcessInfo.processInfo.environment["QUICK_MEMO_APP"], !envPath.isEmpty {
        let url = URL(fileURLWithPath: (envPath as NSString).expandingTildeInPath)
        if fm.fileExists(atPath: url.path) {
            return url
        }
    }

    var candidates: [URL] = []
    if let exeURL = currentExecutableURL() {
        let binDir = exeURL.deletingLastPathComponent()
        let rootDir = binDir.deletingLastPathComponent()
        candidates.append(rootDir.appendingPathComponent("build/QuickMemo.app"))
        candidates.append(rootDir.appendingPathComponent("QuickMemo.app"))
        candidates.append(binDir.appendingPathComponent("QuickMemo.app"))
    }

    let home = fm.homeDirectoryForCurrentUser
    candidates.append(home.appendingPathComponent("QuickMemo/build/QuickMemo.app"))
    candidates.append(home.appendingPathComponent("Applications/QuickMemo.app"))
    candidates.append(URL(fileURLWithPath: "/Applications/QuickMemo.app"))

    return candidates.first(where: { fm.fileExists(atPath: $0.path) })
}

private func launchViaOpen(appBundleURL: URL, focus: Bool, waitForIPC: Bool) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    var args: [String] = []
    if !focus {
        args.append("-g")
    }
    args.append(appBundleURL.path)
    if waitForIPC {
        args.append(contentsOf: ["--args", "--wait-ipc"])
    }
    process.arguments = args
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice

    do {
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    } catch {
        return false
    }
}

private func launchDirectDetached(appBundleURL: URL, waitForIPC: Bool) -> Bool {
    let execURL = appBundleURL.appendingPathComponent("Contents/MacOS/QuickMemo")
    guard FileManager.default.isExecutableFile(atPath: execURL.path) else {
        return false
    }

    var fileActions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fileActions)
    defer { posix_spawn_file_actions_destroy(&fileActions) }
    posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)

    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))

    var argvStrings = [execURL.path]
    if waitForIPC {
        argvStrings.append("--wait-ipc")
    }
    let cArgs = argvStrings.map { strdup($0) }
    defer {
        for ptr in cArgs { free(ptr) }
    }
    var argv = cArgs + [nil]

    var pid: pid_t = 0
    let env = environ
    let rc = argv.withUnsafeMutableBufferPointer { buf in
        posix_spawn(&pid, execURL.path, &fileActions, &attr, buf.baseAddress, env)
    }
    return rc == 0
}

private func waitForServerAndSend(client: IPCClient, request: IPCRequest, timeoutSeconds: TimeInterval = 3.0) throws -> IPCResponse {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    var lastError: Error?
    while Date() < deadline {
        do {
            return try client.send(request, timeoutMs: 2500)
        } catch {
            lastError = error
            Thread.sleep(forTimeInterval: 0.025)
        }
    }
    throw lastError ?? IPCSocketError.connectFailed(ETIMEDOUT)
}

private func shouldActivateAfterResponse(_ request: IPCRequest, _ response: IPCResponse) -> Bool {
    guard request.focus else { return false }
    switch request.command {
    case .open:
        return true
    case .toggle:
        return response.visible == true
    case .clear:
        return request.show == true
    case .hide, .copy, .print, .setPin, .list, .export, .quit, .ping:
        return false
    }
}

private func formatSessionsList(_ sessions: [SessionSummary]) {
    if sessions.isEmpty {
        return
    }
    for s in sessions {
        let marker = s.isActive ? "*" : (s.isOpen ? "+" : "-")
        let state = s.isOpen ? (s.isCollapsed ? "mini" : "open") : "hidden"
        let colorPart = s.colorTag == .none ? "" : "[\(s.colorTag.displayName)] "
        let pagePart = s.pageCount > 1 ? " P\(s.activePageIndex + 1)/\(s.pageCount)" : ""
        print("\(marker) [\(state)] \(colorPart)\(s.label)\(pagePart) (\(L10n.charCount(s.charCount)))  [\(s.contextID)]")
    }
}

private func runCLI() -> Int32 {
    let programName = URL(fileURLWithPath: CommandLine.arguments.first ?? "memo").lastPathComponent
    let args = Array(CommandLine.arguments.dropFirst())
    let context = detectTerminalContext()

    let action: CLIAction
    do {
        action = try CLIParser.parse(arguments: args, context: context) {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        }
    } catch {
        fputs("Error: \(error.localizedDescription)\n", stderr)
        return 2
    }

    switch action {
    case .help:
        print(CLIParser.helpText(programName: programName))
        return 0
    case .version:
        print("quick-memo \(CLIParser.versionString)")
        return 0
    case .request(let request):
        let client = IPCClient()
        let alreadyRunning = client.isServerReachable()

        if !alreadyRunning {
            switch request.command {
            case .quit, .hide, .print, .list:
                return 0
            case .clear where request.show != true:
                return 0
            case .copy, .export:
                fputs("QuickMemo is not running (temporary memo is empty).\n", stderr)
                return 1
            default:
                break
            }
        }

        if alreadyRunning {
            do {
                let response = try client.send(request, timeoutMs: 2500)
                if request.command == .print, let text = response.text, !text.isEmpty {
                    print(text, terminator: text.hasSuffix("\n") ? "" : "\n")
                } else if request.command == .list, let sessions = response.sessions {
                    formatSessionsList(sessions)
                } else if request.command == .export {
                    if response.ok, let path = response.exportPath {
                        print(path)
                    } else if let msg = response.message {
                        fputs("Error exporting memo: \(msg)\n", stderr)
                    }
                }
                if shouldActivateAfterResponse(request, response), let appURL = resolveAppBundleURL() {
                    _ = launchViaOpen(appBundleURL: appURL, focus: true, waitForIPC: false)
                }
                return response.ok ? 0 : 1
            } catch {
                fputs("Error communicating with QuickMemo: \(error.localizedDescription)\n", stderr)
                return 1
            }
        }

        guard let appURL = resolveAppBundleURL() else {
            fputs("Error: QuickMemo.app not found. Run scripts/build.sh first.\n", stderr)
            return 1
        }

        let launched = launchViaOpen(appBundleURL: appURL, focus: request.focus, waitForIPC: true)
            || launchDirectDetached(appBundleURL: appURL, waitForIPC: true)
        guard launched else {
            fputs("Error: Failed to launch QuickMemo.app at \(appURL.path)\n", stderr)
            return 1
        }

        do {
            let response = try waitForServerAndSend(client: client, request: request)
            return response.ok ? 0 : 1
        } catch {
            fputs("Error: QuickMemo launched but IPC did not respond: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }
}

exit(runCLI())
