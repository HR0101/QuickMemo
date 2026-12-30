import Darwin
import Foundation

private func detectTerminalContext() -> TerminalContextHint {
    let environment = ProcessInfo.processInfo.environment
    let envTTY = environment["TTY"].flatMap { $0.isEmpty ? nil : $0 }
    let workingDirectory = FileManager.default.currentDirectoryPath
    let tmuxPane = TmuxPane(environment: environment).flatMap { $0.contains(getpid()) ? $0 : nil }
    var context = TerminalEnvironmentDetector.detect(
        environment: environment,
        ttyPath: ControllingTTY.currentPath() ?? envTTY,
        label: URL(fileURLWithPath: workingDirectory).lastPathComponent,
        tmuxPane: tmuxPane
    )
    context.workingDirectory = workingDirectory
    return context
}

/// クリップボードを読む上限（秒）．
private let clipboardTimeout: TimeInterval = 3

private func clipboardText() -> String? {
    let output = ProcessRunner.run(
        executablePath: "/usr/bin/pbpaste", arguments: ["-Prefer", "txt"],
        extraEnvironment: ["LC_ALL": "en_US.UTF-8"], timeout: clipboardTimeout
    )
    return output.flatMap { $0.succeeded ? String(data: $0.standardOutput, encoding: .utf8) : nil }
}

