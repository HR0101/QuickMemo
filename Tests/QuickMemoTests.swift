import Darwin
import Foundation

@main
struct QuickMemoTestsRunner {
    private var failures: [String] = []
    private var passedCount = 0

    static func main() {
        var runner = QuickMemoTestsRunner()
        runner.runAll()
    }

    private mutating func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        if condition() {
            passedCount += 1
        } else {
            failures.append("FAIL [\(file):\(line)] \(message)")
        }
    }

    private mutating func expectEqual<T: Equatable>(
        _ actual: T,
        _ expected: T,
        _ message: String,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        if actual == expected {
            passedCount += 1
        } else {
            failures.append("FAIL [\(file):\(line)] \(message)\n  actual:   \(actual)\n  expected: \(expected)")
        }
    }

    private mutating func runAll() {
        do {
            testMemoBuffer()
            testMemoSessionStoreAndSubPages()
            testEditorHelpers()
            testOrcaLayoutParser()
            testTerminalDetection()
            testControllingTTY()
            testTerminalSendRouter()
            testTerminalScripts()
            testWezTermCLI()
            testProcessRunner()
            try testCLIParser()
            try testIPCRoundTrip()
        } catch {
            failures.append("Uncaught error: \(error)")
        }

        if failures.isEmpty {
            print("All \(passedCount) assertions passed.")
            exit(0)
        } else {
            for f in failures {
                fputs("\(f)\n", stderr)
            }
            fputs("\(failures.count) failure(s), \(passedCount) passed.\n", stderr)
            exit(1)
        }
    }

    private mutating func testMemoBuffer() {
        var buf = MemoBuffer()
        expectEqual(buf.text, "", "initial buffer should be empty")
        expectEqual(buf.isPinned, true, "initial buffer should be pinned by default")

        buf.applyText("最初のメモ", replace: false)
        expectEqual(buf.text, "最初のメモ", "first append sets text without leading newline")

        buf.applyText("二行目", replace: false)
        expectEqual(buf.text, "最初のメモ\n二行目", "second append inserts newline")

        buf.setText("末尾改行あり\n")
        buf.applyText("次行", replace: false)
        expectEqual(buf.text, "末尾改行あり\n次行", "append after trailing newline should not double newline")

        buf.applyText("", replace: false)
        expectEqual(buf.text, "末尾改行あり\n次行", "empty append should be a no-op")

        buf.applyText("置換テキスト", replace: true)
        expectEqual(buf.text, "置換テキスト", "replace mode overwrites existing text")

        buf.clear()
        expectEqual(buf.text, "", "clear resets buffer to empty")
    }

    private mutating func testMemoSessionStoreAndSubPages() {
        var store = MemoSessionStore()
        store.activeContextID = "ghostty:tab-1"
        var s1 = store.ensureSession(contextID: "ghostty:tab-1", label: "Tab 1")
        s1.isOpen = true
        s1.colorTag = .blue
        s1.frame = SessionRect(x: 100, y: 200, width: 440, height: 320)
        store.updateSession(s1)
        store.applyText("タブ1のページ1", replace: false, for: "ghostty:tab-1")

        var loaded1 = store.session(for: "ghostty:tab-1")!
        expectEqual(loaded1.addPage(), true, "adds sub-page 2")
        expectEqual(loaded1.pages.count, 2, "now has 2 sub-pages")
        loaded1.currentPage.text = "タブ1のページ2"
        store.updateSession(loaded1)

        expectEqual(
            store.session(for: "ghostty:tab-1")?.markdownDocument(),
            "## Page 1\n\nタブ1のページ1\n\n## Page 2\n\nタブ1のページ2",
            "markdownDocument formats multi-page session"
        )

        var s2 = store.ensureSession(contextID: "orca:tab-2", label: "Tab 2")
        s2.isOpen = true
        s2.colorTag = .green
        store.updateSession(s2)
        store.applyText("タブ2のメモ", replace: false, for: "orca:tab-2")

        let summaries = store.summaries()
        expectEqual(summaries.count, 2, "both open sessions appear in summaries")
        expectEqual(summaries.first?.colorTag, .blue, "active session summary preserves colorTag")
        expectEqual(summaries.first?.pageCount, 2, "active session summary preserves pageCount")

        var trimmed = store.session(for: "ghostty:tab-1")!
        expect(trimmed.removeCurrentPage() != nil, "removes page 2")
        expectEqual(trimmed.pages.count, 1, "back to 1 page")
        expectEqual(trimmed.removeCurrentPage(), nil, "cannot remove the last remaining page")

        store.clearAllSessions()
        expectEqual(store.session(for: "orca:tab-2")?.currentPage.text, "", "clearAllSessions clears all tabs")
    }

    private mutating func testEditorHelpers() {
        let t1 = EditorTextHelpers.toggleChecklist(in: "  テスト確認", selectedRange: NSRange(location: 4, length: 0))
        expectEqual(t1.newText, "  - [ ] テスト確認", "plain line becomes checklist keeping indent")

        let t2 = EditorTextHelpers.toggleChecklist(in: t1.newText, selectedRange: NSRange(location: 10, length: 0))
        expectEqual(t2.newText, "  - [x] テスト確認", "unchecked toggles to checked")

        let t3 = EditorTextHelpers.toggleChecklist(in: t2.newText, selectedRange: NSRange(location: 10, length: 0))
        expectEqual(t3.newText, "  - [ ] テスト確認", "checked toggles back to unchecked")

        let t4 = EditorTextHelpers.toggleChecklist(in: "- 項目", selectedRange: NSRange(location: 3, length: 0))
        expectEqual(t4.newText, "- [ ] 項目", "bullet upgrades to checklist")

        let r1 = EditorTextHelpers.handleReturnAutoList(in: "- [ ] タスク1", selectedRange: NSRange(location: 10, length: 0))
        expectEqual(r1?.newText, "- [ ] タスク1\n- [ ] ", "return continues checklist")

        let r2 = EditorTextHelpers.handleReturnAutoList(in: "- [ ] ", selectedRange: NSRange(location: 6, length: 0))
        expectEqual(r2?.newText, "", "return on empty checklist exits list")

        let r3 = EditorTextHelpers.handleReturnAutoList(in: "1. 最初", selectedRange: NSRange(location: 5, length: 0))
        expectEqual(r3?.newText, "1. 最初\n2. ", "return increments numbered list")

        let ind1 = EditorTextHelpers.indentLines(in: "a\nb", selectedRange: NSRange(location: 0, length: 3), indent: true)
        expectEqual(ind1.newText, "  a\n  b", "Tab indents selected lines")
        let ind2 = EditorTextHelpers.indentLines(in: ind1.newText, selectedRange: NSRange(location: 0, length: 7), indent: false)
        expectEqual(ind2.newText, "a\nb", "Shift+Tab unindents selected lines")

        let hit = EditorTextHelpers.toggleCheckboxIfHit(at: 3, in: "- [ ] クリック")
        expectEqual(hit?.replacement, "[x]", "click on [ ] toggles to [x]")
        let miss = EditorTextHelpers.toggleCheckboxIfHit(at: 7, in: "- [ ] クリック")
        expect(miss == nil, "click outside checkbox does not toggle")

        expectEqual(
            EditorTextHelpers.appleScriptStringLiteral("a\"b\\c\nd"),
            "\"a\\\"b\\\\c\" & linefeed & \"d\"",
            "appleScriptStringLiteral escapes quotes, backslashes, and newlines"
        )

        expectEqual(
            EditorTextHelpers.sanitizeExportFilename("foo/bar:baz"),
            "foo-bar-baz",
            "sanitizeExportFilename strips path separators"
        )
    }

    private mutating func testOrcaLayoutParser() {
        let json = """
        {
          "ok": true,
          "result": {
            "visualLayouts": [
              {
                "worktreeId": "repo::/Users/dev/project",
                "root": {
                  "type": "group",
                  "activeTabId": "tab-abc",
                  "tabs": [
                    {"tabId": "tab-111", "title": "Terminal 1"},
                    {
                      "tabId": "tab-abc",
                      "title": "Feature Branch",
                      "activeLeafId": "leaf-2",
                      "panes": {
                        "type": "pane-split",
                        "first": {"type": "terminal", "leafId": "leaf-1", "handle": "term_111", "active": false},
                        "second": {"type": "terminal", "leafId": "leaf-2", "handle": "term_222", "active": true}
                      }
                    }
                  ]
                }
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let parsed = OrcaLayoutParser.parseActiveTab(from: json)
        expectEqual(
            parsed,
            OrcaActiveTab(
                worktreeID: "repo::/Users/dev/project",
                tabID: "tab-abc",
                title: "Feature Branch",
                activeTerminalHandle: "term_222"
            ),
            "OrcaLayoutParser resolves activeTabId, title, and activeTerminalHandle"
        )
    }

    private mutating func testTerminalDetection() {
        let tty = "/dev/ttys008"

        func detect(_ env: [String: String], tty: String? = nil) -> TerminalContextHint {
            TerminalEnvironmentDetector.detect(environment: env, ttyPath: tty, label: "proj")
        }

        let ghostty = detect(["TERM_PROGRAM": "ghostty"], tty: tty)
        expectEqual(ghostty.terminalKind, .ghostty, "Ghostty is detected from TERM_PROGRAM")
        expectEqual(ghostty.explicitContextID, nil, "Ghostty tab ID is resolved by the app")
        expectEqual(ghostty.ttyPath, tty, "Ghostty hint carries the TTY used to find the originating tab")

        let terminal = detect(["TERM_PROGRAM": "Apple_Terminal", "TERM_SESSION_ID": "ABC"], tty: tty)
        expectEqual(terminal.terminalKind, .terminalApp, "Terminal.app is detected")
        expectEqual(terminal.explicitContextID, "tty:/dev/ttys008", "Terminal.app uses the same TTY ID as the watcher")

        // iTerm2 は TERM_SESSION_ID も設定する．
        let iTermEnv = ["TERM_PROGRAM": "iTerm.app", "TERM_SESSION_ID": "w0t1p0:UUID-1", "ITERM_SESSION_ID": "w0t1p0:UUID-1"]
        let iTerm = detect(iTermEnv, tty: tty)
        expectEqual(iTerm.terminalKind, .iterm2, "iTerm2 is not mistaken for Terminal.app")
        expectEqual(iTerm.explicitContextID, "iterm2:UUID-1", "ITERM_SESSION_ID is normalized to the AppleScript unique ID")
        expectEqual(
            detect(["TERM_SESSION_ID": "w0t1p0:UUID-1", "ITERM_SESSION_ID": "w0t1p0:UUID-1"]).terminalKind,
            .iterm2,
            "iTerm2 is detected without TERM_PROGRAM"
        )

        let wezterm = detect(["TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "3"], tty: tty)
        expectEqual(wezterm.explicitContextID, "wezterm:3", "WezTerm pane ID is used")

        let warp = detect(["TERM_PROGRAM": "WarpTerminal"], tty: tty)
        expectEqual(warp.terminalKind, .warp, "Warp is detected")
        expectEqual(warp.explicitContextID, TerminalContextID.warp, "Warp shares one app-wide memo")

        let orca = detect(["ORCA_PANE_KEY": "tab-1:leaf-2", "ORCA_TERMINAL_HANDLE": "term_9", "TERM_PROGRAM": "ghostty"])
        expectEqual(orca.explicitContextID, "orca:tab-1", "Orca tab ID comes from ORCA_PANE_KEY")
        expectEqual(orca.terminalHandle, "term_9", "Orca handle is preserved")
        expectEqual(
            detect(["ORCA_TERMINAL_HANDLE": "term_9"]).explicitContextID,
            "orca-term:term_9",
            "Orca handle alone still identifies the terminal"
        )

        // 別のターミナルから起動したアプリは，起動元の変数を継承する．
        let vscode = detect(["TERM_PROGRAM": "vscode", "GHOSTTY_RESOURCES_DIR": "/x", "TERM_SESSION_ID": "ABC"], tty: tty)
        expectEqual(vscode.terminalKind, .other, "inherited variables do not override TERM_PROGRAM")
        expectEqual(vscode.explicitContextID, "tty:/dev/ttys008", "unsupported terminals fall back to the TTY")

        // tmux 内の ID は，tmux サーバーを起動したタブのものなので使わない．
        let tmux = detect(["TERM_PROGRAM": "tmux", "TMUX": "/tmp/s,1,0", "ITERM_SESSION_ID": "w0t0p0:OLD"], tty: tty)
        expectEqual(tmux.terminalKind, .iterm2, "the outer terminal is inferred inside tmux")
        expectEqual(tmux.explicitContextID, nil, "stale iTerm2 session IDs are not trusted inside tmux")

        let unknown = detect([:])
        expectEqual(unknown.terminalKind, .other, "empty environment is not attributed to any terminal")
        expectEqual(unknown.explicitContextID, "global", "missing tab ID falls back to the global memo")
    }

    private mutating func testControllingTTY() {
        // AI CLI の子プロセス → AI CLI → シェル の並びを再現する．
        let tree: [pid_t: ControllingTTY.ProcessNode] = [
            30: .init(parentPID: 20, ttyPath: nil),
            20: .init(parentPID: 10, ttyPath: "/dev/ttys008"),
            10: .init(parentPID: 1, ttyPath: "/dev/ttys001"),
            40: .init(parentPID: 1, ttyPath: nil),
            50: .init(parentPID: 50, ttyPath: nil),
        ]
        expectEqual(
            ControllingTTY.resolve(startingAt: 30) { tree[$0] },
            "/dev/ttys008",
            "TTY is inherited from the nearest ancestor that has one"
        )
        expectEqual(ControllingTTY.resolve(startingAt: 40) { tree[$0] }, nil, "no TTY up to launchd returns nil")
        expectEqual(ControllingTTY.resolve(startingAt: 50) { tree[$0] }, nil, "a process cycle terminates")
        expectEqual(ControllingTTY.resolve(startingAt: 99) { tree[$0] }, nil, "an unknown process returns nil")
        expectEqual(ControllingTTY.systemLookup(getpid())?.parentPID, getppid(), "sysctl lookup reads the parent PID")
    }

    private mutating func testTerminalSendRouter() {
        func route(_ id: String?, handle: String? = nil, known: String? = nil) -> TerminalSendRoute {
            TerminalSendRouter.route(contextID: id, terminalHandle: handle, knownBundleID: known)
        }

        expectEqual(route("ghostty:tab-1"), .ghostty(tabID: "tab-1"), "Ghostty tab is targeted by ID")
        expectEqual(route("iterm2:UUID-1"), .iterm2(sessionID: "UUID-1"), "iTerm2 session is targeted by ID")
        expectEqual(route("wezterm:3"), .wezterm(paneID: 3), "WezTerm pane is targeted by ID")
        expectEqual(route("orca:tab-1", handle: "term_1"), .orca(terminalHandle: "term_1"), "Orca uses the known handle")
        expectEqual(route("orca-term:term_2"), .orca(terminalHandle: "term_2"), "Orca handle context is targeted directly")

        // タブを特定できない場合は，前面のタブへ送らずクリップボードを使う．
        let clipboardCases: [(String?, String?, String?)] = [
            ("ghostty:default", nil, TerminalBundleID.ghostty),
            ("iterm2:default", nil, TerminalBundleID.iTerm2),
            ("wezterm:default", nil, TerminalBundleID.wezterm),
            ("wezterm:abc", nil, TerminalBundleID.wezterm),
            ("orca:tab-1", nil, TerminalBundleID.orca),
            ("tty:/dev/ttys001", TerminalBundleID.terminalApp, TerminalBundleID.terminalApp),
            ("tty:/dev/ttys001", nil, nil),
            ("tmux:%1", nil, nil),
            (TerminalContextID.warp, nil, TerminalBundleID.warp),
            ("global", nil, nil),
            (nil, nil, nil),
        ]
        for (id, known, expected) in clipboardCases {
            expectEqual(
                route(id, known: known),
                .clipboard(activateBundleID: expected),
                "\(id ?? "nil") must not be sent to a guessed tab"
            )
        }
    }

    private mutating func testTerminalScripts() {
        let hostile = "a\" & (do shell script \"id\") & \"\\\n$(id) `id` '; 日本語"
        var error: NSDictionary?
        let evaluated = NSAppleScript(source: EditorTextHelpers.appleScriptStringLiteral(hostile))?
            .executeAndReturnError(&error)
        expectEqual(evaluated?.stringValue, hostile, "AppleScript literal round-trips quotes, backslashes and newlines")

        let ghostty = TerminalScripts.ghosttySend(text: hostile, tabID: "tab-1", submit: true)
        expect(ghostty.contains("send key \"enter\""), "submit presses Enter")
        expect(!ghostty.contains("front window"), "Ghostty send never falls back to the front window")
        expect(
            !TerminalScripts.ghosttySend(text: "x", tabID: "tab-1", submit: false).contains("send key"),
            "paste-only does not press Enter"
        )

        let iTerm = TerminalScripts.iTerm2Send(text: "x", sessionID: "UUID-1", submit: false)
        expect(iTerm.contains("\"UUID-1\"") && iTerm.contains("newline NO"), "iTerm2 send targets a session without Enter")
        expect(!iTerm.contains("current session"), "iTerm2 send never falls back to the current session")
    }

    private mutating func testWezTermCLI() {
        let json = Data("""
        [{"pid": 100, "focused_pane_id": 4}, {"pid": 200, "focused_pane_id": 7}, {"pid": 300, "focused_pane_id": null}]
        """.utf8)
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: json, guiPID: 200), 7, "focused pane of the GUI process is used")
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: json, guiPID: 300), nil, "no focused pane returns nil")
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: json, guiPID: 999), nil, "an unknown client returns nil")
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: Data("oops".utf8), guiPID: 200), nil, "invalid JSON returns nil")
    }

    private mutating func testProcessRunner() {
        let timeout: TimeInterval = 5
        let special = "a b;$(id)`id`'\"\\*"
        let echoed = ProcessRunner.run(executablePath: "/bin/echo", arguments: ["-n", special], timeout: timeout)
        expectEqual(
            echoed.map { String(decoding: $0.standardOutput, as: UTF8.self) },
            special,
            "arguments reach the command without shell expansion"
        )

        // パイプの容量（64KB）を超えても停止しないことを確かめる．
        let large = String(repeating: "x", count: 1_000_000)
        let piped = ProcessRunner.run(executablePath: "/bin/cat", arguments: [], standardInput: large, timeout: timeout)
        expectEqual(piped?.standardOutput.count, large.utf8.count, "large stdin and stdout do not deadlock")

        let ignored = ProcessRunner.run(
            executablePath: "/usr/bin/true", arguments: [], standardInput: large, timeout: timeout
        )
        expectEqual(ignored?.exitCode, 0, "a command that ignores stdin does not crash the app")

        let failed = ProcessRunner.run(executablePath: "/usr/bin/false", arguments: [], timeout: timeout)
        expectEqual(failed?.succeeded, false, "a non-zero exit code is reported")
        expect(
            ProcessRunner.run(executablePath: "/nonexistent/tool", arguments: [], timeout: timeout) == nil,
            "a missing command returns nil"
        )

        let started = Date()
        let hung = ProcessRunner.run(executablePath: "/bin/sleep", arguments: ["30"], timeout: 0.2)
        expect(hung == nil, "a hung command times out")
        expect(Date().timeIntervalSince(started) < 3, "a hung command is stopped promptly")
    }

    private mutating func testCLIParser() throws {
        let ctx = TerminalContextHint(
            terminalKind: .orca,
            bundleIdentifier: "com.stablyai.orca",
            explicitContextID: "orca:tab-1",
            terminalHandle: "term_123",
            label: "my-project"
        )

        expectEqual(
            try CLIParser.parse(arguments: ["--page", "2", "--color", "blue", "調査メモ"], context: ctx),
            .request(IPCRequest(
                command: .open,
                text: "調査メモ",
                replace: false,
                focus: true,
                pin: nil,
                pageIndex: 2,
                color: .blue,
                context: ctx
            )),
            "--page and --color parse cleanly"
        )

        expectEqual(
            try CLIParser.parse(arguments: ["--export"]),
            .request(IPCRequest(command: .export, exportPath: nil)),
            "--export without path parses cleanly"
        )

        expectEqual(
            try CLIParser.parse(arguments: ["--export", "/tmp/out.md"]),
            .request(IPCRequest(command: .export, exportPath: "/tmp/out.md")),
            "--export with path parses cleanly"
        )

        expectEqual(
            try CLIParser.parse(arguments: ["--export=/tmp/eq.md"]),
            .request(IPCRequest(command: .export, exportPath: "/tmp/eq.md")),
            "--export=path parses cleanly"
        )

        var badPage = false
        do {
            _ = try CLIParser.parse(arguments: ["--page", "9"])
        } catch is CLIParseError {
            badPage = true
        }
        expect(badPage, "invalid --page throws CLIParseError")

        var badColor = false
        do {
            _ = try CLIParser.parse(arguments: ["--color", "pink"])
        } catch is CLIParseError {
            badColor = true
        }
        expect(badColor, "invalid --color throws CLIParseError")
    }

    private mutating func testIPCRoundTrip() throws {
        let dir = "/tmp/qm-test-\(getpid())"
        let sock = "\(dir)/ipc.sock"
        defer {
            _ = Darwin.unlink(sock)
            _ = Darwin.rmdir(dir)
        }

        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var store = MemoSessionStore()
        }
        let box = Box()

        let server = IPCServer(socketPath: sock) { request, reply in
            box.lock.lock()
            defer { box.lock.unlock() }
            let ctxID = request.context?.explicitContextID ?? "global"
            switch request.command {
            case .ping:
                reply(IPCResponse(ok: true, visible: false, pinned: true))
            case .open:
                box.store.activeContextID = ctxID
                var s = box.store.ensureSession(contextID: ctxID, label: request.context?.label)
                s.isOpen = true
                if let p = request.pageIndex {
                    s.selectPage(oneBased: p)
                }
                if let c = request.color {
                    s.colorTag = c
                }
                box.store.updateSession(s)
                if let t = request.text {
                    box.store.applyText(t, replace: request.replace, for: ctxID)
                }
                reply(IPCResponse(ok: true, visible: true, pinned: true, contextID: ctxID))
            case .print:
                var s = box.store.session(for: ctxID)
                if let p = request.pageIndex {
                    s?.selectPage(oneBased: p)
                }
                reply(IPCResponse(ok: true, text: s?.currentPage.text ?? "", visible: true, pinned: true, contextID: ctxID))
            case .list:
                reply(IPCResponse(ok: true, sessions: box.store.summaries()))
            case .clear:
                if request.all == true {
                    box.store.clearAllSessions()
                } else {
                    box.store.clearSession(for: ctxID)
                }
                reply(IPCResponse(ok: true, message: "Cleared", visible: false, pinned: true))
            default:
                reply(IPCResponse(ok: true))
            }
        }

        try server.start()
        defer { server.stop() }

        let client = IPCClient(socketPath: sock)
        expect(client.isServerReachable(), "client should reach running server")

        let ctx1 = TerminalContextHint(terminalKind: .orca, explicitContextID: "orca:tab-A", terminalHandle: "term_1", label: "Tab A")
        _ = try client.send(IPCRequest(command: .open, text: "ページ1", pageIndex: 1, color: .amber, context: ctx1))
        _ = try client.send(IPCRequest(command: .open, text: "ページ2", pageIndex: 2, context: ctx1))

        let p1 = try client.send(IPCRequest(command: .print, pageIndex: 1, context: ctx1))
        expectEqual(p1.text, "ページ1", "IPC print --page 1 returns page 1")
        let p2 = try client.send(IPCRequest(command: .print, pageIndex: 2, context: ctx1))
        expectEqual(p2.text, "ページ2", "IPC print --page 2 returns page 2")

        let listResp = try client.send(IPCRequest(command: .list))
        expectEqual(listResp.sessions?.first?.colorTag, .amber, "list preserves colorTag")
        expectEqual(listResp.sessions?.first?.pageCount, 2, "list preserves pageCount")

        server.stop()
        Thread.sleep(forTimeInterval: 0.05)
        expect(access(sock, F_OK) != 0, "socket file should be removed after stop()")
    }
}
