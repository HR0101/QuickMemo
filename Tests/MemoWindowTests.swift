import AppKit

/// メモのウインドウと保存を，画面に出さずに確かめる．利用者の設定，クリップボード，キーチェーンには触れない．
@main
@MainActor
final class MemoWindowTestsRunner {
    /// 鍵を，キーチェーンではなくメモリに置く．
    private final class MemoryKeyStore: MemoKeyStore, @unchecked Sendable {
        private var key: Data?

        func load() throws -> Data? { key }
        func save(_ key: Data) throws { self.key = key }
        func delete() throws { key = nil }
    }

    private static let runLoopTime: TimeInterval = 0.05

    private let directory: URL
    private var failures: [String] = []
    private var passedCount = 0

    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        // まとめたアプリではないため，設定はこのテストのプロセス名の領域に入る．
        let domain = ProcessInfo.processInfo.processName
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("QuickMemoWindowTests-\(getpid())")
        setenv("QUICK_MEMO_DATA_DIR", directory.path, 1)
        setenv("QUICK_MEMO_ICLOUD_DIR", directory.appendingPathComponent("iCloud").path, 1)
        UserDefaults.standard.removePersistentDomain(forName: domain)

        let runner = MemoWindowTestsRunner(directory: directory)
        runner.runAll()