/// 変数を，コマンドを実行した場所の情報に置き換える．
private func expandedTemplate(_ text: String, folder: String?) -> ExpandedTemplate {
    let template = PromptTemplate(text)
    let values = TemplateValues(folder: folder, clipboard: template.variables.contains(.clipboard) ? clipboardText() : nil)
    return template.expanded(values.text(for:))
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

/// `open` が応答しないときに CLI を待たせ続けないための上限（秒）．
private let launchTimeout: TimeInterval = 10

private func launchViaOpen(appBundleURL: URL, focus: Bool, waitForIPC: Bool) -> Bool {
    var args: [String] = []
    if !focus {
        args.append("-g")
    }
    args.append(appBundleURL.path)
    if waitForIPC {
        args.append(contentsOf: ["--args", "--wait-ipc"])
    }
    let output = ProcessRunner.run(executablePath: "/usr/bin/open", arguments: args, timeout: launchTimeout)
    return output?.succeeded == true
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

/// 起動したアプリが，受け付けを始めるまで待つ上限（秒）．
private let readyTimeout: TimeInterval = 3
/// 返事を待つ上限（ミリ秒）．起動した直後は，タブを調べるのに時間がかかることがある．
private let responseTimeoutMs = 2500
private let firstResponseTimeoutMs = 5000

/// 届いた依頼を後で実行するか．読み取るだけのコマンドは，もう一度実行すればよい．
private func isCarriedOutLater(_ command: MemoCommand) -> Bool {
    switch command {
    case .open, .toggle, .hide, .clear, .copy, .setPin, .export, .archive, .restore, .undelete, .quit, .agent: return true
    case .print, .list, .search, .ping, .readForAI: return false
    }
}

/// 失敗した理由を表示する．返事がないだけのときは，同じ文章を二重に加えないように知らせる．
private func reportCommunicationFailure(_ error: Error, for request: IPCRequest) -> Int32 {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    if case IPCSocketError.noResponse = error, isCarriedOutLater(request.command) {
        let hint = L10n.tr(
            ja: "コマンドは届いているため，後で実行されます．もう一度実行する必要はありません",
            en: "The command was delivered and will run later. You do not need to run it again"
        )
        fputs("\(hint)\n", stderr)
    }
    return 1
}

private func shouldActivateAfterResponse(_ request: IPCRequest, _ response: IPCResponse) -> Bool {
    guard request.focus, response.hiddenForPrivacy != true, response.keptInBackground != true else { return false }
    switch request.command {
    case .open:
        return true
    case .toggle:
        return response.visible == true
    case .clear:
        return request.show == true
    case .restore, .undelete:
        return response.ok
    case .hide, .copy, .print, .setPin, .list, .export, .archive, .search, .quit, .ping, .agent, .readForAI:
        return false
    }
}

/// バックグラウンドのアプリは自分では前面に出られないことがあるため，利用者が実行した CLI から前面に出す．
private func activateIfNeeded(after response: IPCResponse, to request: IPCRequest, appURL: URL?) {
    guard shouldActivateAfterResponse(request, response), let appURL else { return }
    _ = launchViaOpen(appBundleURL: appURL, focus: true, waitForIPC: false)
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
        print("\(marker) [\(state)] \(colorPart)\(s.label)\(pagePart) (\(s.details))  [\(s.contextID)]")
    }
}

private func formatSearchResults(_ results: [MemoSearchResult]) {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    for result in results {
        print("\(formatter.string(from: result.updatedAt))  \(result.label)  [\(result.contextID)]")
        print("    \(result.snippet)")
    }
}

private func unknownErrorMessage() -> String {
    L10n.tr(ja: "原因が分からないエラーです", en: "unknown error")
}

/// 応答の内容を表示し，終了コードを返す．
private func report(_ response: IPCResponse, for request: IPCRequest) -> Int32 {
    switch request.command {
    case .print where !response.ok, .copy where !response.ok:
        if let message = response.message { fputs("\(message)\n", stderr) }
    case .print:
        if let text = response.text, !text.isEmpty {
            print(text, terminator: text.hasSuffix("\n") ? "" : "\n")
        }
    case .list:
        formatSessionsList(response.sessions ?? [])
    case .search where response.ok:
        formatSearchResults(response.searchResults ?? [])
    case .export where response.exportPaths != nil:
        // 一部だけ書き出せたときも，書き出せた場所を表示する．
        response.exportPaths?.forEach { print($0) }
        if let message = response.message { fputs("\(message)\n", stderr) }
    case .export where response.ok, .archive where response.ok:
        if let path = response.exportPath { print(path) }
    case .export:
        let reason = response.message ?? unknownErrorMessage()
        fputs(L10n.tr(ja: "Error: 書き出せませんでした: \(reason)", en: "Error exporting memo: \(reason)") + "\n", stderr)
    case .search, .restore, .undelete, .archive:
        if let message = response.message { fputs("\(message)\n", stderr) }
    default:
        if !response.ok, let message = response.message { fputs("\(message)\n", stderr) }
    }
    if response.ok, response.hiddenForPrivacy == true, request.command.showsMemo(show: request.show) {
        let message = L10n.tr(
            ja: "プライバシーモードのため，メモは表示していません．メニューバーの QuickMemo から解除できます",
            en: "The memo is hidden by Privacy Mode. Turn it off from QuickMemo in the menu bar"
        )
        fputs("\(message)\n", stderr)
    } else if response.ok, response.keptInBackground == true, request.focus {
        // 使用中か，見ていないタブで実行したときに，メモが出ない理由を伝える．
        let message = L10n.tr(
            ja: "ほかの作業を妨げないように，画面を変えず，このタブのメモに反映しました",
            en: "Applied to this tab's memo without changing the screen, so as not to interrupt other work"
        )
        fputs("\(message)\n", stderr)
    }
    return response.ok ? 0 : 1
}

private func oldAppMessage() -> String {
    L10n.tr(
        ja: "起動中の QuickMemo が古いため，状態を読み取れません．QuickMemo を起動し直してください",
        en: "The running QuickMemo is too old for this command. Restart QuickMemo"
    )
}

/// 状態を読み取って表示する．ステータスバーなどが繰り返し呼んでも，終了した QuickMemo を起動し直さない．
private func runQuery(_ request: IPCRequest, format: QueryFormat) -> Int32 {
    let isRunning: Bool
    let response: IPCResponse
    do {
        response = try IPCClient().send(request, timeoutMs: responseTimeoutMs)
        isRunning = true
    } catch let error as IPCSocketError where error.isNotRunning {
        response = IPCResponse(ok: true, searchResults: [], tabs: [])
        isRunning = false
    } catch {
        return reportFailure(error.localizedDescription, asJSON: format == .json, exitCode: 1)
    }
    guard response.ok else {
        return reportFailure(response.message ?? unknownErrorMessage(), asJSON: format == .json, exitCode: 1)
    }
    guard let tabs = response.tabs else {
        return reportFailure(oldAppMessage(), asJSON: format == .json, exitCode: 1)
    }

    guard format == .json else {
        if let line = tabs.first?.statusLine { print(line) }
        return 0
    }
    return printJSON {
        switch request.command {
        case .list: return try MemoJSON.tabs(tabs, isRunning: isRunning)
        case .search: return try MemoJSON.results(response.searchResults ?? [], isRunning: isRunning)
        default: return try MemoJSON.tab(tabs.first, isRunning: isRunning)
        }
    }
}

/// フックの出力は AI に渡ることがあるため，うまくいったときは何も表示しない．
private func runNotification(_ request: IPCRequest) -> Int32 {
    do {
        let response = try IPCClient().send(request, timeoutMs: responseTimeoutMs)
        return response.ok ? 0 : reportFailure(response.message ?? unknownErrorMessage(), asJSON: false, exitCode: 1)
    } catch let error as IPCSocketError where error.isNotRunning || error.isBlocked {
        // フックから何度も呼ばれるため，つながらないだけでは AI CLI の作業を妨げない．
        return 0
    } catch {
        return reportFailure(error.localizedDescription, asJSON: false, exitCode: 1)
    }
}

/// メモの文章だけを標準出力に出す．AI が文章と取り違えないよう，ほかの知らせは標準エラーに出す．
private func runReadForAI(_ request: IPCRequest) -> Int32 {
    do {
        let response = try IPCClient().send(request, timeoutMs: responseTimeoutMs)
        guard response.ok else {
            let isOldApp = response.message == IPCResponse.unknownRequestMessage
            return reportFailure(isOldApp ? oldAppMessage() : response.message ?? unknownErrorMessage(), asJSON: false, exitCode: 1)
        }
        if let text = response.text {
            print(text, terminator: text.hasSuffix("\n") ? "" : "\n")
        } else if let message = response.message {
            fputs("\(message)\n", stderr)
        }
        return 0
    } catch let error as IPCSocketError where error.isNotRunning {
        let message = L10n.tr(ja: "QuickMemo が起動していないため，メモを読めません", en: "QuickMemo is not running, so there is no memo to read")
        return reportFailure(message, asJSON: false, exitCode: 1)
    } catch {
        return reportFailure(error.localizedDescription, asJSON: false, exitCode: 1)
    }
}

/// 保存されている設定を読むだけで，変えたり，アプリを起動したりはしない．
private func runConfig(_ task: ConfigTask, asJSON: Bool) -> Int32 {
    let report = SettingsReport(values: UserDefaults.standard.persistentDomain(forName: AutomationPermission.bundleID) ?? [:])
    switch task {
    case .show where asJSON:
        return printJSON { try MemoJSON.settings(report) }
    case .show:
        print(report.text())
        return 0
    case .validate:
        print(report.problemText())
        return report.problems.isEmpty ? 0 : 1
    case .export:
        do {
            FileHandle.standardOutput.write(try report.propertyList())
            return 0
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }
}

private func printJSON(_ makeText: () throws -> String) -> Int32 {
    do {
        print(try makeText())
        return 0
    } catch {
        fputs("Error: \(error.localizedDescription)\n", stderr)
        return 1
    }
}

/// JSON を求められたときは，エラーも JSON で標準出力に出す．
private func reportFailure(_ message: String, asJSON: Bool, exitCode: Int32) -> Int32 {
    if asJSON {
        _ = printJSON { try MemoJSON.failure(message) }
    } else {
        fputs("Error: \(message)\n", stderr)
    }
    return exitCode
}

/// 起動していなくても，保存されたメモが対象になり得る操作か．
private func needsSavedMemos(_ command: MemoCommand) -> Bool {
    switch command {
    case .print, .list, .clear, .copy, .export, .archive, .search, .restore: return true
    case .open, .toggle, .hide, .setPin, .undelete, .quit, .ping, .agent, .readForAI: return false
    }
}

private func runCLI() -> Int32 {
    let programName = URL(fileURLWithPath: CommandLine.arguments.first ?? "memo").lastPathComponent
    let args = Array(CommandLine.arguments.dropFirst())
    let context = detectTerminalContext()

    let templates = PromptTemplateStore()

    let action: CLIAction
    do {
        action = try CLIParser.parse(
            arguments: args,
            context: context,
            expandedTemplate: { expandedTemplate(try templates.text(named: $0), folder: context.workingDirectory) },
            stdinText: {
                let piped = PipedText(FileHandle.standardInput.readDataToEndOfFile())
                if let notice = piped.notice { fputs("\(notice)\n", stderr) }
                return piped.text
            }
        )
    } catch {
        // 2 を返すと，AI CLI のフックでは，入力した指示や処理の終了が取り消されてしまう．
        let exitCode: Int32 = args.first == CLIParser.agentOption ? 1 : 2
        return reportFailure(error.localizedDescription, asJSON: args.contains(CLIParser.jsonOption), exitCode: exitCode)
    }

    switch action {
    case .help:
        print(CLIParser.helpText(programName: programName))
        return 0
    case .version:
        print("quick-memo \(CLIParser.versionString)")
        return 0
    case .diagnose(let copies):
        return Doctor(executable: currentExecutableURL(), app: resolveAppBundleURL(), terminal: context).run(copies: copies)
    case .config(let task, let asJSON):
        return runConfig(task, asJSON: asJSON)
    case .completions(let shell):
        print(CLICompletions.script(for: shell), terminator: "")
        return 0
    case .listTemplates(let asJSON):
        if asJSON {
            return printJSON { try MemoJSON.templates(templates.names()) }
        }
        templates.names().forEach { print($0) }
        return 0
    case .notify(let request):
        return runNotification(request)
    case .readForAI(let request):
        return runReadForAI(request)
    case .query(let request, let format):
        return runQuery(request, format: format)
    case .saveTemplate(let name, let overwrite, let request):
        do {
            let client = IPCClient()
            let response = try client.isServerRunning() ? try client.send(request, timeoutMs: responseTimeoutMs) : nil
            if let response, !response.ok { return report(response, for: request) }
            try templates.save(response?.text ?? "", named: name, overwrite: overwrite)
            return 0
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            return 1
        }
    case .deleteTemplate(let name):
        do {
            try templates.delete(named: name)
            return 0
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            return 1
        }
    case .request(let request):
        let client = IPCClient()
        let alreadyRunning: Bool
        do {
            alreadyRunning = try client.isServerRunning()
        } catch {
            return reportCommunicationFailure(error, for: request)
        }
        let hasSavedMemos = FileManager.default.fileExists(atPath: MemoArchiveFile().url.path)

        if !alreadyRunning, !(hasSavedMemos && needsSavedMemos(request.command)) {
            switch request.command {
            case .quit, .hide, .print, .list:
                return 0
            case .clear where request.show != true:
                return 0
            case .copy, .export, .archive:
                let message = L10n.tr(
                    ja: "QuickMemo が起動していないため，メモはありません", en: "QuickMemo is not running, so there is no memo"
                )
                fputs("\(message)\n", stderr)
                return 1
            case .undelete:
                let message = L10n.tr(
                    ja: "QuickMemo が起動していないため，戻せるメモはありません",
                    en: "QuickMemo is not running, so there are no deleted memos to restore"
                )
                fputs("\(message)\n", stderr)
                return 1
            default:
                break
            }
        }

        if alreadyRunning {
            do {
                let response = try client.send(request, timeoutMs: responseTimeoutMs)
                activateIfNeeded(after: response, to: request, appURL: resolveAppBundleURL())
                return report(response, for: request)
            } catch {
                return reportCommunicationFailure(error, for: request)
            }
        }

        guard let appURL = resolveAppBundleURL() else {
            let message = L10n.tr(
                ja: "QuickMemo.app が見つかりません．インストールし直すか，リポジトリの scripts/build.sh を実行してください",
                en: "QuickMemo.app was not found. Install QuickMemo again, or run scripts/build.sh in the repository"
            )
            fputs("Error: \(message)\n", stderr)
            return 1
        }

        // 見ていないタブで実行したかどうかは，アプリが調べるまで分からない．前面に出すのは，返事を受け取ってからにする．
        let launched = launchViaOpen(appBundleURL: appURL, focus: false, waitForIPC: true)
            || launchDirectDetached(appBundleURL: appURL, waitForIPC: true)
        guard launched else {
            let message = L10n.tr(
                ja: "QuickMemo.app を起動できませんでした: \(appURL.path)", en: "Failed to launch QuickMemo.app at \(appURL.path)"
            )
            fputs("Error: \(message)\n", stderr)
            return 1
        }

        do {
            let response = try client.sendWhenReady(
                request, readyTimeout: readyTimeout, responseTimeoutMs: firstResponseTimeoutMs
            )
            activateIfNeeded(after: response, to: request, appURL: appURL)
            return report(response, for: request)
        } catch {
            guard (error as? IPCSocketError)?.isNotRunning == true else {
                return reportCommunicationFailure(error, for: request)
            }
            let message = L10n.tr(
                ja: "QuickMemo を起動しましたが，まだ受け付けを始めていません", en: "QuickMemo launched but is not ready yet"
            )
            fputs("Error: \(message)\n", stderr)
            if MemoCipher.isSealedFile(at: MemoArchiveFile().url) {
                let hint = L10n.tr(
                    ja: "保存したメモは暗号化されています．キーチェーンの使用を許可する画面が出ていれば，答えてからもう一度実行してください",
                    en: "Saved memos are encrypted. If macOS is asking for keychain access, answer it, then run this again"
                )
                fputs("\(hint)\n", stderr)
            }
            return 1
        }
    }
}

exit(runCLI())