        UserDefaults.standard.removePersistentDomain(forName: domain)
        try? FileManager.default.removeItem(at: directory)
        exit(runner.report())
    }

    private init(directory: URL) {
        self.directory = directory
    }

    private func runAll() {
        do {
            testCommandsForAnotherTab()
            testPages()
            testCommandsWhileNotInUse()
            testCommandsForAnotherTabWhileInUse()
            testAppendingWhileInUse()
            testAppendingInViewMode()
            testAppendingWhileComposing()
            testRememberedSizes()
            testSendingSecrets()
            testCopyingSecrets()
            testTemplateDialogs()
            try testUnreadableHistory()
            try testUnreadableMemos()
        } catch {
            failures.append("UNCAUGHT ERROR: \(error)")
        }
    }

    private func report() -> Int32 {
        guard failures.isEmpty else {
            failures.forEach { print($0) }
            print("\(failures.count) failure(s), \(passedCount) passed.")
            return 1
        }
        print("All \(passedCount) window assertions passed.")
        return 0
    }

    private func expect(
        _ condition: @autoclosure () -> Bool, _ message: String, line: UInt = #line
    ) {
        if condition() {
            passedCount += 1
        } else {
            failures.append("FAIL [MemoWindowTests.swift:\(line)] \(message)")
        }
    }

    private func expectEqual<T: Equatable>(
        _ actual: T, _ expected: T, _ message: String, line: UInt = #line
    ) {
        expect(actual == expected, "\(message)\n  actual:   \(actual)\n  expected: \(expected)", line: line)
    }

    // MARK: - 準備

    /// - Parameter isInUse: 利用者が QuickMemo を使っているとみなすか．
    private func makeController(isInUse: Bool = false) -> MemoWindowController {
        let controller = MemoWindowController()
        controller.window?.alphaValue = 0
        controller.window?.ignoresMouseEvents = true
        controller.pasteboard = NSPasteboard(name: NSPasteboard.Name("QuickMemoWindowTests-\(getpid())"))
        controller.isAppActive = { isInUse }
        return controller
    }

    private func open(_ contextID: String, _ text: String, in controller: MemoWindowController) {
        controller.openSession(
            contextID: contextID, label: contextID, terminalWindowFrame: nil, text: text, replace: true, focus: false
        )
    }

    private func send(
        _ text: String?, to contextID: String, in controller: MemoWindowController,
        replace: Bool = false, page: Int? = nil, color: MemoColorTag? = nil
    ) -> Bool {
        controller.openSessionFromCommand(
            contextID: contextID, label: contextID, terminalWindowFrame: nil, text: text, replace: replace,
            pageIndexOneBased: page, colorTag: color, focus: false
        )
    }

    private func clear(_ contextID: String, page: Int? = nil, in controller: MemoWindowController) {
        controller.clearSession(
            contextID: contextID, pageIndexOneBased: page, showWindow: false, focus: false, label: contextID,
            terminalWindowFrame: nil
        )
    }

    private func close(_ controller: MemoWindowController) {
        controller.window?.orderOut(nil)
    }

    private func texts(_ contextID: String, in controller: MemoWindowController) -> [String]? {
        controller.sessionSnapshot(for: contextID)?.pages.map(\.text)
    }

    private func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func find<View: NSView>(_ type: View.Type, in controller: MemoWindowController) -> View {
        guard let content = controller.window?.contentView,
              let view = descendants(of: content).lazy.compactMap({ $0 as? View }).first
        else { fatalError("\(type) is not in the window") }
        return view
    }

    private func runLoop() {
        RunLoop.main.run(until: Date().addingTimeInterval(Self.runLoopTime))
    }

    private func type(_ text: String, in editor: MemoTextView) {
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// 右上に出ている文字数か知らせ．
    private func statusText(of controller: MemoWindowController) -> String {
        guard let content = controller.window?.contentView else { return "" }
        return descendants(of: content).compactMap { $0 as? NSTextField }.map(\.stringValue).joined(separator: "\n")
    }

    /// 本物の形式に似せた，使えないキー．公開しても，鍵の検査に引っかからないように組み立てる．
    private static let fakeSecret = ["gh", "p_", String(repeating: "a1B2", count: 9)].joined()

    // MARK: - 秘密の情報

    /// 実行する前には確かめ，貼り付けだけのときは知らせる．
    private func testSendingSecrets() {
        AppPreferences.shared.confirmsRiskySend = true
        let controller = makeController()
        var warnings: [SendWarning] = []
        var requests: [TerminalSendRequest] = []
        var choice = SendWarning.Choice.cancel
        controller.confirmRiskySend = { warnings.append($0); return choice }
        controller.onSendToTerminalRequested = { request, completion in
            requests.append(request)
            completion(.sent)
        }
        open("tab", "rm -rf \(Self.fakeSecret)", in: controller)

        controller.sendToTerminal(submit: true)
        expect(warnings.count == 1 && warnings.first?.secret == .github && requests.isEmpty, "a secret is confirmed before it is sent")
        let explanation = warnings.first?.explanation ?? ""
        expect(!explanation.isEmpty && !explanation.contains(Self.fakeSecret), "the question does not show the secret")

        choice = .submit
        controller.sendToTerminal(submit: true)
        expect(requests.last?.submit == true, "the user can send it anyway")

        controller.sendToTerminal(submit: false)
        expect(warnings.count == 2 && requests.last?.submit == false, "pasting does not ask")
        let notice = L10n.tr(ja: "秘密の情報を貼り付けました", en: "Pasted a secret")
        expect(statusText(of: controller).contains(notice), "but it says that a secret was pasted")

        open("tab", "普通の文章", in: controller)
        controller.sendToTerminal(submit: true)
        expect(warnings.count == 2 && !statusText(of: controller).contains(notice), "ordinary text is sent without either")
        close(controller)
    }

    /// 秘密の情報をコピーしたときだけ，履歴アプリに残さないように頼む．
    private func testCopyingSecrets() {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let controller = makeController()
        let preview = find(MarkdownPreviewTextView.self, in: controller)
        preview.pasteboard = controller.pasteboard
        let codeCopyTitle = L10n.tr(ja: "コードをコピー", en: "Copy Code")
        for (text, isSecret) in [("普通の文章", false), (Self.fakeSecret, true)] {
            open("tab", "```\n\(text)\n```", in: controller)
            controller.setViewMode(true)
            let copyButton = descendants(of: preview).compactMap { $0 as? NSButton }.first { $0.toolTip == codeCopyTitle }
            let copies: [(String, String, () -> Void)] = [
                ("the memo", "```\n\(text)\n```", { _ = controller.copySessionText() }),
                ("a code block", text, { copyButton?.performClick(nil) }),
            ]
            for (name, expected, copy) in copies {
                controller.pasteboard.clearContents()
                copy()
                expectEqual(controller.pasteboard.string(forType: .string), expected, "\(name) is copied")
                expectEqual(controller.pasteboard.types?.contains(concealed), isSecret, "\(name) is marked only for a secret")
            }
        }
        close(controller)
    }

    /// 日本語の表示でも，Esc で取り消せる．
    private func testTemplateDialogs() {
        let alert = TemplatesMenuController.makeAlert(message: "名前", actionTitle: "保存")
        expectEqual(alert.buttons.map(\.keyEquivalent), ["\r", "\u{1b}"], "Return confirms and Esc cancels")
    }

    // MARK: - コマンドの対象

    /// 別のタブへ移った後に届いたコマンドが，移った先のメモに作用しない．
    private func testCommandsForAnotherTab() {
        for isShown in [true, false] {
            for command in ["clear", "hide"] {
                let name = "\(command), the current memo is \(isShown ? "shown" : "closed")"
                let controller = makeController()
                open("current", "今のタブのメモ", in: controller)
                if !isShown { controller.closeCurrentSession() }
                open("other", "ほかのタブのメモ", in: controller)
                controller.switchToTerminalContext(contextID: "current", label: "current", terminalWindowFrame: nil)
                expectEqual(controller.activeContextID, "current", name)

                if command == "clear" {
                    clear("other", in: controller)
                } else {
                    controller.hideSession(contextID: "other")
                }
                expectEqual(texts("current", in: controller), ["今のタブのメモ"], "\(name): the current memo is kept")
                expectEqual(controller.sessionSnapshot(for: "current")?.isOpen, isShown, "\(name): and stays as it was")
                expectEqual(controller.isWindowVisible, isShown, "\(name): the window does not change")
                expectEqual(
                    texts("other", in: controller), [command == "clear" ? "" : "ほかのタブのメモ"], "\(name): the text of the target"
                )
                expectEqual(controller.sessionSnapshot(for: "other")?.isOpen, command == "clear", "\(name): the target")
                close(controller)
            }
        }

        let controller = makeController()
        open("shown", "表示中のメモ", in: controller)
        controller.hideSession(contextID: "shown")
        expect(!controller.isWindowVisible, "the shown memo can still be hidden")
        open("shown", "表示中のメモ", in: controller)
        clear("shown", in: controller)
        expectEqual(texts("shown", in: controller), [""], "and cleared")
        close(controller)
    }

    private func testPages() {
        let controller = makeController()
        open("tab", "1ページ目", in: controller)
        _ = send("2ページ目", to: "tab", in: controller, page: 2)
        expectEqual(texts("tab", in: controller), ["1ページ目", "2ページ目"], "a page is added")
        expectEqual(controller.missingPageMessage(nil, for: "tab"), nil, "no page is given")
        expectEqual(controller.missingPageMessage(2, for: "tab"), nil, "the last page")
        expect(controller.missingPageMessage(3, for: "tab")?.contains("3") == true, "a page that does not exist")
        expectEqual(controller.copySessionText(contextID: "tab", pageIndexOneBased: 3), "", "is not replaced with another")
        clear("tab", page: 3, in: controller)
        expectEqual(texts("tab", in: controller), ["1ページ目", "2ページ目"], "clearing it changes nothing")

        for (page, expected) in [(1, "1ページ目"), (nil, "## Page 1\n\n1ページ目\n\n## Page 2\n\n2ページ目")] as [(Int?, String)] {
            let url = directory.appendingPathComponent("export.md")
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let result = controller.exportSessionToPath(contextID: "tab", explicitPath: url.path, pageIndexOneBased: page)
            expect((try? result.get()) != nil, "exported")
            let exported = (try? String(contentsOf: url, encoding: .utf8))?.trimmingCharacters(in: .newlines)
            expectEqual(exported, expected, "exporting page \(page.map(String.init) ?? "all")")
        }
        close(controller)
    }

    // MARK: - 使用中に届いたコマンド

    private func testCommandsWhileNotInUse() {
        let controller = makeController()
        open("a", "Aのメモ", in: controller)
        expect(!send("追記", to: "b", in: controller), "shown as usual")
        expectEqual(controller.activeContextID, "b", "the memo of the command")
        let editor = find(MemoTextView.self, in: controller)
        expectEqual(editor.string, "追記", "is on the screen")
        expect(!send("続き", to: "b", in: controller), "shown again")
        expectEqual(editor.selectedRange(), NSRange(location: 5, length: 0), "the cursor is at the end")
        close(controller)
    }

    private func testCommandsForAnotherTabWhileInUse() {
        let controller = makeController(isInUse: true)
        open("other", "前の文", in: controller)
        open("shown", "書いている文", in: controller)
        let editor = find(MemoTextView.self, in: controller)
        editor.setSelectedRange(NSRange(location: 2, length: 0))

        expect(send("後ろのタブの追記", to: "other", in: controller), "kept in the background")
        expectEqual(controller.activeContextID, "shown", "the memo in use does not change")
        type("いま", in: editor)
        expectEqual(texts("shown", in: controller), ["書いいまている文"], "typing continues in the same place")
        expectEqual(texts("other", in: controller), ["前の文\n後ろのタブの追記"], "the text is added to its own tab")

        expect(send("置き換え", to: "other", in: controller, replace: true, color: .blue), "replacing")
        expectEqual(texts("other", in: controller), ["置き換え"], "works in the background")
        expectEqual(controller.sessionSnapshot(for: "other")?.colorTag, .blue, "with the color")
        expect(send("はじめての文", to: "new", in: controller), "a tab without a memo")
        expectEqual(controller.sessionSnapshot(for: "new")?.isOpen, true, "will be shown when the user goes there")

        controller.switchToTerminalContext(contextID: "other", label: "other", terminalWindowFrame: nil)
        expectEqual(editor.string, "置き換え", "the change is shown there")
        close(controller)
    }

    private func testAppendingWhileInUse() {
        let controller = makeController(isInUse: true)
        let lines = (1...80).map { "\($0)行目" }.joined(separator: "\n")
        open("tab", lines, in: controller)
        let editor = find(MemoTextView.self, in: controller)
        editor.setSelectedRange(NSRange(location: 1, length: 3))
        editor.scrollRangeToVisible(editor.selectedRange())
        let origin = editor.visibleRect.origin
        // 取り消しは，1 回のイベントごとにまとまる．
        runLoop()

        expect(send("追記", to: "tab", in: controller), "kept as it is")
        expectEqual(texts("tab", in: controller), [lines + "\n追記"], "the text is added at the end")
        expectEqual(editor.string, lines + "\n追記", "and is on the screen")
        expectEqual(editor.selectedRange(), NSRange(location: 1, length: 3), "the selection does not move")
        expectEqual(editor.visibleRect.origin, origin, "nor does the scroll position")
        editor.undoManager?.undo()
        expectEqual(texts("tab", in: controller), [lines], "it can be undone")

        expect(send("2ページ目の文", to: "tab", in: controller, page: 2), "another page")
        expectEqual(texts("tab", in: controller), [lines, "2ページ目の文"], "is created")
        expectEqual(editor.string, lines, "without leaving the page in use")
        expect(send("置き換え", to: "tab", in: controller, replace: true), "replacing the page in use")
        expectEqual(texts("tab", in: controller), ["置き換え", "2ページ目の文"], "is still possible")
        close(controller)
    }

    private func testAppendingInViewMode() {
        let controller = makeController(isInUse: true)
        open("tab", "# 見出し", in: controller)
        controller.setViewMode(true)
        let preview = find(MarkdownPreviewTextView.self, in: controller)
        expect(send("**追記**した文", to: "tab", in: controller), "kept as it is")
        expect(preview.string.contains("追記した文"), "the view mode shows the added text: \(preview.string)")
        expectEqual(controller.sessionSnapshot(for: "tab")?.isViewMode, true, "and stays on")
        close(controller)
    }

    /// 変換中の文字を確定させず，確定した後に 1 回だけ加える．
    private func testAppendingWhileComposing() {
        for leavesTab in [false, true] {
            let controller = makeController(isInUse: true)
            open("other", "ほか", in: controller)
            open("tab", "本文", in: controller)
            let editor = find(MemoTextView.self, in: controller)
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            let unspecified = NSRange(location: NSNotFound, length: 0)
            editor.setMarkedText("へんかん", selectedRange: NSRange(location: 4, length: 0), replacementRange: unspecified)

            for text in ["追記1", "追記2"] { _ = send(text, to: "tab", in: controller) }
            runLoop()
            expectEqual(editor.markedRange(), NSRange(location: 0, length: 4), "the composition continues")
            expectEqual(editor.string, "へんかん本文", "the screen does not change yet")
            expectEqual(texts("tab", in: controller), ["へんかん本文\n追記1\n追記2"], "but nothing is lost if it is saved now")

            if leavesTab {
                controller.switchToTerminalContext(contextID: "other", label: "other", terminalWindowFrame: nil)
                runLoop()
                expectEqual(texts("other", in: controller), ["ほか"], "the other memo does not receive it")
                expectEqual(texts("tab", in: controller), ["へんかん本文\n追記1\n追記2"], "it stays in its own memo")
            } else {
                type("変換", in: editor)
                runLoop()
                expectEqual(editor.string, "変換本文\n追記1\n追記2", "added once after the composition")
                expectEqual(texts("tab", in: controller), [editor.string], "and saved")
                expectEqual(editor.selectedRange(), NSRange(location: 2, length: 0), "the cursor stays")
            }
            close(controller)
        }

        let controller = makeController(isInUse: true)
        open("other", "ほか", in: controller)
        open("tab", "本文", in: controller)
        let editor = find(MemoTextView.self, in: controller)
        editor.setMarkedText("へんかん", selectedRange: NSRange(location: 4, length: 0), replacementRange: editor.selectedRange())
        _ = send("追記", to: "tab", in: controller)
        controller.discardFinishedMemo("tab", isTabClosed: true, isRecoverable: false)
        controller.switchToTerminalContext(contextID: "other", label: "other", terminalWindowFrame: nil)
        editor.unmarkText()
        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        runLoop()
        expectEqual(texts("other", in: controller), ["ほか"], "waiting text goes away with its memo")
        close(controller)
    }

    // MARK: - 文字とウインドウの大きさ

    private func testRememberedSizes() {
        let first = makeController()
        open("a", "メモ", in: first)
        first.increaseFontSize()
        let size = NSSize(width: 500, height: 400)
        first.window?.setFrame(NSRect(origin: first.window?.frame.origin ?? .zero, size: size), display: false)
        first.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification))
        open("b", "新しいタブ", in: first)
        expectEqual(first.window?.frame.size, size, "a new memo uses the last size")
        close(first)

        let second = makeController()
        open("a", "メモ", in: second)
        expectEqual(second.window?.frame.size, size, "also after a restart")
        expectEqual(find(MemoTextView.self, in: second).font?.pointSize, 15.5, "the font size is kept too")
        close(second)

        for (stored, name) in [([100.0, 100.0], "too small"), ([10_000.0, 10_000.0], "too large"), ([Double.nan, 1], "broken")] {
            UserDefaults.standard.set(stored, forKey: SettingKeys.memoSize)
            let controller = makeController()
            open("c", "メモ", in: controller)
            let frame = controller.window?.frame ?? .zero
            let screen = (controller.window?.screen ?? NSScreen.main)?.visibleFrame.size ?? size
            expect(frame.width >= 320 && frame.height >= 180, "a stored size that is \(name) can be used: \(frame)")
            expect(frame.width <= screen.width && frame.height <= screen.height, "and fits the screen: \(frame)")
            close(controller)
        }
        for (stored, expected) in [(1_000.0, 28.0), (-1.0, 10.0), (Double.nan, 14.0)] {
            UserDefaults.standard.set(stored, forKey: SettingKeys.fontSize)
            expectEqual(AppPreferences.shared.fontSize, expected, "a stored font size of \(stored)")
        }
        UserDefaults.standard.removeObject(forKey: SettingKeys.memoSize)
        UserDefaults.standard.removeObject(forKey: SettingKeys.fontSize)
    }

    // MARK: - 開けないファイル

    private var memoURL: URL { directory.appendingPathComponent("memos.json") }
    private var historyURL: URL { directory.appendingPathComponent("history.jsonl") }

    private func makeSaver(_ controller: MemoWindowController) -> MemoSaver {
        MemoSaver(
            controller: controller,
            watcher: TerminalContextWatcher(),
            file: MemoArchiveFile(url: memoURL),
            historyFile: SendHistoryFile(url: historyURL),
            keyStore: MemoryKeyStore()
        )
    }

    private func sent(_ text: String) -> SentText {
        SentText(sentAt: Date(), contextID: "global", tabName: "tab", text: text)
    }

    private func setReadable(_ isReadable: Bool, _ url: URL) {
        chmod(url.path, isReadable ? 0o600 : 0)
    }

    /// メモと履歴を 1 件ずつ保存する．
    private func seedFiles() throws {
        try? FileManager.default.removeItem(at: directory)
        AppPreferences.shared.memoRetention = .forever
        AppPreferences.shared.encryptsMemos = false
        let controller = makeController()
        let saver = makeSaver(controller)
        open("global", "保存したメモ", in: controller)
        saver.recordSent(sent("送った文"))
        saver.saveNow()
        close(controller)
    }

    /// 履歴だけを開けないときは，メモを使えるようにし，履歴のファイルは書き換えない．
    private func testUnreadableHistory() throws {
        try seedFiles()
        let before = try Data(contentsOf: historyURL)
        setReadable(false, historyURL)
        let controller = makeController()
        let saver = makeSaver(controller)
        saver.restore()
        expectEqual(controller.allSessions().flatMap(\.pages).map(\.text), ["保存したメモ"], "memos are restored")
        expect(saver.isHistoryLocked && !saver.isLocked && saver.lastErrorMessage != nil, "the problem is reported")

        saver.recordSent(sent("後で送った文"))
        saver.setRetention(.sevenDays)
        saver.setEncryption(true)
        expect(!AppPreferences.shared.encryptsMemos && saver.encryptionErrorMessage != nil, "encryption is refused")
        saver.retryUnlocking()
        expect(saver.isHistoryLocked, "trying again too early changes nothing")
        setReadable(true, historyURL)
        expectEqual(try Data(contentsOf: historyURL), before, "the history on disk is not touched")

        saver.retryUnlocking()
        expect(!saver.isHistoryLocked && saver.lastErrorMessage == nil, "trying again succeeds")
        expectEqual(saver.history.items.map(\.text), ["後で送った文", "送った文"], "nothing sent in between is lost")
        expectEqual(try SendHistoryFile(url: historyURL).load().items.count, 2, "and all of it is saved")
        close(controller)
    }

    private func testUnreadableMemos() throws {
        let newer = Data("{\"version\":2,\"memos\":[]}".utf8)
        for isNewer in [false, true] {
            try seedFiles()
            if isNewer { try newer.write(to: memoURL) }
            let before = try Data(contentsOf: memoURL)
            if !isNewer { setReadable(false, memoURL) }
            let controller = makeController()
            let saver = makeSaver(controller)
            saver.restore()
            expect(saver.isLocked && !saver.isSaving && saver.lastErrorMessage != nil, "saving stops")
            open("global", "新しい一言", in: controller)
            saver.saveNow()
            saver.saveBeforeQuit()
            setReadable(true, memoURL)
            expectEqual(try Data(contentsOf: memoURL), before, "the saved memos are not overwritten")
            if !isNewer {
                saver.retryUnlocking()
                let texts = Set(controller.allSessions().flatMap(\.pages).map(\.text))
                expectEqual(texts, ["保存したメモ", "新しい一言"], "both memos are there after trying again")
            }
            close(controller)
        }

        try seedFiles()
        let damaged = Data("{\"version\":1,\"mem".utf8)
        try damaged.write(to: memoURL)
        let controller = makeController()
        let saver = makeSaver(controller)
        saver.restore()
        expect(saver.isSaving && saver.lastErrorMessage == nil, "a damaged file does not stop saving")
        open("global", "新しい一言", in: controller)
        saver.saveNow()
        expect(saver.hasFoundDamagedFile, "the user is warned")
        expectEqual(try saver.damagedFileURLs.map { try Data(contentsOf: $0) }, [damaged], "the damaged file is kept and shown")
        expectEqual(try MemoArchiveFile(url: memoURL).load().count, 1, "new memos are saved")
        close(controller)

        let nextController = makeController()
        let nextSaver = makeSaver(nextController)
        nextSaver.restore()
        expect(!nextSaver.hasFoundDamagedFile, "the warning does not repeat after a restart")
        expectEqual(nextSaver.damagedFileURLs.count, 1, "but the settings still show the file")
        nextSaver.setRetention(.off)
        expectEqual(nextSaver.damagedFileURLs, [], "turning saving off removes it too")
        close(nextController)
    }
}
