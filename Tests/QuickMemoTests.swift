import Darwin
import Foundation

/// 失敗したときに同じ入力で調べ直せるよう，毎回同じ順に値を返す乱数（SplitMix64）．
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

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
            testGlobalHotkey()
            testMarkdownBlocks()
            testMovingCompletedItems()
            testRemovingCompletedItems()
            testMarkdownMarks()
            testMovingLines()
            testPastingURL()
            testMarkdownInline()
            testMarkdownKeepsText()
            testChecklistOutline()
            try testViewMode()
            testOrcaLayoutParser()
            testOrcaActiveWorkspace()
            testTerminalDetection()
            testControllingTTY()
            testSendQueue()
            testTerminalSendRouter()
            testDecisionParser()
            testDecisionSummary()
            try testDecisionVault()
            try testDecisionNotes()
            testPromptProgress()
            try testAgentCommand()
            testTmuxPane()
            testTmuxParsing()
            try testTmuxServer()
            testTerminalScripts()
            try testSubmitKeys()
            testWezTermCLI()
            testOrcaSendArguments()
            testProcessRunner()
            testProcessRunnerKillsStubbornCommand()
            try testMemoArchive()
            try testMemoArchiveFile()
            try testCloudMemos()
            try testInterruptedSave()
            try testMemoCipher()
            try testEncryptedFiles()
            testRestoringIntoUsedTabs()
            try testUnreadableFiles()
            testPipedText()
            try testKeychain()
            try testExport()
            try testMomentDateFormat()
            try testNoteArchive()
            try testNoteArchiveFailures()
            try testGitLocation()
            try testProjectNotes()
            try testNoteLink()
            testGitStateChanges()
            testProtectedFolders()
            try testGitStateReading()
            testSentStateInMemo()
            try testQueryOptions()
            try testMemoReport()
            try testReadForAI()
            try testHiddenFromAIIsKept()
            try testDoctorOptions()
            try testConfigOptions()
            try testSettingsReport()
            testDiagnosticReport()
            try testCompletions()
            try testExportOptions()
            testClosedTabDetector()
            testResetSession()
            testContextFallback()
            try testTTYUsage()
            try testForegroundFolder()
            testWorkingFolders()
            try testFileReference()
            try testPastedImages()
            testAttachDetachedSession()
            testRestoreOverflow()
            testMovingPages()
            testMovedPageSavingRules()
            testPageTitle()
            try testTabNames()
            testDetachSession()
            testHasTabMemo()
            testViewedTabCheck()
            testListOrder()
            testMarkdownSpans()
            testLineMarkup()
            testChangedPart()
            testOutgoingText()
            testRiskyCommands()
            testDeletedMemoHistory()
            testRestoreDeletedMemo()
            testMemoSearch()
            testPageSearch()
            testSendHistory()
            try testSendHistoryFile()
            testTerminalReadRoute()
            testTerminalOutput()
            try testGhosttyExport()
            testSecretDetector()
            testSecretBlocksSaving()
            testSecretPermission()
            try testPromptTemplates()
            testTemplateVariables()
            try testGitReader()
            try testPersistenceCLIOptions()
            try testCLIParser()
            try testIPCRoundTrip()
            try testIPCDeliversOnce()
            try testIPCSizeLimit()
            try testIPCMalformedRequests()
            try testIPCSocketSafety()
            try testIPCPeerCheck()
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
        for (text, name) in [
            ("```\n- [ ] a\n```", "a code block"), ("~~~\n- [ ] a\n~~~", "a tilde code block"), ("```\n- [ ] a", "an unclosed code block"),
        ] {
            let offset = (text as NSString).range(of: "[ ]").location
            expect(EditorTextHelpers.toggleCheckboxIfHit(at: offset, in: text) == nil, "a box in \(name) is not rewritten")
        }
        let afterCode = "```\n- [ ] a\n```\n  - [x] b"
        let afterOffset = (afterCode as NSString).range(of: "[x]").location
        for position in 0..<3 {
            let hit = EditorTextHelpers.toggleCheckboxIfHit(at: afterOffset + position, in: afterCode)
            expect(hit?.replaceRange == NSRange(location: afterOffset, length: 3) && hit?.replacement == "[ ]", "a box after a code block works")
        }
        expect(EditorTextHelpers.toggleCheckboxIfHit(at: 2, in: "- [x](https://example.com)") == nil, "a link is not a checkbox")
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

    /// 選択範囲を `‹` と `›` で，カーソルを `|` で表した文章．
    private func parseSelection(_ marked: String) -> (text: String, selection: NSRange) {
        let start = (marked as NSString).range(of: marked.contains("‹") ? "‹" : "|").location
        let end = marked.contains("›") ? (marked as NSString).range(of: "›").location - 1 : start
        let text = marked.filter { !"‹›|".contains($0) }
        return (text, NSRange(location: start, length: end - start))
    }

    private func describe(_ edit: TextEdit, in text: String) -> String {
        let result = NSMutableString(string: edit.applied(to: text))
        if edit.selection.length > 0 {
            result.insert("›", at: NSMaxRange(edit.selection))
            result.insert("‹", at: edit.selection.location)
        } else {
            result.insert("|", at: edit.selection.location)
        }
        return result as String
    }

    private mutating func testMarkdownMarks() {
        /// もう一度押すと，元に戻ることも調べる．
        func check(_ mark: MarkdownMark, _ before: String, _ after: String?, _ message: String, isReversible: Bool = true) {
            let (text, selection) = parseSelection(before)
            let edit = MarkdownEditing.toggle(mark, in: text, selection: selection)
            expectEqual(edit.map { describe($0, in: text) }, after, message)
            guard isReversible, let edit else { return }
            let changed = edit.applied(to: text)
            let undone = MarkdownEditing.toggle(mark, in: changed, selection: edit.selection)
            expectEqual(undone?.applied(to: changed), text, "\(message) (again)")
        }
        check(.bold, "確認‹テスト›です", "確認**‹テスト›**です", "bold")
        check(.italic, "‹a›", "*‹a›*", "italic")
        check(.strikethrough, "‹a b›", "~~‹a b›~~", "strikethrough")
        check(.code, "‹ls -l›", "`‹ls -l›`", "code")
        check(.bold, "‹**a**›", "‹a›", "bold selected with its marks is removed", isReversible: false)
        check(.italic, "**‹a›**", "***‹a›***", "italic is added to bold")
        check(.italic, "***‹a›***", "**‹a›**", "italic is removed from bold italic")
        check(.bold, "‹***a***›", "‹*a*›", "bold is removed from bold italic", isReversible: false)
        check(.bold, "x‹ a ›y", "x **‹a›** y", "spaces stay outside")
        check(.bold, "‹  ›", nil, "spaces alone are left alone")
        check(
            .bold, "‹- [ ] a\n\n  2. b\n# c\n> - d›", "- [ ] ‹**a**\n\n  2. **b**\n# **c**\n> - **d**›",
            "every line is marked after its list, heading and quote marks"
        )
        check(.bold, "‹**a**\nb›", "‹**a**\n**b**›", "a partly bold selection becomes bold", isReversible: false)
        check(.code, "‹a`b›", "`` ‹a`b› ``", "code with a backquote uses longer marks", isReversible: false)
        check(.code, "‹`` a`b ``›", "‹a`b›", "and they are removed together", isReversible: false)
        // 前後に記号があっても，1 つの組とは限らない．
        check(.bold, "‹**a** と **b**›", "**‹a と b›**", "separate bold words become one", isReversible: false)
        check(.bold, "**‹a** と **b›**", "**‹a と b›**", "selected from inside one word to inside another", isReversible: false)
        check(.bold, "‹x **a** y›", "**‹x a y›**", "a bold word in the middle", isReversible: false)
        check(.bold, "‹x ***a*** y›", "**‹x *a* y›**", "italic is kept", isReversible: false)
        check(.italic, "‹*a* **b** *c*›", "*‹a **b** c›*", "bold is kept", isReversible: false)
        check(.strikethrough, "‹~~a~~ b ~~c~~›", "~~‹a b c›~~", "separate strikethrough", isReversible: false)
        check(.code, "‹`npm test` と `npm run build`›", "`‹npm test と npm run build›`", "separate code", isReversible: false)
        // 装飾の一部だけを選んでいれば，そこだけ外す．
        check(.bold, "**とても‹重要›な点**", "**とても**‹重要›**な点**", "a part in the middle", isReversible: false)
        check(.bold, "x **‹重要›な点**", "x ‹重要›**な点**", "a part at the start", isReversible: false)
        check(.bold, "**重要な‹点›** x", "**重要な**‹点› x", "a part at the end", isReversible: false)
        check(.bold, "- **very ‹important› thing**", "- **very** ‹important› **thing**", "spaces move out of the marks", isReversible: false)
        check(.italic, "***‹a›b***", nil, "nothing changes when the marks would no longer match")
        check(.code, "`npm ‹test›`", "`npm` ‹test›", "a part of code", isReversible: false)
        check(.bold, "**a**‹b›", "**a****‹b›**", "next to a bold word", isReversible: false)
        check(.bold, "‹a `**b**` c›", "**‹a `**b**` c›**", "marks in code are text")
        check(.bold, "a|b", "a**|**b", "an empty pair")
        check(.italic, "**|**", "***|***", "an empty pair inside another")
        check(.code, "``|``", "```|```", "a fence is not an empty pair", isReversible: false)
        check(.bold, "|", "**|**", "an empty memo")
        for mark in MarkdownMark.allCases {
            let edit = MarkdownEditing.toggle(mark, in: "日本語", selection: NSRange(location: 1, length: 1))
            let runs = MarkdownParser.runs(in: edit?.applied(to: "日本語") ?? "")
            expect(runs.count == 3 && runs[1].text == "本" && !runs[1].style.isEmpty, "view mode shows it: \(mark)")
        }
    }

    private mutating func testMovingLines() {
        func check(_ before: String, up: String?, down: String?, _ message: String) {
            let (text, selection) = parseSelection(before)
            let moved = [true, false].map { MarkdownEditing.moveLines(in: text, selection: selection, up: $0) }
            expectEqual(moved[0].map { describe($0, in: text) }, up, "\(message) (up)")
            expectEqual(moved[1].map { describe($0, in: text) }, down, "\(message) (down)")
        }
        check("a\nb|b\nc", up: "b|b\na\nc", down: "a\nc\nb|b", "one line")
        check("a|", up: nil, down: nil, "a single line")
        check("|", up: nil, down: nil, "an empty memo")
        check("a\nb\n|", up: "a\n|\nb", down: nil, "the empty last line")
        check("a\nb|\n", up: "b|\na\n", down: "a\n\nb|", "above the empty last line")
        check("a\r\nb|", up: "b|\r\na", down: nil, "line breaks stay where they are")
        check("a\n‹b\nc›c\nd", up: "‹b\nc›c\na\nd", down: "a\nd\n‹b\nc›c", "several lines")
        check("a\n‹b\n›c\nd", up: "‹b\n›a\nc\nd", down: "a\nc\n‹b\n›d", "a whole line selected with its line break")
        check("a\n‹b\n›c", up: "‹b\n›a\nc", down: "a\nc\n‹b›", "to the end without a line break")

        func copied(_ before: String, up: Bool) -> String {
            let (text, selection) = parseSelection(before)
            return describe(MarkdownEditing.duplicateLines(in: text, selection: selection, up: up), in: text)
        }
        expectEqual(copied("a\nb|c\nd", up: false), "a\nbc\nb|c\nd", "duplicate below")
        expectEqual(copied("a\nb|c\nd", up: true), "a\nb|c\nbc\nd", "duplicate above")
        expectEqual(copied("a|", up: false), "a\na|", "duplicate the last line")
        expectEqual(copied("‹a\nb›\r\n", up: false), "a\nb\r\n‹a\nb›\r\n", "duplicate several lines")
    }

    private mutating func testPastingURL() {
        let url = "https://example.com/a?b=1#c"
        func check(_ before: String, _ after: String?, _ message: String, url pasted: String = "https://example.com/a?b=1#c") {
            let (text, selection) = parseSelection(before)
            let edit = MarkdownEditing.link(pasting: pasted, in: text, selection: selection)
            expectEqual(edit.map { describe($0, in: text) }, after, message)
        }
        check("見て‹資料›ください", "見て[資料](\(url))|ください", "selected text becomes a link")
        check("- [ ] ‹a b ›c", "- [ ] [a b](\(url))| c", "spaces stay outside", url: " \(url)\n")
        check("‹a›", nil, "other text is pasted as it is", url: "text")
        check("‹a›", nil, "several words are pasted as they are", url: "\(url) more")
        for unsafe in ["file:///etc/hosts", "javascript:alert(1)", "example.com", "https://", ""] {
            check("‹a›", nil, "not a web address: \(unsafe)", url: unsafe)
        }
        check("‹https://old.example.com›", nil, "a URL is replaced")
        check("‹a\nb›", nil, "several lines are replaced")
        check("‹  ›", nil, "spaces are replaced")
        check("```\n‹a›\n```", nil, "not in a code block")
        check("> ```\n> ‹a›", nil, "not in a quoted code block")
        check("run `x ‹a› y`", nil, "not in code")
        check("[‹a›](https://old.example.com)", nil, "not in another link")
        check("‹[a](https://old.example.com)›", nil, "not around another link")
        check("‹a]›", "[a\\]](\(url))|", "an unpaired bracket is escaped")
        check("‹a[0]›", "[a[0]](\(url))|", "paired brackets are kept")
        check("‹a›", "[a](https://ja.wikipedia.org/wiki/A_(B))|", "paired parentheses are kept", url: "https://ja.wikipedia.org/wiki/A_(B)")
        check("‹a›", "[a](https://example.com/%29x)|", "an unpaired parenthesis is encoded", url: "https://example.com/)x")
        check("‹a›", nil, "a URL too long to show as a link", url: "https://example.com/" + String(repeating: "x", count: 3_000))
    }

    private mutating func testGlobalHotkey() {
        let letter: UInt16 = 40, space: UInt16 = 49, function5: UInt16 = 96, leftArrow: UInt16 = 123, returnKey: UInt16 = 36

        // 保存と読み込み．
        for hotkey in [
            GlobalHotkey(keyCode: letter, modifiers: [.control, .option, .shift, .command]),
            GlobalHotkey(keyCode: 0, modifiers: .option), GlobalHotkey(keyCode: function5, modifiers: []), nil,
        ] {
            let stored = GlobalHotkey.storedValue(for: hotkey)
            expectEqual(GlobalHotkey.load(stored: stored, legacyPreset: "opt_space"), hotkey, "the saved shortcut is read back: \(stored)")
        }
        for broken in ["", "46", "a:3", "46:", "-1:3", "99999:3", "46:0", "46:8", "46:3:1"] {
            expectEqual(GlobalHotkey.load(stored: broken, legacyPreset: nil), .standard, "a broken value uses the default: \(broken)")
        }

        // 以前の選択肢からの引き継ぎ．
        let presets: [(String?, GlobalHotkey?)] = [
            (nil, .standard), ("ctrl_opt_m", .standard), ("unknown", .standard), ("disabled", nil),
            ("opt_space", GlobalHotkey(keyCode: space, modifiers: .option)),
            ("ctrl_space", GlobalHotkey(keyCode: space, modifiers: .control)),
            ("cmd_shift_m", GlobalHotkey(keyCode: 46, modifiers: [.command, .shift])),
        ]
        for (preset, expected) in presets {
            expectEqual(GlobalHotkey.load(stored: nil, legacyPreset: preset), expected, "the old choice is kept: \(preset ?? "none")")
            expect(expected?.problem == nil, "the old choice can still be used: \(preset ?? "none")")
        }

        // 使えない組み合わせ．
        let problems: [(UInt16, GlobalHotkey.Modifiers, GlobalHotkey.Problem?)] = [
            (letter, [], .needsModifier), (letter, .shift, .needsModifier), (space, .shift, .needsModifier),
            (letter, .command, .commandOnly), (letter, [.command, .shift], nil), (letter, .control, nil), (letter, .option, nil),
            (function5, [], nil), (function5, .shift, nil), (function5, .command, nil),
            (leftArrow, .option, .textEditing), (leftArrow, [.option, .shift], .textEditing), (leftArrow, [.control, .option], nil),
            (leftArrow, [.command, .shift], .textEditing), (leftArrow, [.command, .option], nil),
            (returnKey, [.command, .shift], .sending), (returnKey, [.command, .option], .sending), (returnKey, .control, nil),
        ]
        for (keyCode, modifiers, expected) in problems {
            let hotkey = GlobalHotkey(keyCode: keyCode, modifiers: modifiers)
            expectEqual(hotkey.problem, expected, "key \(keyCode) with modifiers \(modifiers.rawValue)")
        }
        expectEqual(GlobalHotkey(keyCode: function5, modifiers: []).functionKeyNumber, 5, "F5")
        expectEqual(GlobalHotkey(keyCode: letter, modifiers: []).functionKeyNumber, nil, "a letter is not a function key")
    }

    private mutating func testMarkdownBlocks() {
        let text = "# 見出し\n本文1\n本文2\n\n- 項目\n  続き\n  - [ ] 子\n    - 孫\n- [x] 済\n1. 番号\n\n> 引用\n> - [X] 引用内\n---\n最後"
        let source = text as NSString
        expectEqual(MarkdownParser.blocks(in: text), [
            .heading(level: 1, text: "見出し"),
            .paragraph(lines: ["本文1", "本文2"]),
            .listItem(depth: 0, marker: .bullet, lines: ["項目", "続き"]),
            .listItem(depth: 1, marker: .checkbox(isChecked: false, offset: source.range(of: "[ ]").location), lines: ["子"]),
            .listItem(depth: 2, marker: .bullet, lines: ["孫"]),
            .listItem(depth: 0, marker: .checkbox(isChecked: true, offset: source.range(of: "[x]").location), lines: ["済"]),
            .listItem(depth: 0, marker: .number("1."), lines: ["番号"]),
            .quote([
                .paragraph(lines: ["引用"]),
                .listItem(depth: 0, marker: .checkbox(isChecked: true, offset: source.range(of: "[X]").location), lines: ["引用内"]),
            ]),
            .rule,
            .paragraph(lines: ["最後"]),
        ], "blocks are parsed and checkboxes keep their source offset")

        expectEqual(MarkdownParser.blocks(in: "```swift\n# a\n- [ ] b\n\n```\n~~~\n```"), [
            .code(language: "swift", lines: ["# a", "- [ ] b", ""]), .code(language: nil, lines: ["```"]),
        ], "nothing inside a fence is interpreted, and an unclosed fence runs to the end")
        expectEqual(MarkdownParser.blocks(in: "  ```\n  a\n    b\nc\n  ```"), [.code(language: nil, lines: ["a", "  b", "c"])], "the fence indent is removed")
        for (fence, language) in [
            ("```", nil), ("```  ", nil), ("``` bash", "bash"), ("~~~json title=\"a.json\"", "json"),
            ("````c++", "c++"), ("  ```日本語", "日本語"),
        ] as [(String, String?)] {
            expectEqual(MarkdownParser.blocks(in: "\(fence)\na"), [.code(language: language, lines: ["a"])], "language of \(fence.debugDescription)")
        }

        expectEqual(MarkdownParser.blocks(in: "表\n| a | b |\n|:-:|--:|\n| 1 \\| 2 | |\n| x | y | z |\n次"), [
            .paragraph(lines: ["表"]),
            .table(MarkdownTable(
                alignments: [.center, .right, .left],
                rows: [["a", "b", ""], ["1 | 2", "", ""], ["x", "y", "z"]]
            )),
            .paragraph(lines: ["次"]),
        ], "tables keep escaped pipes and extra cells")
        expectEqual(MarkdownParser.blocks(in: "a | b\n---"), [.paragraph(lines: ["a | b"]), .rule], "a rule is not a table divider")

        // 改行が CRLF や絵文字の後ろでも，チェックボックスの位置がずれない．
        let crlf = "👩‍💻 メモ\r\n- [ ] a\r\n\t* [x] b\r\n"
        for block in MarkdownParser.blocks(in: crlf) {
            guard case .listItem(_, .checkbox(let isChecked, let offset), _) = block else { continue }
            let toggle = MarkdownParser.checkboxToggle(at: offset, in: crlf)
            expectEqual(toggle?.replacement, isChecked ? "[ ]" : "[x]", "a checkbox is found at its offset")
            expectEqual(toggle?.range, NSRange(location: offset, length: 3), "only the box is replaced")
        }
        expect(MarkdownParser.checkboxToggle(at: 0, in: crlf) == nil, "other text is not toggled")
        expect(MarkdownParser.checkboxToggle(at: 999, in: crlf) == nil, "an outdated offset is ignored")
        expect(MarkdownParser.checkboxToggle(at: -1, in: crlf) == nil, "a negative offset is ignored")

        expectEqual(MarkdownParser.blocks(in: "#タグ\n-x\n**a**\n- [x](https://a.jp)"), [
            .paragraph(lines: ["#タグ", "-x", "**a**"]),
            .listItem(depth: 0, marker: .bullet, lines: ["[x](https://a.jp)"]),
        ], "similar-looking text is left alone")
        expectEqual(MarkdownParser.blocks(in: " \n\n"), [], "a blank memo has no blocks")
    }

    private mutating func testMovingCompletedItems() {
        func check(_ text: String, _ expected: String?, _ message: String, count: Int? = nil) {
            let result = ChecklistTidy.movingCompletedToEnd(in: text, selection: NSRange(location: 0, length: 0))
            expectEqual(result?.text, expected, message)
            if let count { expectEqual(result?.count, count, "\(message) (count)") }
        }
        check("", nil, "an empty memo has nothing to move")
        check("- [ ] a\n- [x] b", nil, "a tidy list is left alone")
        check("- [x] a\n- [x] b\n", nil, "a finished list is left alone")
        check("- [x] a\n- [ ] b\n- [X] c\n- d\n- [ ] e", "- [ ] b\n- d\n- [ ] e\n- [x] a\n- [X] c", "the order is kept on both sides", count: 2)
        check("- [x] a\r\n- [ ] b", "- [ ] b\r\n- [x] a", "line breaks stay where they are")
        check(
            "- [x] a\n  - 補足\n\n    続き\n- [ ] b\n  - [x] b1\n  - [ ] b2",
            "- [ ] b\n  - [ ] b2\n  - [x] b1\n- [x] a\n  - 補足\n\n    続き",
            "an item moves with its details, and children are sorted too", count: 2
        )
        check("- [x] a\n  - [ ] a1\n- [ ] b", nil, "an item with unfinished children is not finished")
        check(
            "- [x] a\n- [ ] b\n\n- [x] c\n- [ ] d", "- [ ] b\n- [x] a\n\n- [ ] d\n- [x] c",
            "groups separated by a blank line are sorted separately"
        )
        check("- [x] a\n\n- [ ] b\n\n- [ ] c\n", "- [ ] b\n\n- [ ] c\n\n- [x] a\n", "a list with a blank line after every item is one group")
        check("- [x] a\ntext\n- [ ] b", nil, "items do not cross other lines")
        check("# A\n- [x] a\n- [ ] b\n# B\n- [ ] c", "# A\n- [ ] b\n- [x] a\n# B\n- [ ] c", "items stay under their heading")
        check("```\n- [x] a\n- [ ] b\n```", nil, "code is left alone")
        check(
            "- [x] a\n  ```\n- [ ] no\n  ```\n- [ ] b", "- [ ] b\n- [x] a\n  ```\n- [ ] no\n  ```",
            "code in an item moves with it"
        )
        check("- p\n  - [x] a\n text\n  - [ ] b", nil, "children do not cross their parent's lines")
        check("  - [x] a\n- [ ] b", nil, "items with different indents do not become children")
        check(
            "- [x] a\n- [ ] b\n- [ ] c\n  ```\n  code", "- [ ] b\n- [x] a\n- [ ] c\n  ```\n  code",
            "code that is not closed stays at the end"
        )

        func cursor(_ text: String, at location: Int) -> Int? {
            ChecklistTidy.movingCompletedToEnd(in: text, selection: NSRange(location: location, length: 0))?.selection.location
        }
        expectEqual(cursor("- [x] ab\n- [ ] c\n", at: 7), 15, "the cursor follows its line")
        expectEqual(cursor("- [x] ab\n- [ ] c\n", at: 10), 1, "the cursor follows a line that moves up")
        expectEqual(cursor("- [x] ab\n- [ ] c\n", at: 17), 17, "the cursor stays at the end")
    }

    private mutating func testRemovingCompletedItems() {
        func check(_ text: String, _ expected: String?, _ message: String, count: Int? = nil) {
            let result = ChecklistTidy.removingCompleted(in: text, selection: NSRange(location: 0, length: 0))
            expectEqual(result?.text, expected, message)
            if let count { expectEqual(result?.count, count, "\(message) (count)") }
            expectEqual(ChecklistTidy.hasCompleted(in: text), expected != nil, "\(message) (menu)")
        }
        check("- [ ] a\n- b\n[x] c", nil, "nothing is finished")
        check("- [x] a", "", "the only item")
        check("- [x] a\n- [ ] b\n- [x] c\n", "- [ ] b\n", "the last line break is kept", count: 2)
        check("- [ ] a\n- [x] b", "- [ ] a", "no line break is added")
        check("- [x] a\n  補足\n  - [x] a1\n- [ ] b", "- [ ] b", "details and finished children go together", count: 1)
        check("- [x] a\n  - [x] a1\n  - [ ] a2\n  - note", "- [x] a\n  - [ ] a2\n  - note", "unfinished children are never deleted", count: 1)
        check("- [ ] a\n\n- [x] b\n\n- [ ] c", "- [ ] a\n\n- [ ] c", "blank lines do not pile up")
        check("text\n\n- [x] a\n\ntext", "text\n\ntext", "a finished list leaves one blank line")
        check("# A\n- [x] a\n\ntext", "# A\n\ntext", "the blank line below is kept")
        check("```\n- [x] a\n```\n> - [x] b", nil, "code and quotes are left alone")
        check("- [x] a\n  ```\n  code\n- [ ] b", nil, "items after code that is not closed are never deleted")

        func cursor(_ location: Int) -> Int? {
            let selection = NSRange(location: location, length: 3)
            return ChecklistTidy.removingCompleted(in: "- [x] a\n- [ ] b\n- [x] c", selection: selection)?.selection.location
        }
        expectEqual(cursor(3), 0, "the cursor moves to the next line that is left")
        expectEqual(cursor(10), 2, "the cursor stays on its line")
        expectEqual(cursor(18), 0, "the cursor moves to the last line")

        // 並べ替えと削除を繰り返しても，未完了の項目が消えたり増えたりしない．
        var generator = SeededGenerator(state: 28)
        let parts = ["- [ ] ", "- [x] ", "  - [ ] ", "  - [x] ", "    - [x] ", "- ", "  ", "", "```", "# ", "text"]
        for _ in 0..<300 {
            let lines = (0..<12).map { "\(parts.randomElement(using: &generator) ?? "")" + "\($0)" }
            let text = lines.map { $0.hasPrefix("```") ? "```" : $0 }.map { Int($0) == nil ? $0 : "" }.joined(separator: "\n")
            let start = NSRange(location: 0, length: 0)
            let moved = ChecklistTidy.movingCompletedToEnd(in: text, selection: start)?.text ?? text
            let sorted = { (value: String) in value.components(separatedBy: "\n").sorted() }
            guard sorted(moved) == sorted(text), ChecklistTidy.movingCompletedToEnd(in: moved, selection: start) == nil else {
                expect(false, "moving keeps every line and is stable: \(text.debugDescription)")
                break
            }
            let removed = ChecklistTidy.removingCompleted(in: text, selection: start)?.text ?? text
            let open = { (value: String) in ChecklistOutline(value).allItems.filter { $0.boxOffset != nil && !$0.isChecked }.map(\.text) }
            guard open(removed) == open(text), !ChecklistTidy.hasCompleted(in: removed) else {
                expect(false, "deleting keeps every unfinished item: \(text.debugDescription)")
                break
            }
        }
    }

    private mutating func testMarkdownInline() {
        let link = URL(string: "https://example.com/a_b")
        expectEqual(MarkdownParser.runs(in: "a **b *c*** ~~d~~ `*e*`"), [
            MarkdownRun("a "), MarkdownRun("b ", .bold), MarkdownRun("c", [.bold, .italic]), MarkdownRun(" "),
            MarkdownRun("d", .strikethrough), MarkdownRun(" "), MarkdownRun("*e*", .code),
        ], "styles can be nested, but not inside code")
        expectEqual(MarkdownParser.runs(in: "これは**「重要」**です"), [
            MarkdownRun("これは"), MarkdownRun("「重要」", .bold), MarkdownRun("です"),
        ], "Japanese text next to a marker is styled")
        expectEqual(MarkdownParser.runs(in: "***x*** __y__ _z_"), [
            MarkdownRun("x", [.bold, .italic]), MarkdownRun(" "), MarkdownRun("y", .bold), MarkdownRun(" "), MarkdownRun("z", .italic),
        ], "all emphasis markers are supported")
        expectEqual(MarkdownParser.runs(in: "[**文**書](https://example.com/a_b \"題名\")"), [
            MarkdownRun("文", .bold, url: link), MarkdownRun("書", url: link),
        ], "links can contain styles")
        expectEqual(MarkdownParser.runs(in: "(https://example.com/a_b)、https://example.com/a_bを参照"), [
            MarkdownRun("("), MarkdownRun("https://example.com/a_b", url: link), MarkdownRun(")、"),
            MarkdownRun("https://example.com/a_b", url: link), MarkdownRun("を参照"),
        ], "a plain URL ends before brackets and Japanese text")
        expectEqual(MarkdownParser.runs(in: "![図](https://example.com/a_b)"), [MarkdownRun("図", url: link)], "an image is shown as a link")
        expectEqual(MarkdownParser.runs(in: "\\*a\\* \\`"), [MarkdownRun("*a* `")], "escaped markers are shown")
    }

    private mutating func testChecklistOutline() {
        /// 項目を「行の範囲:文章」で，子を括弧で囲んで表す．
        func describe(_ groups: [[ChecklistItem]]) -> String {
            groups.map { group in
                group.map { item in
                    let box = item.boxOffset == nil ? "" : (item.isChecked ? "x " : "o ")
                    let children = item.children.isEmpty ? "" : "(\(describe(item.children)))"
                    return "\(item.lines.lowerBound)-\(item.lines.upperBound - 1):\(box)\(item.text)\(children)"
                }.joined(separator: ", ")
            }.joined(separator: " / ")
        }
        func check(_ text: String, _ expected: String, _ message: String) {
            expectEqual(describe(ChecklistOutline(text).lists), expected, message)
        }

        check("", "", "an empty memo has no lists")
        check("- [ ] a\n- [x] b\n* c\n1. d", "0-0:o a, 1-1:x b, 2-2:c, 3-3:d", "every kind of item is a sibling")
        check("- [ ] a\n  - [x] b\n    - c\n  - d\n- e", "0-3:o a(1-2:x b(2-2:c), 3-3:d), 4-4:e", "children follow the indent")
        check("- a\n - b\n\t- c", "0-0:a, 1-2:b(2-2:c)", "one space is not a child, a tab is")
        check("- [ ] a\n  more\n\n  after a blank\n\n- b\n", "0-3:o a, 5-5:b", "an item owns its indented lines, not the blanks after it")
        check("- a\ntext\n- b\n# h\n- c", "0-0:a / 2-2:b / 4-4:c", "other lines end a list")
        check("- a\n  - b\n detail\n  - c", "0-3:a(1-1:b / 3-3:c)", "a parent's line splits its children")
        check("- [ ] a\n  ```sh\n- [ ] no\n\n  ```\n- [ ] b", "0-4:o a, 5-5:o b", "code inside an item belongs to it")
        check("```\n- [ ] no\n```\n- [ ] a\n~~~\n- [ ] open", "3-3:o a", "code is never an item")
        check("> - [ ] quoted\n- [ ] a", "1-1:o a", "a quoted list is left alone")
        check("- - -\n- a", "1-1:a", "a rule is not an item")

        // 閲覧モードのチェックボックスと，同じ位置を指すこと．
        func boxes(_ blocks: [MarkdownBlock]) -> [Int] {
            blocks.flatMap { block -> [Int] in
                guard case .listItem(_, .checkbox(_, let offset), _) = block else { return [] }
                return [offset]
            }
        }
        let texts = [
            "日本語👩‍👩‍👧\r\n+ [ ] a\r\n   * [X] b\r\n\r\n\t- [x] c\n1. [ ] d\n-  [ ]\n- [ ]e",
            "- [ ] a\n  ```\n  - [ ] b\n  ```\n  - [x] c\n| x | y |\n|---|---|\n- [ ] | d\n\n- [ ] e",
            "- [ ] a | b\n--- | ---\n- [ ] c\n````\n```\n- [ ] d\n````\n- [ ] f\n***\n    - [ ] g",
        ]
        for text in texts {
            let outline = ChecklistOutline(text)
            expectEqual(
                outline.allItems.compactMap(\.boxOffset), boxes(MarkdownParser.blocks(in: text)),
                "checkboxes are where view mode shows them: \(text.debugDescription)"
            )
            let source = text as NSString
            for line in outline.lines {
                let range = NSRange(location: line.offset, length: line.text.utf16.count)
                expectEqual(source.substring(with: range), line.text, "every line keeps its place")
            }
        }
    }

    private mutating func testMarkdownKeepsText() {
        let untouched = [
            "snake_case_name と 2*3*4 と *.swift, *.md", "5~10 と 3~4", "a ** b ** c", "**閉じない", "`閉じない", "[x]: https",
            "<tag> &amp; [[wiki]] [a](b) [ ](", "C:\\Users\\name", "[開く](file:///etc/passwd)", "[実行](javascript:alert(1))",
            "[x](vscode://file/a)", "<ssh://host>", "****", "~~~~", "[a](https://)", "!", "[", "\\",
        ]
        for text in untouched {
            expectEqual(MarkdownParser.runs(in: text), [MarkdownRun(text)], "text is shown as is: \(text)")
        }

        // 壊れた記法が大量に並んでも固まらない．
        let started = Date()
        for piece in ["*a ", "**a", "_a ", "`a``", "[", "![a](", "<", "~~a ", "***a", "> ", "| a ", "[a](https://a.jp"] {
            let text = String(repeating: piece, count: 5_000)
            _ = MarkdownParser.blocks(in: text)
            _ = MarkdownParser.runs(in: text)
        }
        expect(Date().timeIntervalSince(started) < 20, "broken markup does not hang")
    }

    private mutating func testViewMode() throws {
        expect(!MemoSession(contextID: "a").isViewMode, "a memo starts in edit mode")

        var store = MemoSessionStore()
        store.updateSession(MemoSession(contextID: "ghostty:1", pages: [MemoPage(text: "a")], isViewMode: true))
        let detachedID = store.detachSession("ghostty:1") ?? ""
        expectEqual(store.session(for: detachedID)?.isViewMode, true, "a detached memo keeps its mode")
        _ = store.attachDetachedSession(detachedID, to: "ghostty:2")
        expectEqual(store.session(for: "ghostty:2")?.isViewMode, true, "an attached memo keeps its mode")
        store.clearSession(for: "ghostty:2")
        expectEqual(store.session(for: "ghostty:2")?.isViewMode, false, "a cleared memo returns to edit mode")

        let saved = SavedMemo(
            session: MemoSession(contextID: "global", pages: [MemoPage(text: "a")], isViewMode: true), terminal: nil
        )
        let data = try JSONEncoder().encode(saved)
        expectEqual(try JSONDecoder().decode(SavedMemo.self, from: data).makeSession(contextID: "global").isViewMode, true, "the mode is saved")

        var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        object["isViewMode"] = nil
        let old = try JSONDecoder().decode(SavedMemo.self, from: JSONSerialization.data(withJSONObject: object))
        expectEqual(old.makeSession(contextID: "global").isViewMode, false, "memos saved by older versions can be read")
    }

    private mutating func testOrcaActiveWorkspace() {
        func worktrees(_ rows: String, ok: Bool = true) -> Data {
            Data("{\"ok\": \(ok), \"result\": {\"worktrees\": [\(rows)]}}".utf8)
        }
        let rows = #"{"worktreeId": "a::/x", "isActive": false}, {"worktreeId": "b::/y", "isActive": true}"#
        expectEqual(OrcaLayoutParser.parseActiveWorktreeID(from: worktrees(rows)), "b::/y", "the workspace on screen is found")
        expectEqual(OrcaLayoutParser.parseActiveWorktreeID(from: worktrees(rows, ok: false)), nil, "failed queries are ignored")
        expectEqual(
            OrcaLayoutParser.parseActiveWorktreeID(from: worktrees(#"{"worktreeId": "a::/x"}"#)), nil,
            "Orca versions without isActive are detected"
        )

        func layout(_ id: String, tab: String) -> String {
            """
            {"worktreeId": "\(id)", "root": {"type": "group", "activeTabId": "\(tab)", "tabs": [{"tabId": "\(tab)", "title": "\(tab)"}]}}
            """
        }
        let layouts = Data(
            "{\"ok\": true, \"result\": {\"visualLayouts\": [\(layout("a::/x", tab: "tab-a")), \(layout("b::/y", tab: "tab-b"))]}}".utf8
        )
        expectEqual(
            OrcaLayoutParser.parseActiveTab(from: layouts, worktreeID: "b::/y")?.tabID, "tab-b",
            "the tab comes from the workspace on screen, not the first one"
        )
        expect(
            OrcaLayoutParser.parseActiveTab(from: layouts, worktreeID: "c::/z") == nil,
            "no other workspace's tab is used when the workspace has no terminal"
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
        expectEqual(tmux.tmuxPane, nil, "the pane is only set after checking that tmux is a parent")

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

    private mutating func testSendQueue() {
        func pending(_ text: String) -> [String] {
            SendQueue.pending(in: text).map(\.text)
        }
        expectEqual(pending(""), [], "nothing to send")
        expectEqual(pending("text\n- plain\n- [x] done\n- [ ]\n- [ ]  \n"), [], "only unfinished items with text are sent")
        expectEqual(pending("- [x] a\n- [ ] b  \ntext\n* [ ] c"), ["b", "c"], "items are sent from the top")
        expectEqual(
            pending("- [ ] 直して\n  - 理由\n    - 詳細\n  補足\n- [ ] 次"), ["直して\n- 理由\n  - 詳細\n補足", "次"],
            "indented details go with the item, without the shared indent"
        )
        expectEqual(
            pending("- [ ] run\n\n  ```sh\n  - [ ] x\n\n    ls\n  ```\n\n- [ ] b"), ["run\n\n```sh\n- [ ] x\n\n  ls\n```", "b"],
            "code in an item is sent as it is"
        )
        expectEqual(
            pending("- [ ] a\n  - [ ] a1\n    note\n  - [x] a2\n  end\n- [x] b\n  - [ ] b1"), ["a\nend", "a1\nnote", "b1"],
            "child checkboxes are separate instructions"
        )
        expectEqual(pending("> - [ ] quoted\n```\n- [ ] code\n```"), [], "quotes and code are not instructions")

        /// 送った項目に印を付けた文章．送っている間に文章が変わった場合も調べる．
        func marked(_ index: Int, of text: String, changedTo later: String? = nil) -> String? {
            let later = later ?? text
            guard let offset = SendQueue.boxOffset(of: SendQueue.pending(in: text)[index], in: later),
                  let toggle = MarkdownParser.checkboxToggle(at: offset, in: later)
            else { return nil }
            return (later as NSString).replacingCharacters(in: toggle.range, with: toggle.replacement)
        }
        expectEqual(marked(0, of: "👍\n- [ ] a\n- [ ] b"), "👍\n- [x] a\n- [ ] b", "the sent item is checked off")
        expectEqual(marked(0, of: "- [ ] a", changedTo: "new line\n- [ ] a"), "new line\n- [x] a", "it is found after an edit above")
        expectEqual(marked(1, of: "- [ ] a\n- [ ] a"), "- [ ] a\n- [x] a", "the same text twice: the sent one")
        expectEqual(marked(0, of: "- [ ] a", changedTo: "- [ ] ab"), nil, "a rewritten item is not checked off")
        expectEqual(marked(0, of: "- [ ] a", changedTo: "- [x] a"), nil, "an item checked by hand stays checked")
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

    private mutating func testDecisionParser() {
        func entries(_ text: String) -> [DecisionParser.Entry] { DecisionParser.entries(in: text) }
        func constraint(_ text: String) -> [DecisionParser.Entry] { [.init(kind: .constraint, text: text)] }
        func deadEnd(_ text: String) -> [DecisionParser.Entry] { [.init(kind: .deadEnd, text: text)] }

        for line in [
            "Constraint: 追加しない", "constraint：追加しない", "制約: 追加しない", "  制約 ： 追加しない  ", "- 制約: 追加しない",
            "- [x] 制約: 追加しない", "3. 制約: 追加しない", "> 制約: 追加しない", "#制約: 追加しない", "**制約**: 追加しない",
            "- **Constraint:** 追加しない",
        ] {
            expectEqual(entries(line), constraint("追加しない"), line)
        }
        for line in ["Dead-End: Redis", "dead end: Redis", "DEADEND: Redis", "却下案: Redis", "* **Dead-End**： Redis"] {
            expectEqual(entries(line), deadEnd("Redis"), line)
        }
        expectEqual(entries("制約: **必ず** `a: b` を使う"), constraint("**必ず** `a: b` を使う"), "marks in the text are kept")
        for line in ["制約:", "制約:   ", "制約を守る: はい", "この制約: x", "Constraints: x", "Dead-Ends: x", "制約 x", "| 制約: x |"] {
            expectEqual(entries(line), [], "not a record: \(line)")
        }
        expectEqual(entries("```\n制約: コード\n```\n却下案: 本文\n~~~\n制約: 閉じていない"), deadEnd("本文"), "code is skipped")
        expectEqual(entries("制約: 一\n文章\n  - 却下案: 二\r\n制約: 三").map(\.text), ["一", "二", "三"], "in the order of the memo")
    }

    private mutating func testDecisionSummary() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func decision(_ kind: Decision.Kind, _ text: String, _ day: Double) -> Decision {
            Decision(kind: kind, text: text, createdAt: start.addingTimeInterval(day * 86_400))
        }
        let heading = L10n.tr(
            ja: "このリポジトリで決まっていること（従ってください）:", en: "Already decided in this repository (please follow):"
        )
        expectEqual(DecisionSummary.text(for: []), nil, "nothing to add")
        expectEqual(
            DecisionSummary.text(for: [decision(.constraint, "A", 0), decision(.deadEnd, "X", 1), decision(.constraint, "B", 2)]),
            heading + L10n.tr(
                ja: "\n- 守る制約: B；A\n- 却下した案（再提案しない）: X",
                en: "\n- Constraints: B; A\n- Rejected (do not suggest again): X"
            ), "three lines, newest first"
        )
        expectEqual(
            DecisionSummary.text(for: [decision(.deadEnd, "X", 0)])?.components(separatedBy: "\n").count, 2, "two lines for one kind"
        )
        let long = String(repeating: "あ", count: 300)
        let many = (0..<50).map { decision(.constraint, "制約の文章その\($0)", Double($0)) } + [decision(.deadEnd, long, 0)]
        let summary = DecisionSummary.text(for: many) ?? ""
        let lines = summary.components(separatedBy: "\n")
        expectEqual(lines.count, 3, "many records are still three lines")
        expect(lines.allSatisfy { $0.count < 300 }, "and short: \(lines.map(\.count))")
        expect(lines.count > 1 && lines[1].contains("制約の文章その49"), "the newest is kept")
        expect(lines.count > 1 && lines[1].hasSuffix(L10n.tr(ja: "件）", en: " more)")), "and the number left out is shown")
        expect(lines.count > 2 && lines[2].hasSuffix("あ…"), "a long record is cut")
        expectEqual(DecisionParser.entries(in: summary), [], "a summary in a memo is not recorded again")
        expectEqual(SendQueue.pending(in: summary).count, 0, "nor sent as an instruction")
    }

    private mutating func testDecisionVault() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("data/decisions.json")
        let file = DecisionVaultFile(url: url)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = [DecisionParser.Entry(kind: .constraint, text: "A"), .init(kind: .deadEnd, text: "A"), .init(kind: .constraint, text: "A")]

        var vault = try file.load()
        expectEqual(vault, DecisionVault(), "nothing is recorded at first")
        try file.save(vault)
        expect(!file.exists, "and no file is made")
        expectEqual(vault.add(entries, directory: "/a/.git", name: "api", now: start), 2, "the same text is recorded once per kind")
        expectEqual(vault.add(entries, directory: "/a/.git", name: "api", now: start), 0, "nor again later")
        expectEqual(vault.add([], directory: "/c/.git", name: "c", now: start), 0, "nothing to add")
        expectEqual(vault.add(entries, directory: "/b/.git", name: "api", now: start), 2, "a repository with the same name is separate")
        _ = vault.add([.init(kind: .constraint, text: "B")], directory: "/a/.git", name: "api", now: start.addingTimeInterval(60))
        expectEqual(vault.decisions(in: "/a/.git").map(\.title), [
            "\(Decision.Kind.constraint.displayName): B", "\(Decision.Kind.constraint.displayName): A",
            "\(Decision.Kind.deadEnd.displayName): A",
        ], "newest first, then in the order of the memo")
        expectEqual(vault.decisions(in: "/none"), [], "an unknown repository")

        try file.save(vault)
        expectEqual(permissions(of: url), 0o600, "only the user can read it")
        expectEqual(permissions(of: url.deletingLastPathComponent()), 0o700, "in a private folder")
        expectEqual(try file.load(), vault, "read back")
        let ids = Set(vault.decisions(in: "/a/.git").map(\.id))
        vault.remove(ids, directory: "/b/.git")
        expectEqual(vault.decisions(in: "/b/.git").count, 2, "records of another repository are not removed")
        vault.remove(ids, directory: "/a/.git")
        expectEqual(vault.repositories.map(\.directory), ["/b/.git"], "an empty repository is dropped")
        vault.remove(Set(vault.decisions(in: "/b/.git").map(\.id)), directory: "/b/.git")
        try file.save(vault)
        expect(!file.exists, "the file is removed with the last record")

        for broken in ["", "{", #"{"version":2,"repositories":[]}"#] {
            try Data(broken.utf8).write(to: url)
            do {
                _ = try file.load()
                expect(false, "an unreadable file must fail: \(broken)")
            } catch {
                expectEqual(error as? UnreadableDecisionsError, UnreadableDecisionsError(path: url.path), "unreadable")
            }
            expectEqual(try String(contentsOf: url, encoding: .utf8), broken, "and is left as it is")
        }
    }

    private mutating func testDecisionNotes() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let location = GitLocation(root: "/work/login", repositoryName: "a/pi", worktreeName: "login", branch: "x")
        let note = root.appendingPathComponent("QuickMemo/a-pi - Decisions.md")
        func read() throws -> String { try String(contentsOf: note, encoding: .utf8) }
        let day = Self.noteDate.addingTimeInterval(-86_400)
        let decisions = [
            Decision(kind: .deadEnd, text: "X", createdAt: Self.noteDate), Decision(kind: .constraint, text: "A", createdAt: day),
        ]
        let archive = NoteArchive(folder: root, destination: .worktree, timeZone: Self.utc)
        expectEqual(try archive.appendDecisions(decisions, at: location, now: Self.noteDate), 2, "written")
        expectEqual(
            try read(), "## 2027-01-03 08:05\n\n- **Constraint** (2027-01-02): A\n- **Dead-End** (2027-01-03): X\n", "oldest first"
        )
        expectEqual(try archive.appendDecisions(decisions, at: location, now: Self.noteDate), 0, "not twice")
        let more = decisions + [Decision(kind: .constraint, text: "B", createdAt: Self.noteDate)]
        expectEqual(try archive.appendDecisions(more, at: location, now: Self.noteDate), 1, "only the new one")
        let extended = try read()
        expect(extended.hasSuffix("X\n\n## 2027-01-03 08:05\n\n- **Constraint** (2027-01-03): B\n"), "is added at the end")
        expectEqual(try archive.note(at: location).lastPathComponent, "a-pi - login.md", "memos go to another note")

        try FileManager.default.removeItem(at: note)
        let tagged = NoteArchive(folder: root, addsMetadata: true, timeZone: Self.utc)
        _ = try tagged.appendDecisions(decisions, at: location, now: Self.noteDate)
        let withProperties = try read()
        expect(withProperties.hasPrefix("---\nrepository: \"a/pi\"\ncreated: 2027-01-03\ntags:\n"), "with properties")
        let missing = NoteArchive(folder: root.appendingPathComponent("none"))
        expect((try? missing.appendDecisions(decisions, at: location)) == nil, "a missing folder is not made")
    }

    private mutating func testPromptProgress() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func progress(open: Int = 0, completed: Int = 0, _ state: AgentActivity.State? = nil) -> PromptProgress? {
            PromptProgress(
                openTaskCount: open, completedTaskCount: completed, agent: state.map { AgentActivity(state: $0, since: start) }
            )
        }
        func text(_ progress: PromptProgress?, after seconds: TimeInterval = 0) -> String? {
            progress?.text(now: start.addingTimeInterval(seconds))
        }

        expectEqual(progress(), nil, "nothing to report")
        expectEqual(progress(open: 2, completed: 1)?.stage, .staged, "unfinished items wait to be sent")
        expectEqual(progress(completed: 1)?.stage, .done, "every item is checked")
        expectEqual(progress(open: 2, .running)?.stage, .inFlight, "working wins over the remaining items")
        expectEqual(progress(open: 2, .done)?.stage, .staged, "the next item can be sent")
        expectEqual(progress(.done)?.stage, .done, "finished without a checklist")
        expectEqual(progress(open: 2)?.since, nil, "a checklist alone has no time")

        expectEqual(text(progress(open: 2)), L10n.tr(ja: "残り2件", en: "2 left"), "staged")
        expectEqual(text(progress(open: 2, .done), after: 60), L10n.tr(ja: "残り2件", en: "2 left"), "staged again")
        expectEqual(text(progress(.running), after: 59), L10n.tr(ja: "処理中 1分未満", en: "In flight <1 min"), "just started")
        expectEqual(
            text(progress(open: 1, .running), after: 185), L10n.tr(ja: "処理中 3分・残り1件", en: "In flight 3 min, 1 left"),
            "in flight with items left"
        )
        expectEqual(text(progress(completed: 1)), L10n.tr(ja: "完了", en: "Done"), "done without a time")
        expectEqual(text(progress(.done), after: 7_300), L10n.tr(ja: "完了 2時間前", en: "Done 2 h ago"), "hours")
        expectEqual(text(progress(.done), after: 180_000), L10n.tr(ja: "完了 2日前", en: "Done 2 d ago"), "days")
        expectEqual(
            text(progress(.done), after: -5), L10n.tr(ja: "完了 1分未満前", en: "Done <1 min ago"), "a clock set back"
        )

        var store = MemoSessionStore()
        store.setAgentState(.running, for: "tab", at: start)
        expect(store.session(for: "tab") == nil, "a tab that never opened a memo is not added")
        _ = store.ensureSession(contextID: "tab", label: "claude")
        store.applyText("- [x] a\n- [ ] b\n```\n- [ ] code\n```", replace: true, for: "tab")
        let updatedAt = store.session(for: "tab")?.updatedAt
        store.setAgentState(.running, for: "tab", at: start)
        expectEqual(store.session(for: "tab")?.updatedAt, updatedAt, "a notification does not change the memo")
        expectEqual(store.report(for: "tab")?.stage, .inFlight, "the report has the stage")
        expectEqual(store.report(for: "tab")?.stageSince, start, "and the time")
        expectEqual(
            store.report(for: "tab")?.statusLine,
            L10n.tr(ja: "処理中・未完了 1・完了 1", en: "in flight, 1 open, 1 done"), "the status line"
        )
        expectEqual(store.summaries().first?.progress?.openTaskCount, 1, "boxes in a code block are not counted")
        expect(store.summaries().first?.details.contains(L10n.tr(ja: "処理中", en: "In flight")) == true, "the list shows it")
        store.setAgentState(.done, for: "tab", at: start)
        expectEqual(store.report(for: "tab")?.stage, .staged, "one item is left")
        store.setAgentState(.idle, for: "tab", at: start)
        expectEqual(store.session(for: "tab")?.agent, nil, "the AI CLI was closed")
        store.setAgentState(.running, for: "tab", at: start)
        store.clearSession(for: "tab")
        expectEqual(store.session(for: "tab")?.agent?.state, .running, "clearing the memo does not stop the AI CLI")
        store.applyText("x", replace: true, for: "tab")
        let detached = store.detachSession("tab")
        expectEqual(detached.flatMap { store.session(for: $0) }?.agent, nil, "a closed tab runs nothing")
    }

    private mutating func testAgentCommand() throws {
        let context = TerminalContextHint(terminalKind: .ghostty, bundleIdentifier: nil)
        for state in AgentActivity.State.allCases {
            let action = try CLIParser.parse(arguments: ["--agent", state.rawValue], context: context)
            expectEqual(
                action, .notify(IPCRequest(command: .agent, focus: false, agentState: state, context: context)), state.rawValue
            )
        }
        // Codex の notify は，最後の引数に JSON を加える．
        let withPayload = try CLIParser.parse(
            arguments: ["--agent", "done", #"{"type":"agent-turn-complete"}"#, "-"],
            stdinText: { fatalError("the hook's input is not read") }
        )
        expectEqual(withPayload, .notify(IPCRequest(command: .agent, focus: false, agentState: .done)), "extra input is ignored")
        for arguments in [["--agent"], ["--agent", "stop"]] {
            expect((try? CLIParser.parse(arguments: arguments)) == nil, "\(arguments) is an error")
        }
        // 前の版のアプリの応答には，進み具合がない．
        let old = #"{"contextID":"a","label":"a","charCount":1,"isOpen":true,"isActive":true,"colorTag":"none","#
            + #""pageCount":1,"activePageIndex":0,"isCollapsed":false}"#
        expectEqual(
            try JSONDecoder().decode(SessionSummary.self, from: Data(old.utf8)).progress, nil, "an older app has no progress"
        )
    }

    private mutating func testTmuxPane() {
        func pane(_ value: String?, _ paneID: String? = "%3") -> TmuxPane? {
            TmuxPane(environment: ["TMUX": value, "TMUX_PANE": paneID].compactMapValues { $0 })
        }
        let found = pane("/no/such dir/a,b,812,0")
        expectEqual(found?.server, TmuxServer(socketPath: "/no/such dir/a,b", pid: 812), "the socket path may contain commas")
        expectEqual(found?.contextID, "tmux:812:%3:/no/such dir/a,b", "the server is part of the ID")
        expectEqual(TmuxPane(contextID: "tmux:812:%3:/no/such dir/a,b"), found, "the ID can be read back")
        expectEqual(TmuxPane(contextID: "tmux:812:%3:/a:b")?.server.socketPath, "/a:b", "even with a colon in the path")
        for value in [nil, "", "/tmp/s", "/tmp/s,0", "/tmp/s,x,0", "relative,812,0", "/tmp/s,1,0", ",812,0"] {
            expectEqual(pane(value), nil, "TMUX=\(value ?? "nil") is not a pane")
        }
        for paneID in [nil, "", "3", "%", "%x", "%3;kill-server", "%３"] {
            expectEqual(pane("/tmp/s,812,0", paneID), nil, "TMUX_PANE=\(paneID ?? "nil") is not a pane")
        }
        for id in ["tmux:%1", "tmux:default", "tmux:812:%3", "tmux:812:%3:relative", "ghostty:812:%3:/tmp/s", "global"] {
            expectEqual(TmuxPane(contextID: id), nil, "\(id) is not a pane")
        }
        if let found {
            expectEqual(TerminalSendRouter.route(contextID: found.contextID, terminalHandle: nil, knownBundleID: nil), .tmux(found), "a pane is sent to directly")
            expectEqual(TerminalReadRoute.route(contextID: found.contextID, terminalHandle: nil, knownBundleID: nil), .tmux(found), "and read directly")
        }
        // VS Code を tmux の中から起動した場合など，環境変数だけが残っていることがある．
        let parent = TmuxPane(environment: ["TMUX": "/tmp/s,\(getppid()),0", "TMUX_PANE": "%1"])
        expectEqual(parent?.contains(getpid()), getppid() > 1, "a child of the server is inside tmux")
        expectEqual(found?.contains(getpid()), false, "an inherited variable alone is not enough")

        let old = #"{"terminalKind":"ghostty"}"#
        expectEqual(try? JSONDecoder().decode(TerminalContextHint.self, from: Data(old.utf8)).tmuxPane, nil, "an older CLI sends no pane")
    }

    private mutating func testTmuxParsing() {
        let clients = "/dev/ttys001 90 812 %1 /dev/ttys011 a b:1.0 vim  x\n/dev/ttys002 91 812 %2 /dev/ttys012 作業:2.1 \n"
        let second = TmuxCLI.parseVisiblePane(clients, clientTTY: "/dev/ttys002", socketPath: "/tmp/s")
        expectEqual(second?.pane.contextID, "tmux:812:%2:/tmp/s", "the pane shown in the terminal")
        expectEqual(second?.ttyPath, "/dev/ttys012", "with the terminal inside it")
        let first = TmuxCLI.parseVisiblePane(clients, clientTTY: "/dev/ttys001", socketPath: "/tmp/s")
        expectEqual(first?.label, "a b:1.0 vim  x", "spaces in names are kept")
        expectEqual(first?.clientPID, 90, "and the client is known")
        expectEqual(TmuxCLI.parseVisiblePane(clients, clientTTY: "/dev/ttys00", socketPath: "/tmp/s"), nil, "another terminal")
        expectEqual(TmuxCLI.parseVisiblePane("", clientTTY: "/dev/ttys001", socketPath: "/tmp/s"), nil, "no client")

        let details = TmuxCLI.parseDetails("812 0 1 0 /dev/ttys011 a:1.0 vim\n", serverPID: 812)
        expectEqual(
            details, TmuxCLI.Details(isDead: false, isInMode: true, isActive: false, ttyPath: "/dev/ttys011", label: "a:1.0 vim"),
            "the state of a pane"
        )
        expectEqual(TmuxCLI.parseDetails("813 0 0 1 /dev/ttys011 a:1.0 vim\n", serverPID: 812), nil, "a pane of a restarted server")
        expectEqual(TmuxCLI.parseDetails("", serverPID: 812), nil, "a closed pane")

        let watching = "%1 100 90 /dev/ttys001\n%1 300 91 /dev/ttys002\n%2 900 92 /dev/ttys003\n"
        expectEqual(TmuxCLI.parseLatestClient(watching, paneID: "%1")?.pid, 91, "the terminal used last")
        expect(TmuxCLI.parseLatestClient(watching, paneID: "%3") == nil, "a pane that is not shown")
        expectEqual(TmuxCLI.parseOpenPanes("%1 /dev/ttys011\n%2 \n"), ["%1": "/dev/ttys011", "%2": ""], "open panes")
        expectEqual(TmuxCLI.parseOpenPanes("%1 /dev/ttys011\nbroken\n"), nil, "a partial list is not trusted")

        func literal(_ text: String) -> String? { TmuxCLI.literalArguments(text, paneID: "%1")?.last }
        expectEqual(TmuxCLI.literalArguments("-l x", paneID: "%1"), ["send-keys", "-l", "-t", "%1", "--", "-l x"], "text is not an option")
        expectEqual(literal("a; b;"), "a; b\\;", "the last semicolon would end the tmux command")
        expectEqual(literal("a\\;"), "a\\\\;", "even after a backslash")
        for text in ["a\nb", "a\rb", "", String(repeating: "あ", count: TmuxCLI.maxKeyBytes / 3 + 1)] {
            expectEqual(literal(text), nil, "pasted from a buffer instead")
        }
        expectEqual(TmuxCLI.keyArguments(.enter, paneID: "%1"), ["send-keys", "-t", "%1", "Enter"], "Enter")
        expectEqual(
            TmuxCLI.keyArguments(.controlEnter, paneID: "%1").suffix(7).compactMap { UInt8($0, radix: 16) }, Array("\u{1b}[13;5u".utf8),
            "Control-Enter is sent as its key code"
        )
    }

    /// 専用のサーバーを起動して，実際の tmux で確かめる．利用者の tmux には触れない．
    private mutating func testTmuxServer() throws {
        let candidates = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"]
        guard let tmuxPath = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            print("SKIP: tmux is not installed")
            return
        }
        // ソケットの場所には長さの上限（104 バイト）がある．
        let root = URL(fileURLWithPath: "/tmp/quickmemo-tmux-\(getpid())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let socket = root.appendingPathComponent("s").path
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("TMUX") }
        environment["TERM"] = "xterm-256color"
        environment["LC_ALL"] = "en_US.UTF-8"
        func tmux(_ arguments: String...) -> String {
            let output = ProcessRunner.run(
                executablePath: tmuxPath, arguments: ["-u", "-S", socket, "-f", "/dev/null"] + arguments, environment: environment, timeout: 5
            )
            return output.flatMap { String(data: $0.standardOutput, encoding: .utf8) }?.trimmingCharacters(in: .newlines) ?? ""
        }
        func waitUntil(_ condition: () -> Bool) -> Bool {
            for _ in 0..<150 {
                if condition() { return true }
                usleep(20_000)
            }
            return false
        }

        // 届いた文字を，加工せずにファイルへ書き出すプログラムを動かす．
        let received = root.appendingPathComponent("received")
        let recorder = "stty raw -echo; printf '\\033[?2004h'; exec cat > '\(received.path)'"
        _ = tmux("new-session", "-d", "-s", "作業 1", "-x", "80", "-y", "24", recorder)
        defer { _ = tmux("kill-server") }
        _ = tmux("new-window", "-d", "-t", "作業 1", "-n", "二つ目", "echo hello-from-pane; exec sleep 60")
        guard let pid = pid_t(tmux("display-message", "-p", "#{pid}")),
              let first = TmuxPane(environment: ["TMUX": "\(socket),\(pid),0", "TMUX_PANE": "%0"]),
              let second = TmuxPane(server: first.server, paneID: "%1"),
              let missing = TmuxPane(server: first.server, paneID: "%99")
        else {
            expect(false, "the test server starts")
            return
        }
        expectEqual(TmuxCLI.openPanes(on: first.server)?.keys.sorted(), ["%0", "%1"], "both panes are listed")
        expectEqual(TmuxCLI.state(of: first)?.clientTTY, nil, "no terminal shows the pane yet")

        let client = Process()
        client.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        client.arguments = ["-q", "/dev/null", tmuxPath, "-S", socket, "attach"]
        client.environment = environment
        // 入力を閉じると，script コマンドが Control-D を送ってしまう．
        let keyboard = Pipe()
        client.standardInput = keyboard
        client.standardOutput = FileHandle.nullDevice
        try client.run()
        defer {
            client.terminate()
            client.waitUntilExit()
            try? keyboard.fileHandleForWriting.close()
        }
        expect(waitUntil { TmuxCLI.state(of: first)?.clientTTY != nil }, "a terminal shows the pane")
        guard let shown = TmuxCLI.state(of: first), let clientTTY = shown.clientTTY, let clientPID = shown.clientPID,
              let attached = TmuxClient(ttyPath: clientTTY)
        else {
            expect(false, "the client is found from its terminal")
            return
        }
        expect(shown.label.hasPrefix("作業 1:0.0 "), "the label shows the place in tmux")
        expect(ProcessIdentity.ancestors(of: clientPID).contains(getpid()), "the program showing tmux is found from its parents")
        expectEqual(TmuxClient(ttyPath: shown.ttyPath), nil, "the terminal inside the pane is not a client")
        expectEqual(TmuxCLI.visiblePane(of: attached)?.pane, first, "both ways give the same ID")
        _ = tmux("select-window", "-t", "%1")
        expectEqual(TmuxCLI.visiblePane(of: attached)?.pane, second, "switching windows is noticed")
        expectEqual(TmuxCLI.visiblePane(of: attached)?.label, "作業 1:1.0 二つ目", "with the window name")
        expect(waitUntil { TmuxCLI.screen(of: second)?.contains("hello-from-pane") == true }, "the screen is read")

        // 利用者がコピーした文字を，送信で消したり並べ替えたりしない．
        _ = tmux("set-buffer", "copied by the user")
        func text() -> String { (try? String(contentsOf: received, encoding: .utf8)) ?? "" }
        expect(waitUntil { FileManager.default.fileExists(atPath: received.path) }, "the recorder is ready")
        var expected = ""
        func check(_ sent: String, _ arrived: String, keys: SubmitKeys? = nil, _ message: String) {
            expected += arrived
            expectEqual(TmuxCLI.send(sent, to: first, submitKeys: keys), .sent, "sent: \(message)")
            let isReceived = waitUntil { text().utf8.count >= expected.utf8.count }
            expect(isReceived, "arrived: \(message)")
            expectEqual(text(), expected, message)
        }
        check("日本語; $(id) `id` #{pid};", "日本語; $(id) `id` #{pid};", "a line arrives as it is")
        expectEqual(TmuxCLI.visiblePane(of: attached)?.pane, first, "and its pane is shown")
        _ = tmux("select-window", "-t", second.paneID)
        _ = tmux("select-pane", "-t", second.paneID)
        expected += "背景"
        expectEqual(TmuxCLI.send("背景", to: first, submitKeys: nil, showsPane: false), .sent, "sent to a pane that is not shown")
        expect(waitUntil { text().utf8.count >= expected.utf8.count }, "it arrives")
        expectEqual(TmuxCLI.visiblePane(of: attached)?.pane, second, "and the shown pane stays")
        check("-l a\\;", "-l a\\;", "a line that looks like an option")
        check("一\n\ttwo;\n", "\u{1b}[200~一\r\ttwo;\r\u{1b}[201~", "several lines arrive as one paste")
        let long = String(repeating: "あ", count: 9_000)
        check(long, "\u{1b}[200~\(long)\u{1b}[201~", "a long line")
        _ = tmux("copy-mode", "-t", "%0")
        check("q", "q\r", keys: SubmitKeys(setting: .enter), "while looking at past output")
        check("x", "x\r", keys: SubmitKeys(setting: .controlEnter), "the chosen key is only for AI CLIs")
        expectEqual(tmux("list-buffers", "-F", "#{buffer_sample}"), "copied by the user", "the user's copied text is kept")

        // 文字が入った直後にペインを閉じ，Enter を押せないようにする．
        _ = tmux("new-window", "-d", "-t", "作業 1", "exec sleep 60")
        if let closing = tmux("list-panes", "-a", "-F", "#{pane_id}").split(separator: "\n").last.map(String.init),
           let pane = TmuxPane(server: first.server, paneID: closing)
        {
            _ = tmux("set-hook", "-g", "after-send-keys", "kill-pane -t \(closing)")
            expectEqual(
                TmuxCLI.send("x", to: pane, submitKeys: SubmitKeys(setting: .enter)), .pastedOnly,
                "pasted text is not reported as unsent when only Enter fails"
            )
            _ = tmux("set-hook", "-gu", "after-send-keys")
        } else {
            expect(false, "a pane that closes was opened")
        }

        expectEqual(TmuxCLI.send("x", to: missing, submitKeys: nil), .failed, "a closed pane gets nothing")
        expectEqual(TmuxCLI.screen(of: missing), nil, "and cannot be read")
        let restarted = TmuxPane(contextID: "tmux:\(getpid()):%0:\(socket)")
        expectEqual(restarted.flatMap(TmuxCLI.state(of:)), nil, "a pane of another server is not used")
        _ = tmux("kill-server")
        expect(waitUntil { TmuxCLI.openPanes(on: first.server) == nil }, "a stopped server has no list")
        expectEqual(TmuxCLI.send("x", to: first, submitKeys: nil), .failed, "and nothing is sent")
    }

    /// 送信のキーを，AI CLI のキー設定に合わせる．
    private mutating func testSubmitKeys() throws {
        for (name, code) in [
            ("ctrl+enter", "13;5u"), ("Control-Return", "13;5u"), ("shift+enter", "13;2u"), ("alt-enter", "13;3u"),
            ("cmd+enter", "13;9u"), ("super-enter", "13;9u"), ("ctrl+shift+enter", "13;6u"),
        ] {
            expectEqual(EnterKey(name: name)?.controlSequence, code, name)
        }
        expectEqual(EnterKey(name: "enter"), .enter, "plain Enter")
        expectEqual(EnterKey.enter.controlSequence, nil, "which needs no key code")
        for name in ["ctrl+j", "ctrl+x enter", "hyper+enter", "ctrl+shift+-", "", "+"] {
            expectEqual(EnterKey(name: name), nil, "not a key with Enter: \(name)")
        }

        for (command, agent) in [
            ("claude", AgentCLI.claudeCode), ("claude\n", .claudeCode), ("/Users/me/.local/bin/claude", .claudeCode),
            ("/opt/homebrew/bin/codex", .codex), ("agy", .antigravity),
        ] {
            expectEqual(AgentCLI(command: command), agent, command)
        }
        for command in ["-/bin/zsh", "ssh", "tmux", "node", "claude-helper", ""] {
            expectEqual(AgentCLI(command: command), nil, "not an AI CLI: \(command)")
        }

        let home = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        func key(_ agent: AgentCLI?, _ setting: SubmitKey = .automatic) -> String {
            SubmitKeys(setting: setting, home: home).key(for: agent).controlSequence ?? "enter"
        }
        func write(_ text: String, to path: String) throws {
            let file = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        let agents: [AgentCLI] = [.claudeCode, .codex, .antigravity]
        expectEqual(agents.map { key($0) }, ["enter", "enter", "enter"], "no settings")
        var isLookedUp = false
        _ = SubmitKeys(setting: .automatic, home: home).key(for: { isLookedUp = true; return .codex }())
        expect(!isLookedUp, "the program is not looked up when every key is Enter")
        expectEqual(key(.claudeCode, .controlEnter), "13;5u", "a chosen key works without the file")

        func claude(_ chat: String) throws -> String {
            try write("{\"bindings\": [\(chat)]}", to: ".claude/keybindings.json")
            return key(.claudeCode)
        }
        let chat = "\"context\": \"Chat\", \"bindings\""
        expectEqual(
            try claude("{\(chat): {\"enter\": \"chat:newline\", \"cmd+enter\": \"chat:submit\", \"ctrl+enter\": \"chat:submit\"}}"),
            "13;5u", "Control-Enter comes before Command-Enter"
        )
        expectEqual(key(.claudeCode, .enter), "enter", "a chosen key wins")
        expectEqual(key(.codex), "enter", "the other AI CLIs keep their own key")
        expectEqual(key(nil), "enter", "and a shell gets Enter")
        expectEqual(try claude("{\(chat): {\"ctrl+enter\": \"chat:submit\"}}"), "enter", "Enter still submits")
        expectEqual(try claude("{\(chat): {\"enter\": null, \"shift+enter\": \"chat:submit\"}}"), "13;2u", "Shift-Enter")
        expectEqual(try claude("{\(chat): {\"enter\": \"chat:newline\"}}"), "enter", "no key submits")
        expectEqual(
            try claude("{\"context\": \"Global\", \"bindings\": {\"enter\": null, \"ctrl+enter\": \"chat:submit\"}}"),
            "enter", "another context is not the input box"
        )
        expectEqual(
            try claude("{\(chat): {\"enter\": null}}, {\(chat): {\"ctrl+enter\": \"chat:submit\"}}"), "13;5u", "several blocks"
        )
        for broken in ["", "[]", "{\"bindings\": {}}", "{\"bindings\": [{\"context\": \"Chat\"}]}", "not json"] {
            try write(broken, to: ".claude/keybindings.json")
            expectEqual(key(.claudeCode), "enter", "unusable file: \(broken)")
        }

        func codex(_ text: String) throws -> String {
            try write(text, to: ".codex/config.toml")
            return key(.codex)
        }
        let composer = "model = \"x\"\n[tui.keymap.composer]\n"
        expectEqual(try codex(composer + "submit = [\"ctrl-enter\", \"super-enter\"] # \"enter\""), "13;5u", "a list")
        expectEqual(try codex(composer + "submit = 'shift-enter'"), "13;2u", "one key")
        expectEqual(try codex(composer + "submit = [\n  # \"enter\"\n  \"alt-enter\",\n]\nqueue = \"enter\""), "13;3u", "several lines")
        expectEqual(try codex(composer + "queue = \"ctrl-enter\"\n[other]\nsubmit = \"ctrl-enter\""), "enter", "another table")
        expectEqual(try codex("[tui.keymap.global]\nsubmit = \"ctrl-enter\""), "13;5u", "the key for every screen")
        expectEqual(
            try codex("[tui.keymap.global]\nsubmit = \"ctrl-enter\"\n[tui.keymap.composer]\nsubmit = \"enter\""), "enter",
            "the input box comes first"
        )
        for broken in ["", composer + "submit", composer + "submit = [", composer + "submit = []", composer + "submit = \""] {
            expectEqual(try codex(broken), "enter", "unusable file: \(broken)")
        }

        try write("{\"cli.enter\": [\"ctrl+enter\"], \"prompt.insert_newline\": [\"enter\"]}", to: ".gemini/antigravity-cli/keybindings.json")
        expectEqual(key(.antigravity), "13;5u", "Antigravity")
        expectEqual(key(.antigravity, .enter), "13;5u", "the setting is only for Claude Code")
        expectEqual(key(.claudeCode), "enter", "and the others stay")
        try write("{\"cli.exit\": [\"ctrl+enter\"]}", to: ".gemini/antigravity-cli/keybindings.json")
        expectEqual(key(.antigravity), "enter", "no key of its own")
    }

    private mutating func testTerminalScripts() {
        let hostile = "a\" & (do shell script \"id\") & \"\\\n$(id) `id` '; 日本語"
        var error: NSDictionary?
        let evaluated = NSAppleScript(source: EditorTextHelpers.appleScriptStringLiteral(hostile))?
            .executeAndReturnError(&error)
        expectEqual(evaluated?.stringValue, hostile, "AppleScript literal round-trips quotes, backslashes and newlines")

        let ghostty = TerminalScripts.ghosttySend(text: hostile, tabID: "tab-1", submitKey: .enter)
        expect(ghostty.contains("send key \"enter\""), "submit presses Enter")
        expect(!ghostty.contains("front window"), "Ghostty send never falls back to the front window")
        expect(ghostty.contains("activate window"), "sending shows the terminal")
        let quiet = TerminalScripts.ghosttySend(text: "x", tabID: "tab-1", submitKey: .enter, presentation: .select)
        expect(!quiet.contains("activate"), "sending item by item keeps the memo in front")
        expect(quiet.contains("select tab") && quiet.contains("send key"), "the tab is still selected and Enter is pressed")
        let background = TerminalScripts.ghosttySend(text: "x", tabID: "tab-1", submitKey: .enter, presentation: .keep)
        expect(!background.contains("activate"), "sending to several tabs does not bring the terminal to the front")
        let isRestoredLast = background.range(of: "select tab shownTab").flatMap { restored in
            background.range(of: "send key").map { $0.upperBound < restored.lowerBound }
        }
        expectEqual(isRestoredLast, true, "the tab shown before is selected again after the key is pressed")
        expect(!ghostty.contains("select tab shownTab"), "a usual send stays on the tab")
        let pasteOnly = TerminalScripts.ghosttySend(text: "x", tabID: "tab-1", submitKey: nil)
        expect(!pasteOnly.contains("send key") && !pasteOnly.contains("perform action"), "paste-only does not press a key")
        let controlEnter = TerminalScripts.ghosttySend(text: "x", tabID: "tab-1", submitKey: .controlEnter)
        expect(controlEnter.contains("perform action \"csi:13;5u\" on targetTerm"), "Control-Enter is sent as its key code")
        expect(!controlEnter.contains("send key"), "Control-Enter does not trigger a Ghostty shortcut or press Enter")
        expect(
            TerminalScripts.ghosttyForegroundProcess(tabID: hostile)
                .contains(EditorTextHelpers.appleScriptStringLiteral(hostile)),
            "the tab ID is escaped when looking up its process"
        )

        let iTerm = TerminalScripts.iTerm2Send(text: "x", sessionID: "UUID-1", submit: false)
        expect(iTerm.contains("\"UUID-1\"") && iTerm.contains("newline NO"), "iTerm2 send targets a session without Enter")
        expect(!iTerm.contains("current session"), "iTerm2 send never falls back to the current session")
        expect(!iTerm.contains("[200~"), "a single line is sent to iTerm2 as is")
        let multiline = TerminalScripts.iTerm2Send(text: "a\nb", sessionID: "UUID-1", submit: false)
        expect(
            multiline.contains("\"\u{1b}[200~a\" & linefeed & \"b\u{1b}[201~\" newline NO"),
            "multi-line text reaches iTerm2 as one paste"
        )
        expect(!multiline.contains("newline YES"), "a multi-line paste to iTerm2 does not press Enter")
        let submitted = TerminalScripts.iTerm2Send(text: "a\nb", sessionID: "UUID-1", submit: true)
        expect(
            submitted.contains("b\u{1b}[201~\" newline NO") && submitted.contains("write text \"\" newline YES"),
            "submit presses Enter after the paste has ended"
        )
        expectEqual(BracketedPaste.wrapIfMultiline("one line"), "one line", "a single line is not wrapped")
        expectEqual(
            BracketedPaste.wrapIfMultiline("a\u{1b}[20\u{1b}[201~1~\nrm"),
            "\u{1b}[200~a[20[201~1~\nrm\u{1b}[201~",
            "text cannot end the paste early"
        )
    }

    private mutating func testWezTermCLI() {
        let json = Data("""
        [{"pid": 100, "focused_pane_id": 4}, {"pid": 200, "focused_pane_id": 7}, {"pid": 300, "focused_pane_id": null}]
        """.utf8)
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: json, guiPID: 200), 7, "focused pane of the GUI process is used")
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: json, guiPID: 300), nil, "no focused pane returns nil")
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: json, guiPID: 999), nil, "an unknown client returns nil")
        expectEqual(WezTermCLI.focusedPaneID(fromClientsJSON: Data("oops".utf8), guiPID: 200), nil, "invalid JSON returns nil")
        expectEqual(
            WezTermCLI.paneTTYs(fromListJSON: Data(#"[{"pane_id": 0, "tty_name": "/dev/ttys001"}, {"pane_id": 3}]"#.utf8)),
            [0: "/dev/ttys001", 3: ""], "open panes are listed with their TTY"
        )
        expectEqual(
            WezTermCLI.paneTTYs(fromListJSON: Data(#"[{"pane_id": 0}, {"tab_id": 3}]"#.utf8)), nil,
            "a partly unreadable list is rejected"
        )
        expectEqual(
            WezTermCLI.paneTTYs(fromListJSON: Data("oops".utf8)), nil, "an invalid list is not an empty list"
        )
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

    private mutating func testOrcaSendArguments() {
        let hostile = "--enter --terminal other"
        expectEqual(
            OrcaCLI.sendArguments(handle: "term_1", text: hostile, submit: false),
            ["terminal", "send", "--terminal=term_1", "--text=--enter --terminal other", "--json"],
            "a memo starting with dashes is not read as Orca options"
        )
        expectEqual(
            OrcaCLI.sendArguments(handle: "term_1", text: "a\nb", submit: true),
            ["terminal", "send", "--terminal=term_1", "--text=\u{1b}[200~a\nb\u{1b}[201~", "--enter", "--json"],
            "multi-line text is one paste even when it is submitted"
        )
    }

    /// 終了要求を無視するコマンドも強制終了し，プロセスを残さない．
    private mutating func testProcessRunnerKillsStubbornCommand() {
        let marker = "quick-memo-test-\(UUID().uuidString)"
        let pidFile = FileManager.default.temporaryDirectory.appendingPathComponent(marker)
        defer { try? FileManager.default.removeItem(at: pidFile) }

        let started = Date()
        let result = ProcessRunner.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo $$ > \"$0\"; trap '' TERM; while :; do :; done", pidFile.path],
            timeout: 0.5
        )
        expect(result == nil, "a command that ignores SIGTERM times out")
        expect(Date().timeIntervalSince(started) < 4, "a command that ignores SIGTERM is stopped promptly")

        let pidText = (try? String(contentsOf: pidFile, encoding: .utf8)) ?? ""
        guard let pid = pid_t(pidText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            expect(false, "the stubborn command started")
            return
        }
        // 回収されていないゾンビにも kill(pid, 0) は成功するため，どちらも残っていないことを確かめられる．
        let deadline = Date().addingTimeInterval(3)
        while kill(pid, 0) == 0, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        expect(kill(pid, 0) != 0 && errno == ESRCH, "no process or zombie is left behind")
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

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickmemo-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func permissions(of url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
    }

    private mutating func testMemoArchive() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400

        func session(_ id: String, _ text: String, age: TimeInterval = 0, excluded: Bool = false) -> MemoSession {
            MemoSession(
                contextID: id,
                label: id,
                pages: [MemoPage(text: text)],
                updatedAt: now.addingTimeInterval(-age),
                isExcludedFromSaving: excluded
            )
        }

        let sessions = [
            session("ghostty:tab-1", "keep"),
            session("ghostty:tab-2", "secret", excluded: true),
            session("ghostty:tab-3", " \n"),
            session("ghostty:tab-4", "old", age: 8 * day),
        ]
        func saved(_ retention: MemoRetention) -> [String] {
            MemoArchiver.savedMemos(from: sessions, retention: retention, now: now, terminal: { _ in nil }).map(\.contextID)
        }
        expectEqual(saved(.off), [], "nothing is saved when saving is off")
        expectEqual(saved(.sevenDays), ["ghostty:tab-1"], "excluded, blank and expired memos are not saved")
        expectEqual(saved(.thirtyDays), ["ghostty:tab-1", "ghostty:tab-4"], "retention decides what has expired")
        let ancient = [session("ghostty:tab-5", "ancient", age: 10_000 * day), session("ghostty:tab-6", "secret", excluded: true)]
        let kept = MemoArchiver.savedMemos(from: ancient, retention: .forever, now: now, terminal: { _ in nil })
        expectEqual(kept.map(\.contextID), ["ghostty:tab-5"], "keep forever never expires, but still honors --no-save")
        expectEqual(
            MemoArchiver.restoredMemos(from: kept, retention: .forever, now: now, isRunning: { _ in true }).count,
            1,
            "memos kept forever are restored"
        )
        expectEqual(MemoRetention(rawValue: 0), .off, "an unset preference still means saving is off")

        expect(!sessions.contains(where: TabCloseAction.keep.applies(to:)), "memos are kept when a tab closes by default")
        expectEqual(
            sessions.filter(TabCloseAction.archive.applies(to:)).map(\.contextID),
            ["ghostty:tab-1", "ghostty:tab-4"],
            "excluded and blank memos are not appended to notes when a tab closes"
        )
        expectEqual(
            sessions.filter(TabCloseAction.delete.applies(to:)).count, 4, "deleting on close also covers memos marked --no-save"
        )
        let independent = [session("global", "a"), session("warp:app", "b"), session(MemoArchiver.makeDetachedID(), "c")]
        expect(
            !independent.contains(where: TabCloseAction.delete.applies(to:)),
            "memos that do not belong to one tab are never deleted by a closed tab"
        )

        let owner = TerminalOwner(bundleID: TerminalBundleID.ghostty, pid: getpid())
        expectEqual(owner?.isStillRunning, true, "a live process is recognized")
        var reused = owner
        reused?.processIdentifier = "\(getpid())@0.0"
        expectEqual(reused?.isStillRunning, false, "a reused PID is not mistaken for the same process")

        let memos = [
            SavedMemo(session: session("ghostty:tab-1", "tab"), terminal: owner),
            SavedMemo(session: session("tty:/dev/ttys001", "unknown terminal"), terminal: nil),
            SavedMemo(session: session("global", "global"), terminal: nil),
            SavedMemo(session: session("global-old", "old", age: 2 * day), terminal: nil),
        ]
        func restore(_ retention: MemoRetention, running: Bool) -> [RestoredMemo] {
            MemoArchiver.restoredMemos(from: memos, retention: retention, now: now, isRunning: { _ in running })
        }
        let same = restore(.oneDay, running: true)
        expectEqual(same.count, 3, "expired memos are not restored")
        expectEqual(same[0].session.contextID, "ghostty:tab-1", "tab memos stay on their tab while the terminal keeps running")
        expectEqual(same[0].terminal, owner, "the owning terminal is restored")
        expect(MemoArchiver.isDetached(same[1].session.contextID), "memos without a known terminal are detached")
        expectEqual(same[2].session.contextID, "global", "the global memo keeps its ID")

        let restarted = restore(.oneDay, running: false)
        expect(
            MemoArchiver.isDetached(restarted[0].session.contextID),
            "tab memos are detached after the terminal restarts, because tab IDs may be reused"
        )
        expectEqual(restarted[0].session.currentPage.text, "tab", "detached memos keep their text")
        expectEqual(
            TerminalSendRouter.route(contextID: restarted[0].session.contextID, terminalHandle: nil, knownBundleID: nil),
            .clipboard(activateBundleID: nil),
            "detached memos are never sent to a terminal"
        )
        expectEqual(restore(.off, running: true), [], "nothing is restored when saving is off")
    }

    private mutating func testCloudMemos() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let drive = root.appendingPathComponent("drive", isDirectory: true)
        var folder = CloudMemoFolder(drive: drive)
        var tracker = CloudMemoTracker()
        var store = MemoSessionStore()
        let id = "ghostty:tab-1"

        func sync() throws -> [CloudMemoOperation] {
            let changes = tracker.changes(for: Array(store.sessions.values))
            for (contextID, name) in changes.names { store.setCloudFileName(name, for: contextID) }
            for operation in changes.operations {
                try folder.perform(operation)
                if case .write(let name, let text) = operation {
                    store.setCloudDigest(CloudMemoFolder.digest(of: text), forFile: name)
                }
            }
            return changes.operations
        }
        func files() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? []).sorted()
        }
        func contents(_ name: String) -> String? {
            try? String(contentsOf: folder.url.appendingPathComponent(name), encoding: .utf8)
        }

        expect(!folder.isAvailable, "a Mac without iCloud Drive is recognized")
        do {
            try folder.perform(.write(name: "a.md", text: "x"))
            expect(false, "writing without iCloud Drive must fail")
        } catch {
            expectEqual(error as? CloudMemoError, .unavailable, "writing without iCloud Drive fails")
        }
        expect(!FileManager.default.fileExists(atPath: drive.path), "iCloud Drive itself is never created")

        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try "other".write(to: folder.url.appendingPathComponent("other Mac.md"), atomically: true, encoding: .utf8)
        expectEqual(try sync(), [], "launching without memos changes nothing")
        expectEqual(files(), ["other Mac.md"], "files from earlier launches and other Macs are kept")

        store.ensureSession(contextID: id, label: "◑ API/認証")
        expectEqual(try sync(), [], "blank memos are not copied")
        store.applyText("first", replace: true, for: id)
        _ = try sync()
        guard let name = store.session(for: id)?.cloudFileName else {
            expect(false, "a copied memo remembers its file name")
            return
        }
        expect(name.contains(" API-認証 ") && !name.contains("◑"), "the file name uses a safe label")
        expectEqual(contents(name), "first", "the memo is copied")
        expectEqual(permissions(of: folder.url.appendingPathComponent(name)), 0o600, "copies are readable only by the owner")

        store.updateLabel("◐ API/認証", for: id)
        expectEqual(try sync(), [], "a changing tab title does not cause uploads")

        guard let detachedID = store.detachSession(id) else {
            expect(false, "the memo is detached")
            return
        }
        expectEqual(try sync(), [], "detaching a memo keeps its file")
        expectEqual(store.attachDetachedSession(detachedID, to: "ghostty:tab-2"), .attached, "the memo is attached")
        expectEqual(try sync(), [], "attaching a memo keeps its file")

        var session = store.session(for: "ghostty:tab-2")!
        session.isExcludedFromSaving = true
        store.updateSession(session)
        expectEqual(try sync(), [.remove(name: name)], "--no-save removes the copy")
        expectEqual(files(), ["other Mac.md"], "only the memo's own file is removed")
        session = store.session(for: "ghostty:tab-2")!
        session.isExcludedFromSaving = false
        store.updateSession(session)
        _ = try sync()
        expectEqual(files().count, 2, "allowing saving copies the memo again")

        // 消した後に取り消した場合．
        store.applyText("", replace: true, for: "ghostty:tab-2")
        _ = try sync()
        expectEqual(files(), ["other Mac.md"], "clearing a memo removes its copy")
        store.applyText("undone", replace: true, for: "ghostty:tab-2")
        _ = try sync()
        let second = store.session(for: "ghostty:tab-2")!.cloudFileName!
        expectEqual(contents(second), "undone", "undoing a clear copies the memo again")

        // iPhone などで編集された場合．
        try "edited".write(to: folder.url.appendingPathComponent(second), atomically: true, encoding: .utf8)
        store.applyText("newer", replace: true, for: "ghostty:tab-2")
        _ = try sync()
        expectEqual(contents(second), "newer", "the memo is still copied after an outside edit")
        let edited = (second as NSString).deletingPathExtension + " (edited).md"
        expectEqual(contents(edited), "edited", "an outside edit is kept as a separate file")
        try "edited again".write(to: folder.url.appendingPathComponent(second), atomically: true, encoding: .utf8)
        store.removeSession("ghostty:tab-2")
        _ = try sync()
        expectEqual(contents(second), "edited again", "an edited file is not deleted with its memo")

        // 再起動後に復元したメモ．
        var restored = MemoSession(contextID: "global", pages: [MemoPage(text: "kept")])
        restored.cloudFileName = "2026-01-01 kept 12345678.md"
        restored.cloudDigest = CloudMemoFolder.digest(of: "kept")
        let saved = SavedMemo(session: restored, terminal: nil)
        let again = MemoArchiver.restoredMemos(from: [saved], retention: .forever, now: Date()).map(\.session)
        try "kept".write(to: folder.url.appendingPathComponent(restored.cloudFileName!), atomically: true, encoding: .utf8)
        folder = CloudMemoFolder(drive: drive)
        tracker = CloudMemoTracker()
        for operation in tracker.adopt(again) { try folder.perform(operation) }
        store = MemoSessionStore()
        again.forEach { store.updateSession($0) }
        expectEqual(try sync(), [], "a restored memo reuses its file")
        store.removeSession("global")
        _ = try sync()
        expect(contents(restored.cloudFileName!) == nil, "clearing a restored memo removes its earlier copy")

        // 書き出す前に終了した場合や，コピーをオフにしている間に編集した場合は，ファイルがメモより古い．
        func relaunch(memo: String, file: String, exported: String?) throws -> String {
            let name = "2026-01-02 memo \(UUID().uuidString).md"
            try file.write(to: folder.url.appendingPathComponent(name), atomically: true, encoding: .utf8)
            let session = MemoSession(
                contextID: "global", pages: [MemoPage(text: memo)],
                cloudFileName: name, cloudDigest: exported.map(CloudMemoFolder.digest(of:))
            )
            let saved = MemoArchiver.savedMemos(from: [session], retention: .forever, now: Date(), terminal: { _ in nil })
            folder = CloudMemoFolder(drive: drive)
            tracker = CloudMemoTracker()
            store = MemoSessionStore()
            for memo in MemoArchiver.restoredMemos(from: saved, retention: .forever, now: Date()) {
                store.updateSession(memo.session)
                for operation in tracker.adopt([memo.session]) { try folder.perform(operation) }
            }
            return name
        }
        let editedCount = files().filter { $0.contains("(edited)") }.count
        var stale = try relaunch(memo: "B", file: "A", exported: "A")
        _ = try sync()
        expectEqual(contents(stale), "B", "a stale copy is updated after a restart")
        store.removeSession("global")
        _ = try sync()
        expect(contents(stale) == nil, "an updated copy is removed with its memo")
        stale = try relaunch(memo: "B", file: "A", exported: "A")
        store.removeSession("global")
        _ = try sync()
        expect(contents(stale) == nil, "a stale copy is removed with its memo")
        expectEqual(
            files().filter { $0.contains("(edited)") }.count, editedCount, "a stale copy is not mistaken for an outside edit"
        )
        stale = try relaunch(memo: "A", file: "phone", exported: "A")
        store.removeSession("global")
        _ = try sync()
        expectEqual(contents(stale), "phone", "an outside edit made before a restart is kept")

        store.applyText("retry", replace: true, for: "global")
        let failing = tracker.changes(for: Array(store.sessions.values))
        guard case .write(let failedName, _)? = failing.operations.first else {
            expect(false, "a new memo is written")
            return
        }
        store.setCloudFileName(failedName, for: "global")
        tracker.markFailed(failedName)
        expectEqual(try sync(), [.write(name: failedName, text: "retry")], "a failed copy is tried again")
        expect(!CloudMemoTracker.isValidName("../x.md"), "names cannot leave the folder")
    }

    private mutating func testMemoArchiveFile() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("data", isDirectory: true)
        let file = MemoArchiveFile(url: directory.appendingPathComponent("memos.json"))
        expectEqual(try file.load(), [], "a missing file loads as empty")

        let updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let memo = SavedMemo(
            session: MemoSession(
                contextID: "global",
                label: "日本語",
                pages: [MemoPage(text: "一\n\"二\""), MemoPage(text: "three")],
                activePageIndex: 1,
                colorTag: .blue,
                updatedAt: updatedAt
            ),
            terminal: TerminalOwner(bundleID: TerminalBundleID.ghostty, pid: getpid())
        )
        try file.save([memo])
        expectEqual(try file.load(), [memo], "saved memos round-trip")
        expectEqual(permissions(of: file.url), 0o600, "the memo file is private")
        expectEqual(permissions(of: directory), 0o700, "the data folder is private")
        let backupValues = try file.url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        expectEqual(backupValues.isExcludedFromBackup, true, "the memo file is excluded from backups")

        try file.save([memo, memo])
        expectEqual(permissions(of: file.url), 0o600, "overwriting keeps the file private")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        expectEqual(names, ["memos.json"], "no temporary files are left behind")

        for (index, content) in ["{broken", "{\"version\":1,\"mem"].enumerated() {
            try Data(content.utf8).write(to: file.url)
            let contents = try file.loadContents()
            expectEqual(contents.memos, [], "a corrupt file does not prevent startup")
            expectEqual(file.corruptURLs.count, index + 1, "every corrupt file is kept")
            guard let copy = contents.setAsideURL else {
                expect(false, "a corrupt file is set aside")
                continue
            }
            expectEqual(try String(contentsOf: copy, encoding: .utf8), content, "as it was")
            expectEqual(permissions(of: copy), 0o600, "the corrupt copy is private")
        }
        expectEqual(try file.loadContents(), .init(memos: []), "a missing file is just empty")

        try file.save([memo])
        try file.deleteAll()
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [], "turning saving off removes every copy")

        try file.save([memo])
        try file.save([])
        expect(!FileManager.default.fileExists(atPath: file.url.path), "clearing all memos removes the file")
    }

    private mutating func testMemoCipher() throws {
        let key = MemoCipher.makeKey()
        expectEqual(key.count, 32, "a 256-bit key")
        expect(key != MemoCipher.makeKey(), "every key is different")
        let cipher = MemoCipher(key: key)
        let plain = Data("秘密のメモ".utf8)
        let sealed = try cipher.seal(plain)
        expect(MemoCipher.isSealed(sealed) && !MemoCipher.isSealed(plain) && !MemoCipher.isSealed(Data()), "told apart by content")
        expect(sealed.range(of: plain) == nil, "the text is not in the file")
        expectEqual(try cipher.open(sealed), plain, "opened with the same key")
        let again = try cipher.seal(plain)
        expect(again != sealed, "sealing twice gives different bytes")
        expect((try? MemoCipher(key: MemoCipher.makeKey()).open(sealed)) == nil, "another key does not open it")
        for index in [0, sealed.count / 2, sealed.count - 1] {
            var changed = sealed
            changed[index] ^= 1
            // 先頭が変わったファイルは，暗号化したものとみなさない．
            expect((try? cipher.open(changed)) == nil || !MemoCipher.isSealed(changed), "a changed file is refused")
        }
        expect((try? cipher.open(sealed.dropLast(1))) == nil, "a cut file is refused")
        expect((try? cipher.open(sealed.prefix(30))) == nil, "a very short file is refused")
    }

    /// 鍵を読めないまま使い始めた後で，保存したメモを戻す．
    private mutating func testRestoringIntoUsedTabs() {
        guard let terminal = TerminalOwner(bundleID: TerminalBundleID.ghostty, pid: getpid()) else {
            expect(false, "this process has an identity")
            return
        }
        let memos = ["global", "ghostty:a", "ghostty:b"].map {
            SavedMemo(session: MemoSession(contextID: $0, label: $0, pages: [MemoPage(text: $0)]), terminal: terminal)
        }
        let restored = MemoArchiver.restoredMemos(
            from: memos, retention: .forever, now: Date(), occupied: ["global", "ghostty:a"], isRunning: { _ in true }
        )
        expectEqual(restored.map(\.session.pages[0].text), ["global", "ghostty:a", "ghostty:b"], "no memo is dropped")
        expectEqual(restored.map { MemoArchiver.isDetached($0.session.contextID) }, [true, true, false], "used tabs keep their memo")
        expectEqual(restored.map { $0.terminal == nil }, [true, true, false], "only the free tab keeps its terminal")
    }

    private mutating func testEncryptedFiles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = MemoArchiveFile(url: directory.appendingPathComponent("memos.json"))
        let historyFile = SendHistoryFile(url: directory.appendingPathComponent("history.jsonl"))
        let cipher = MemoCipher(key: MemoCipher.makeKey())
        let updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let memo = SavedMemo(
            session: MemoSession(contextID: "global", label: "x", pages: [MemoPage(text: "合言葉")], updatedAt: updatedAt), terminal: nil
        )
        let history = SendHistory([SentText(sentAt: updatedAt, contextID: "global", tabName: "x", text: "合言葉")])
        func isReadable(_ url: URL) -> Bool {
            (try? Data(contentsOf: url))?.range(of: Data("合言葉".utf8)) != nil
        }

        try file.save([memo], cipher: cipher)
        try historyFile.save(history, cipher: cipher)
        for url in [file.url, historyFile.url] {
            expect(MemoCipher.isSealedFile(at: url) && !isReadable(url), "\(url.lastPathComponent) is encrypted")
            expectEqual(permissions(of: url), 0o600, "and still private")
            let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
            expectEqual(values.isExcludedFromBackup, true, "and out of backups")
        }
        expectEqual(try file.load(cipher: cipher), [memo], "memos round-trip")
        expectEqual(try historyFile.load(cipher: cipher), history, "the history round-trips")

        let before = try [file.url, historyFile.url].map { try Data(contentsOf: $0) }
        for load in [{ _ = try file.load() }, { _ = try historyFile.load() }] {
            do {
                try load()
                expect(false, "loading without the key must fail")
            } catch {
                expectEqual(error as? MemoKeyError, .missing, "without the key")
            }
        }
        expectEqual(try [file.url, historyFile.url].map { try Data(contentsOf: $0) }, before, "the files are not touched")

        let other = MemoCipher(key: MemoCipher.makeKey())
        let historyContents = try historyFile.loadContents(cipher: other)
        expectEqual(historyContents.history, SendHistory(), "a history that cannot be opened is empty")
        expectEqual(try historyContents.setAsideURL.map { try Data(contentsOf: $0) }, before[1], "and is set aside as it is")
        expectEqual(try file.load(cipher: other), [], "memos that cannot be opened do not prevent startup")
        let corruptURL = file.corruptURLs[0]
        expectEqual(try Data(contentsOf: corruptURL), before[0], "and are set aside as they are")

        // 暗号化する前に退避した，壊れたファイル．
        try Data("{合言葉".utf8).write(to: corruptURL)
        try file.convertCorruptFiles(from: nil, to: cipher)
        expect(MemoCipher.isSealedFile(at: corruptURL) && !isReadable(corruptURL), "a damaged copy is encrypted too")
        try file.convertCorruptFiles(from: other, to: nil)
        expect(MemoCipher.isSealedFile(at: corruptURL), "it is kept if the key does not fit")
        try file.convertCorruptFiles(from: cipher, to: nil)
        expectEqual(try String(contentsOf: corruptURL, encoding: .utf8), "{合言葉", "and restored with the right key")
        try Data("{合言葉".utf8).write(to: file.url)
        expectEqual(try file.load(cipher: cipher), [], "a damaged plain file while encryption is on")
        expectEqual(file.corruptURLs.count, 2, "does not replace the earlier copy")
        expect(!file.corruptURLs.contains(where: isReadable), "and is set aside encrypted")

        try file.save([memo])
        expectEqual(try file.load(cipher: cipher), [memo], "a plain file can be read while encryption is on")
        expect(!MemoCipher.isSealedFile(at: directory.appendingPathComponent("none")), "a missing file is not encrypted")
    }

    /// 開けないファイルや，新しい版のファイルを，空の内容で上書きしない．
    private mutating func testUnreadableFiles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = MemoArchiveFile(url: directory.appendingPathComponent("memos.json"))
        let historyFile = SendHistoryFile(url: directory.appendingPathComponent("history.jsonl"))
        func expectFailure(_ expected: (UnreadableFileError) -> Bool, _ message: String, _ load: () throws -> Void) {
            do {
                try load()
                expect(false, message)
            } catch {
                expect((error as? UnreadableFileError).map(expected) == true, message)
            }
        }

        let newer = Data("{\"version\":2,\"items\":[]}".utf8)
        try newer.write(to: file.url)
        expectFailure({ $0 == .newerVersion(path: file.url.path) }, "a newer file stops loading") { _ = try file.load() }
        expectEqual(try Data(contentsOf: file.url), newer, "and is left alone")
        expectEqual(file.corruptURLs, [], "not treated as damaged")

        // フォルダに置き換えて，権限によらず開けない状態にする．
        for url in [file.url, historyFile.url] {
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
        func cannotOpen(_ error: UnreadableFileError) -> Bool {
            if case .cannotOpen = error { return true }
            return false
        }
        expectFailure(cannotOpen, "memos that cannot be read stop loading") { _ = try file.load() }
        expectFailure(cannotOpen, "a history that cannot be read stops loading") { _ = try historyFile.load() }
        expectEqual(file.corruptURLs + historyFile.corruptURLs, [], "nothing is moved")
    }

    private mutating func testPipedText() {
        let japanese = "ログ: 失敗しました\n次の行"
        expectEqual(PipedText(Data(japanese.utf8)).text, japanese, "UTF-8")
        expectEqual(PipedText(Data()).text, "", "no input")
        let encodings: [(String, String.Encoding, PipedText.Reading)] = [
            ("Shift_JIS", .shiftJIS, .guessedJapanese), ("EUC-JP", .japaneseEUC, .guessedJapanese), ("UTF-16", .utf16, .unicode),
        ]
        for (name, encoding, reading) in encodings {
            let piped = PipedText(japanese.data(using: encoding) ?? Data())
            expectEqual(piped.text, japanese, name)
            expectEqual(piped.reading, reading, "\(name) is read without loss")
            expectEqual(piped.notice == nil, reading == .unicode, "a guess is reported")
        }
        var broken = Data(japanese.utf8)
        broken.append(contentsOf: [0xFF, 0x0A])
        let piped = PipedText(broken)
        expectEqual(piped.text, japanese + "\u{FFFD}\n", "one broken byte does not drop the log")
        expectEqual(piped.reading, .replacedCharacters, "and is reported")
        expect(PipedText(Data("abc\u{1B}[31m".utf8)).text.hasPrefix("abc"), "ASCII")
        let latin = PipedText(Data([0x61, 0xE9, 0x20, 0x62]))
        expect(latin.text.hasPrefix("a") && latin.notice != nil, "other encodings are not dropped silently: \(latin)")
    }

    /// 利用者のキーチェーンには触れないよう，CI でだけ確かめる．
    private mutating func testKeychain() throws {
        guard ProcessInfo.processInfo.environment["QUICK_MEMO_TEST_KEYCHAIN"] == "1" else { return }
        let store = KeychainMemoKeyStore(service: "io.github.hr0101.quickmemo.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        expectEqual(try store.load(), nil, "no key at first")
        try store.delete()
        let key = MemoCipher.makeKey()
        try store.save(key)
        expectEqual(try store.load(), key, "the key is read back")
        expect((try? store.save(MemoCipher.makeKey())) == nil, "a key is never replaced")
        expectEqual(try store.load(), key, "the first key stays")
        try store.delete()
        expectEqual(try store.load(), nil, "deleted")
    }

    /// 書き込み中にアプリが落ちた状態から起動し直す．
    private mutating func testInterruptedSave() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = MemoArchiveFile(url: directory.appendingPathComponent("memos.json"))
        let memo = SavedMemo(
            session: MemoSession(contextID: "global", label: "x", pages: [MemoPage(text: "kept")]), terminal: nil
        )
        try file.save([memo])

        func leaveOrphans() throws {
            for name in [".quickmemo.ABC.tmp", ".memos.json.ABC.tmp"] {
                try Data("half-written".utf8).write(to: directory.appendingPathComponent(name))
            }
        }
        try leaveOrphans()
        try Data("mine".utf8).write(to: directory.appendingPathComponent("notes.tmp"))
        expectEqual(try file.load().map { $0.pages }, [["kept"]], "the last complete save survives a crash")
        expectEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)),
            ["memos.json", "notes.tmp"],
            "half-written copies are removed and other files are kept"
        )

        try leaveOrphans()
        try file.deleteAll()
        expectEqual(
            try FileManager.default.contentsOfDirectory(atPath: directory.path),
            ["notes.tmp"],
            "turning saving off also removes half-written copies"
        )

        let blocked = MemoArchiveFile(url: directory.appendingPathComponent("notes.tmp/memos.json"))
        do {
            try blocked.save([memo])
            expect(false, "saving under a file must fail")
        } catch {
            expect(true, "an unwritable location throws instead of crashing")
        }
    }

    private mutating func testExport() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let shared = root.appendingPathComponent("shared", isDirectory: true)
        try FileManager.default.createDirectory(
            at: shared, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755]
        )

        let exported = shared.appendingPathComponent("new/deep/memo.md")
        try PrivateFile.export("秘密\n", to: exported)
        expectEqual(try String(contentsOf: exported, encoding: .utf8), "秘密\n", "the exported text round-trips")
        expectEqual(permissions(of: exported), 0o600, "an exported memo is private")
        expectEqual(permissions(of: shared), 0o755, "an existing folder keeps its permissions")
        expectEqual(permissions(of: shared.appendingPathComponent("new")), 0o700, "a new folder is private")

        let target = shared.appendingPathComponent("target.md")
        try Data("old".utf8).write(to: target)
        chmod(target.path, 0o644)
        let link = shared.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try PrivateFile.export("new", to: link)
        expectEqual(try String(contentsOf: target, encoding: .utf8), "new", "exporting to a link updates its target")
        expectEqual(permissions(of: target), 0o600, "overwriting makes the file private")
        expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil, "the link is kept")

        let longName = String(repeating: "あ", count: 80) + ".md"
        try PrivateFile.export("x", to: shared.appendingPathComponent(longName))
        expect(
            FileManager.default.fileExists(atPath: shared.appendingPathComponent(longName).path),
            "a long file name does not break the temporary file"
        )
    }

    private static let utc = TimeZone(identifier: "UTC")!
    /// 2027-01-03（日）08:05:09 UTC．ISO 週番号では前年の第 53 週にあたる．
    private static let noteDate = Date(timeIntervalSince1970: 1_798_963_509)

    private mutating func testMomentDateFormat() throws {
        func format(_ value: String) throws -> String {
            try MomentDateFormat.string(from: Self.noteDate, format: value, timeZone: Self.utc)
        }
        expectEqual(try format("YYYY-MM-DD"), "2027-01-03", "the default daily note format")
        expectEqual(try format("YYYY/MM/YY-M-D"), "2027/01/27-1-3", "folders and short numbers")
        expectEqual(try format("GGGG-[W]WW"), "2026-W53", "ISO weeks use the ISO year")
        expectEqual(try format("YYYY年MM月DD日 HH:mm:ss"), "2027年01月03日 08:05:09", "non-ASCII text is kept")
        for unsupported in ["YYYY-MM-DD dddd", "MMM", "Do", "YYY", "[open YYYY"] {
            do {
                let result = try format(unsupported)
                expect(false, "\(unsupported) must be rejected but was \(result)")
            } catch {
                expectEqual(
                    error as? NoteArchiveError, .unsupportedDateFormat(unsupported), "\(unsupported) is rejected"
                )
            }
        }
    }

    private func noteSession(_ pages: [String], label: String = "proj") -> MemoSession {
        MemoSession(contextID: "ghostty:1", label: label, pages: pages.map { MemoPage(text: $0) })
    }

    private mutating func testNoteArchive() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
        func write(_ text: String, _ path: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        // 通常のフォルダ
        let archive = NoteArchive(folder: root, timeZone: Self.utc)
        let first = try archive.append(noteSession(["一\n"], label: "a\nb"), now: Self.noteDate)
        expectEqual(first.lastPathComponent, "2027-01-03.md", "a plain folder uses one file per day")
        expectEqual(try read(first), "## QuickMemo: a b (08:05)\n\n一\n", "a new note holds the memo")
        expectEqual(permissions(of: first), 0o600, "a new note is private")
        try archive.append(noteSession(["x", " \n", "z"]), now: Self.noteDate)
        expectEqual(
            try read(first),
            "## QuickMemo: a b (08:05)\n\n一\n\n## QuickMemo: proj (08:05)\n\n### Page 1\n\nx\n\n### Page 3\n\nz\n",
            "later memos are appended and blank pages are skipped"
        )

        // /private の有無で表記が変わる場所
        let privateRoot = URL(fileURLWithPath: "/private/tmp/quickmemo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: privateRoot, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: privateRoot) }
        try NoteArchive(folder: privateRoot, timeZone: Self.utc).append(noteSession(["x"]), now: Self.noteDate)

        // Obsidian の Vault
        try write(#"{"folder":"Daily","format":"YYYY/YYYY-MM-DD","template":"T/daily"}"#, ".obsidian/daily-notes.json")
        try write("# {{title}}\n{{date}} {{date:YYYY[年]}} {{time}}", "T/daily.md")
        let daily = try archive.append(noteSession(["x"]), now: Self.noteDate)
        expect(daily.path.hasSuffix("/Daily/2027/2027-01-03.md"), "the vault's daily note settings are used")
        expectEqual(
            try read(daily),
            "# 2027-01-03\n2027-01-03 2027年 08:05\n\n## QuickMemo: proj (08:05)\n\nx\n",
            "a new daily note starts with the template"
        )

        chmod(daily.path, 0o644)
        try Data("existing".utf8).write(to: daily)
        try archive.append(noteSession(["y"]), now: Self.noteDate)
        expectEqual(
            try read(daily), "existing\n\n## QuickMemo: proj (08:05)\n\ny\n", "an existing note is kept without the template"
        )
        expectEqual(permissions(of: daily), 0o644, "an existing note keeps its permissions")
    }

    private mutating func testNoteArchiveFailures() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = root.appendingPathComponent("vault", isDirectory: true)
        let settings = vault.appendingPathComponent(".obsidian/daily-notes.json")
        try FileManager.default.createDirectory(
            at: settings.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let archive = NoteArchive(folder: vault, timeZone: Self.utc)
        let note = vault.appendingPathComponent("2027-01-03.md")
        let memo = noteSession(["x"])

        func failure(_ session: MemoSession, _ target: NoteArchive) -> NoteArchiveError? {
            do {
                try target.append(session, now: Self.noteDate)
                return nil
            } catch {
                return error as? NoteArchiveError
            }
        }

        expectEqual(failure(noteSession([" \n"]), archive), .emptyMemo, "a blank memo is not appended")
        let missing = root.appendingPathComponent("unmounted")
        expectEqual(
            failure(memo, NoteArchive(folder: missing)), .folderMissing(missing.path), "a missing folder is not recreated"
        )
        expect(!FileManager.default.fileExists(atPath: missing.path), "the missing folder stays missing")

        try Data(#"{"folder":"../outside"}"#.utf8).write(to: settings)
        if case .outsideVault? = failure(memo, archive) {
            expect(true, "a daily note outside the vault is rejected")
        } else {
            expect(false, "a daily note outside the vault must be rejected")
        }

        try Data(#"{"template":"t"}"#.utf8).write(to: settings)
        for template in ["<% tp.date.now() %>", "{{unknown}}", "{{date:dddd}}"] {
            try Data(template.utf8).write(to: vault.appendingPathComponent("t.md"))
            expectEqual(failure(memo, archive), .unsupportedTemplate("t"), "\(template) is not written half-applied")
        }
        expect(!FileManager.default.fileExists(atPath: note.path), "a rejected template leaves no note behind")

        try Data("{broken".utf8).write(to: settings)
        if case .unreadableSettings? = failure(memo, archive) {
            expect(true, "broken settings are rejected")
        } else {
            expect(false, "broken settings must not fall back to another note")
        }

        try Data(#"{"template":"no-such-template"}"#.utf8).write(to: settings)
        expectEqual(failure(memo, archive), nil, "a missing template starts from an empty note")
        unlink(note.path)
        try FileManager.default.createSymbolicLink(at: note, withDestinationURL: root.appendingPathComponent("gone"))
        expect(failure(memo, archive) != nil, "a dangling link is not followed")
        unlink(note.path)
        try FileManager.default.createDirectory(at: note, withIntermediateDirectories: false)
        expect(failure(memo, archive) != nil, "a folder in place of the note is an error")
        try FileManager.default.removeItem(at: note)
        mkfifo(note.path, 0o600)
        expectEqual(failure(memo, archive), .notAFile(note.path), "a pipe in place of the note does not hang")
        unlink(note.path)

        try Data("locked".utf8).write(to: note)
        chmod(note.path, 0o400)
        expectEqual(failure(memo, archive), .writeFailed(note.path, EACCES), "a read-only note is an error")
        expectEqual(try String(contentsOf: note, encoding: .utf8), "locked", "a failed append leaves the note unchanged")
    }

    private mutating func testClosedTabDetector() {
        var detector = ClosedTabDetector()
        var ttysInUse: Set<String> = ["ta1", "ta2"]
        func closed(_ open: [String: Set<String>]) -> [String] {
            detector.closedTabs(among: ["a", "b", "c"], open: open, isInUse: ttysInUse.contains)
        }
        let listed: [String: Set<String>] = ["a": ["ta1", "ta2"], "c": [""]]

        expectEqual(closed(listed), [], "tabs are not closed on first sight")
        for _ in 0..<3 {
            expectEqual(closed([:]), [], "a hidden or minimized tab whose shell is alive is still open")
        }
        ttysInUse = ["ta2"]
        expectEqual(closed([:]), [], "a split tab stays open while any of its shells is alive")
        ttysInUse = []
        expectEqual(closed([:]), [], "one check is not enough")
        expectEqual(closed(listed), [], "a tab that comes back is still open")
        expectEqual(closed([:]), [], "the count restarts after it comes back")
        expectEqual(closed([:]), ["a"], "closed; unlisted tabs and tabs without a known TTY never are")
        expectEqual(closed([:]), ["a"], "a failed append is retried")
        detector.forget("a")
        expectEqual(closed([:]), [], "a forgotten tab is not reported again")

        expectEqual(
            ClosedTabDetector.groupTabs(["1", "x", "1", "y", "2", "z"]) { "g:" + $0 },
            ["g:1": ["x", "y"], "g:2": ["z"]], "split panes are grouped by tab"
        )
        expectEqual(ClosedTabDetector.groupTabs(["1"]) { $0 }, nil, "an incomplete list is rejected")
    }

    private mutating func testContextFallback() {
        func detect(_ program: String, tty: String?) -> TerminalContextHint {
            TerminalEnvironmentDetector.detect(environment: ["TERM_PROGRAM": program], ttyPath: tty, label: nil)
        }
        for (program, fallback) in [
            ("ghostty", "ghostty:default"), ("iTerm.app", "iterm2:default"), ("WezTerm", "wezterm:default"),
        ] {
            let known = detect(program, tty: "/dev/ttys001")
            expectEqual(known.explicitContextID, nil, "\(program) without a tab ID is not guessed")
            expectEqual(known.fallbackContextID, "tty:/dev/ttys001", "\(program) falls back to the TTY")
            expectEqual(detect(program, tty: nil).fallbackContextID, fallback, "\(program) falls back to a default memo")
        }
        expectEqual(detect("unknown", tty: nil).explicitContextID, "global", "an unknown terminal uses the shared memo")
    }

    private mutating func testResetSession() {
        var store = MemoSessionStore()
        store.updateSession(
            MemoSession(
                contextID: "a", label: "l", pages: [MemoPage(text: "1"), MemoPage(text: "2")], activePageIndex: 1,
                isPinnedOnTop: false, isOpen: true, colorTag: .blue, isExcludedFromSaving: true
            )
        )
        store.resetSession("a")
        let session = store.session(for: "a")
        expectEqual(session?.pages.map(\.text), [""], "a finished memo starts over with one empty page")
        expectEqual(session?.isOpen, false, "a finished memo is closed")
        expectEqual(session?.isExcludedFromSaving, true, "a finished memo keeps its do-not-save setting")
        expectEqual(session?.colorTag, .blue, "a finished memo keeps its color")
        expectEqual(session?.isPinnedOnTop, false, "a finished memo keeps its pin setting")
        store.applyText("secret", replace: false, for: "a")
        expectEqual(store.session(for: "a")?.isSavable, false, "text added after Done is still not saved")
    }

    private mutating func testTTYUsage() throws {
        var controller: Int32 = -1
        var terminal: Int32 = -1
        var name = [CChar](repeating: 0, count: 128)
        guard openpty(&controller, &terminal, &name, nil, nil) == 0 else {
            expect(false, "openpty failed")
            return
        }
        let path = String(cString: name)
        expectEqual(TTYUsage.isInUse(path), false, "a terminal without processes is free")
        close(terminal)
        close(controller)
        expectEqual(TTYUsage.isInUse("/dev/ttys-missing"), false, "a missing terminal is free")
        expectEqual(TTYUsage.isInUse("/etc/hosts"), true, "a path that is not a terminal is never treated as free")
    }

    /// 端末の前面で動いているプログラムの作業フォルダを，実際の端末で調べる．
    private mutating func testForegroundFolder() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("作業 フォルダ", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        expectEqual(TTYFolder.lookup(ttyPath: "/dev/ttys-missing"), .unknown, "a missing terminal has no folder")
        expectEqual(TTYFolder.lookup(ttyPath: "/etc/hosts"), .unknown, "nor has a path that is not a terminal")

        // script コマンドは，新しい端末を作って，その中でプログラムを動かす．
        let nameFile = root.appendingPathComponent("tty")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = ["-q", "/dev/null", "/bin/sh", "-c", "tty > '\(nameFile.path)'; exec sleep 20"]
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        defer {
            process.terminate()
            process.waitUntilExit()
        }
        var found = TTYFolder.unknown
        for _ in 0..<100 where found == .unknown {
            usleep(20_000)
            let path = (try? String(contentsOf: nameFile, encoding: .utf8))?.trimmingCharacters(in: .newlines)
            found = path.map(TTYFolder.lookup(ttyPath:)) ?? .unknown
        }
        let expected = realpath(folder.path, nil).map { pointer in
            defer { free(pointer) }
            return String(cString: pointer)
        }
        expectEqual(found, .folder(expected ?? ""), "the folder of the program running in the terminal")
        expectEqual(TTYFolder.classify(program: "ssh", folder: "/a"), .remote, "an SSH session is somewhere else")
        expectEqual(TTYFolder.classify(program: "tmux", folder: "/a"), .multiplexer, "tmux hides the terminal inside")
        expectEqual(TTYFolder.classify(program: "zsh", folder: nil), .unknown, "the folder could not be read")
    }

    private mutating func testWorkingFolders() {
        var asked: [String] = []
        var results: [String: TTYFolder] = [:]
        func folder(_ folders: inout WorkingFolders, _ contextID: String) -> String? {
            asked = []
            return folders.folder(for: contextID) { ttyPath in
                asked.append(ttyPath)
                return results[ttyPath] ?? .unknown
            }
        }

        var folders = WorkingFolders()
        expectEqual(folder(&folders, "ghostty:a"), nil, "an unknown tab has no folder")
        folders.recordMemo("ghostty:a", ttyPath: "/dev/ttys001", folder: "/start")
        expectEqual(folder(&folders, "ghostty:a"), "/start", "the folder where !m was run")
        results["/dev/ttys001"] = .folder("/moved")
        expectEqual(folder(&folders, "ghostty:a"), "/moved", "cd is followed")
        results["/dev/ttys001"] = .unknown
        expectEqual(folder(&folders, "ghostty:a"), "/moved", "the last known folder is kept after the tab closes")
        expectEqual(folders.lastFolder(for: "ghostty:a"), "/moved", "without asking the terminal")
        results["/dev/ttys001"] = .remote
        expectEqual(folder(&folders, "ghostty:a"), nil, "a local folder is not used for an SSH session")
        expectEqual(folders.lastFolder(for: "ghostty:a"), nil, "even after the tab closes")

        folders.observe("ghostty:a", ttyPath: "/dev/ttys002")
        results = ["/dev/ttys002": .multiplexer, "/dev/ttys001": .folder("/pane")]
        expectEqual(folder(&folders, "ghostty:a"), "/pane", "inside tmux, the pane that ran !m is used")
        expectEqual(asked, ["/dev/ttys002", "/dev/ttys001"], "the tab itself comes first")
        folders.observe("ghostty:a", ttyPath: "")
        folders.observe("ghostty:a", ttyPath: nil)
        _ = folder(&folders, "ghostty:a")
        expectEqual(asked.first, "/dev/ttys002", "a missing name does not erase what is known")

        // 端末の名前は，閉じた後に別のタブで使われる．
        folders.observe("ghostty:b", ttyPath: "/dev/ttys001")
        expectEqual(folder(&folders, "ghostty:a"), "/pane", "another tab's terminal is not asked")
        expectEqual(asked, ["/dev/ttys002"], "the reused name was released")
        expectEqual(folder(&folders, "ghostty:b"), "/pane", "and belongs to the new tab")

        results["/dev/ttys009"] = .folder("/apple")
        expectEqual(folder(&folders, "tty:/dev/ttys009"), "/apple", "Terminal.app's ID is the terminal")
        for shared in [TerminalContextID.warp, TerminalContextID.global, "saved:a"] {
            folders.recordMemo(shared, ttyPath: "/dev/ttys009", folder: "/apple")
            expectEqual(folder(&folders, shared), nil, "\(shared) is shared between tabs")
        }
    }

    private mutating func testFileReference() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let base = root.appendingPathComponent("repo", isDirectory: true)
        let sibling = root.appendingPathComponent("repo-2", isDirectory: true)
        for folder in [base.appendingPathComponent("src/My Views"), sibling] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let names = ["src/a.swift", "src/My Views/b c.swift", "日本語.md", "it's \"x\".txt", "line\nbreak", "$HOME `x`.txt"]
        for file in names.map(base.appendingPathComponent) + [sibling.appendingPathComponent("c d.txt")] {
            try Data().write(to: file)
        }
        func text(_ name: String, in folder: URL? = nil) -> String {
            FileReference.text(for: base.appendingPathComponent(name).path, in: (folder ?? base).path)
        }
        expectEqual(text("src/a.swift"), "@src/a.swift", "a file in the folder")
        expectEqual(text("src/My Views/b c.swift"), "@\"src/My Views/b c.swift\"", "spaces need quotes")
        expectEqual(text("日本語.md"), "@日本語.md", "Japanese names stay readable")
        expectEqual(text("src"), "@src/", "a folder ends with a slash")
        expectEqual(text(""), "@./", "the folder itself")
        expectEqual(text("src/a.swift", in: base.appendingPathComponent("src/My Views")), base.path + "/src/a.swift", "a parent folder is outside")
        expectEqual(
            FileReference.text(for: sibling.appendingPathComponent("c d.txt").path, in: base.path),
            sibling.path + "/c\\ d.txt", "a folder with a similar name is outside, and the path is escaped"
        )
        expectEqual(FileReference.text(for: "/a b/c", in: nil), "/a\\ b/c", "without a folder, an absolute path")
        expectEqual(text("it's \"x\".txt"), base.path + "/it\\'s\\ \\\"x\\\".txt", "a quote cannot be written after @")
        expectEqual(text("line\nbreak"), "$'" + base.path + "/line\\x0abreak'", "a line break never submits the prompt")

        // エスケープした文字を，実際のシェルで元に戻す．
        for path in ["/a/$HOME `x` (1) & ; | <>*?[]{}!#~\\ \"'.txt", "/tab\tline\nquote'\\end", "/日本語 フォルダ/é"] {
            let output = ProcessRunner.run(
                executablePath: "/bin/zsh", arguments: ["-f", "-c", "printf %s " + FileReference.shellEscaped(path)], timeout: 5
            )
            expectEqual(output.flatMap { String(data: $0.standardOutput, encoding: .utf8) }, path, "the shell reads the same path")
        }

        // `/tmp` は `/private/tmp` へのリンク．
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: base)
        expectEqual(FileReference.text(for: link.path + "/src/a.swift", in: base.path), "@src/a.swift", "links to the folder are followed")
        expectEqual(text("src/a.swift", in: link), "@src/a.swift", "in both directions")
        try FileManager.default.createSymbolicLink(
            at: base.appendingPathComponent("shared"), withDestinationURL: sibling
        )
        expectEqual(text("shared"), "@shared/", "a link placed in the folder is written as it is seen")

        func pasted(_ path: String) -> String? { FileReference.mention(forPastedPath: path, in: base.path) }
        expectEqual(pasted(base.path + "/src/a.swift\n"), "@src/a.swift", "a copied path")
        expectEqual(pasted("'\(base.path)/src/My Views/b c.swift'"), "@\"src/My Views/b c.swift\"", "a path quoted by Finder")
        for other in [sibling.path + "/c d.txt", base.path + "/missing", "src/a.swift", "", "'", "/usr と書く", base.path + "/src/a.swift\n/x"] {
            expectEqual(pasted(other), nil, "left as it is: \(other)")
        }

        func inserted(_ before: String) -> String {
            let (text, range) = parseSelection(before)
            let insertion = FileReference.insertion(of: ["@a", "@b"], in: text, at: range)
            return (text as NSString).replacingCharacters(in: range, with: insertion)
        }
        expectEqual(inserted("‹›"), "@a @b ", "an empty memo")
        expectEqual(inserted("見て‹›ください"), "見て @a @b ください", "separated from the text on both sides")
        expectEqual(inserted("見て ‹›\n次"), "見て @a @b\n次", "no extra spaces")
        expectEqual(inserted("x ‹old› y"), "x @a @b y", "the selection is replaced")
    }

    private mutating func testPastedImages() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PastedImageStore(directory: root.appendingPathComponent("QuickMemo", isDirectory: true))
        let now = Date()
        let first = try store.save(Data([1]), now: now)
        let second = try store.save(Data([2]), now: now)
        expectEqual(try Data(contentsOf: first), Data([1]), "the image is written")
        expectEqual(try Data(contentsOf: second), Data([2]), "two images in one second do not overwrite each other")
        expectEqual(first.pathExtension, "png", "AI CLIs recognize images by extension")
        expectEqual(permissions(of: first), 0o600, "only the user can read the image")
        expectEqual(permissions(of: store.directory), 0o700, "nor can others list the folder")

        let other = store.directory.appendingPathComponent("other.txt")
        try Data().write(to: other)
        let expired = now.addingTimeInterval(-PastedImageStore.lifetime - 1)
        for file in [first, other] {
            try FileManager.default.setAttributes([.modificationDate: expired], ofItemAtPath: file.path)
        }
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: second.path)
        store.removeExpired(now: now)
        expectEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: store.directory.path)), [second.lastPathComponent, "other.txt"],
            "only expired images are removed"
        )

        // 画面の写真のサムネールをドラッグしたときのファイルは，すぐに消される．
        let shortLived = root.appendingPathComponent("TemporaryItems/x/画面 1.jpg")
        try FileManager.default.createDirectory(at: shortLived.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([3]).write(to: shortLived)
        let kept = try store.keepingShortLivedFile(shortLived, now: now)
        expectEqual(kept.deletingLastPathComponent().path, store.directory.path, "it is copied")
        expectEqual(try Data(contentsOf: kept), Data([3]), "with its contents")
        expectEqual(kept.pathExtension, "jpg", "and its extension")
        expectEqual(try store.keepingShortLivedFile(other, now: now), other, "other files stay where they are")
    }

    private mutating func testGitLocation() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ text: String, _ path: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        func location(_ path: String) -> GitLocation? { GitLocation(folder: root.appendingPathComponent(path).path) }
        func expected(_ path: String, _ name: String, worktree: String? = nil, branch: String? = nil) -> GitLocation {
            GitLocation(root: root.appendingPathComponent(path).path, repositoryName: name, worktreeName: worktree, branch: branch)
        }

        try write("ref: refs/heads/feat/x\n", "src/api/.git/HEAD")
        try write("", "src/api/a/b.txt")
        expectEqual(location("src/api/a"), expected("src/api", "api", branch: "feat/x"), "a folder in a repository")
        expectEqual(location("src"), nil, "outside")
        try write("0123456789\n", "src/api/.git/HEAD")
        expectEqual(location("src/api"), expected("src/api", "api"), "a detached commit has no branch")
        try write("ref: refs/heads/.invalid\n", "src/api/.git/HEAD")
        expectEqual(location("src/api")?.branch, nil, "the placeholder of the new format is not a branch")

        for (common, name) in [("src/api/.git", "api"), ("bare/web/.bare", "web"), ("bare/tool.git", "tool"), ("bare/plain", "plain")] {
            let data = "\(common)/worktrees/w"
            try write("gitdir: \(root.appendingPathComponent(data).path)\n", "work/login/.git")
            try write("../..\n", "\(data)/commondir")
            try write("ref: refs/heads/login\n", "\(data)/HEAD")
            expectEqual(
                location("work/login"), expected("work/login", name, worktree: "login", branch: "login"), "a worktree of \(common)"
            )
        }
        try write("gitdir: ../../src/api/.git/modules/lib\n", "work/lib/.git")
        try write("ref: refs/heads/main\n", "src/api/.git/modules/lib/HEAD")
        expectEqual(location("work/lib"), expected("work/lib", "lib", branch: "main"), "a submodule is a repository of its own")
        expect(location("work/lib")?.commonDirectory.hasSuffix("/src/api/.git/modules/lib") == true, "with its own data")

        // 実際の Git が作る内容でも確かめる．
        guard let git = GitReader.installedPath() else { return }
        let environment = ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null"]
        for arguments in [
            ["init", "-q", "-b", "main", "real"],
            ["-C", "real", "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "x"],
            ["-C", "real", "worktree", "add", "-q", "-b", "feat/日本語", "../real-login"],
        ] {
            let output = ProcessRunner.run(
                executablePath: git, arguments: ["-C", root.path] + arguments, extraEnvironment: environment, timeout: 10
            )
            expect(output?.succeeded == true, arguments.joined(separator: " "))
        }
        expectEqual(location("real"), expected("real", "real", branch: "main"), "written by Git")
        expectEqual(
            location("real-login"), expected("real-login", "real", worktree: "real-login", branch: "feat/日本語"), "and its worktree"
        )
        expectEqual(
            location("real-login")?.commonDirectory, location("real")?.commonDirectory, "a worktree shares the data of the repository"
        )
        expect(location("real")?.commonDirectory != location("src/api")?.commonDirectory, "another repository does not")
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("real"))
        expectEqual(location("link")?.commonDirectory, location("real")?.commonDirectory, "a link to the folder is the same one")
    }

    private mutating func testProjectNotes() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
        func archive(_ destination: NoteDestination, metadata: Bool = false) -> NoteArchive {
            NoteArchive(folder: root, destination: destination, addsMetadata: metadata, timeZone: Self.utc)
        }
        let main = GitLocation(root: "/src/api", repositoryName: "api", branch: "main")
        let login = GitLocation(root: "/work/login", repositoryName: "api", worktreeName: "login", branch: "feat/`x`")

        let first = try archive(.repository).append(noteSession(["一"]), at: main, now: Self.noteDate)
        expectEqual(first.path, root.path + "/QuickMemo/api.md", "a note named after the repository")
        expectEqual(try read(first), "## QuickMemo: proj (2027-01-03 08:05)\n\n一\n", "the heading has the date")
        try archive(.repository, metadata: true).append(noteSession(["二"]), at: login, now: Self.noteDate)
        expectEqual(
            try read(first),
            "## QuickMemo: proj (2027-01-03 08:05)\n\n一\n\n## QuickMemo: proj (2027-01-03 08:05)\n\n"
                + "#quickmemo/api · `feat/'x'`\n\n二\n",
            "its worktrees share the note, and an existing note gets no properties"
        )

        let second = try archive(.worktree, metadata: true).append(noteSession(["三"]), at: login, now: Self.noteDate)
        expectEqual(second.lastPathComponent, "api - login.md", "a note for the worktree")
        expectEqual(
            try read(second),
            "---\nrepository: \"api\"\nworktree: \"login\"\ncreated: 2027-01-03\ntags:\n  - \"quickmemo/api\"\n---\n\n"
                + "## QuickMemo: proj (2027-01-03 08:05)\n\n#quickmemo/api · `feat/'x'`\n\n三\n",
            "a new note starts with properties"
        )
        expectEqual(try archive(.worktree).note(at: main), first, "the original folder uses the repository's note")

        for destination in NoteDestination.allCases {
            let daily = try archive(destination, metadata: true).append(noteSession(["四"]), now: Self.noteDate)
            expectEqual(daily.path, root.path + "/2027-01-03.md", "outside Git, one note per day (\(destination))")
        }
        let daily = root.appendingPathComponent("2027-01-03.md")
        expect((try? read(daily))?.hasPrefix("## QuickMemo: proj (08:05)\n\n#quickmemo\n\n四\n") == true, "without properties")
        try archive(.daily, metadata: true).append(noteSession(["五"]), at: main, now: Self.noteDate)
        expect((try? read(daily))?.hasSuffix("#quickmemo/api · `main`\n\n五\n") == true, "a daily note says which repository")

        // ファイル名，タグ，プロパティに使えない文字
        for (name, file, tag) in [
            ("a/b: #1 [x]", "a-b- -1 -x-", "a-b---1--x-"), ("..", "repository", "--"), ("日本語 アプリ", "日本語 アプリ", "日本語-アプリ"),
            (String(repeating: "長", count: 200), String(repeating: "長", count: 80), String(repeating: "長", count: 200)),
        ] {
            let location = GitLocation(root: "/x", repositoryName: name)
            let note = try archive(.repository, metadata: true).append(noteSession(["x"]), at: location, now: Self.noteDate)
            expectEqual(note.path, root.path + "/QuickMemo/\(file).md", "the file name for \(name.prefix(20))")
            expect((try? read(note))?.contains("#quickmemo/\(tag)\n") == true, "the tag for \(name.prefix(20))")
        }
        let odd = GitLocation(root: "/x", repositoryName: "q\"\\\n---: x")
        let note = try archive(.repository, metadata: true).append(noteSession(["x"]), at: odd, now: Self.noteDate)
        let text = try read(note)
        expect(text.contains("repository: \"q\\\"\\\\ ---: x\"\n"), "properties are quoted: \(text.prefix(60))")
    }

    private mutating func testNoteLink() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let note = root.appendingPathComponent("a/日 & #1?.md")
        expectEqual(NoteArchive.link(to: note), note, "a note outside a vault is opened as a file")
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
        let link = NoteArchive.link(to: note)
        expect(link.absoluteString.hasPrefix("obsidian://open?path=%2F"), "a note in a vault opens in Obsidian")
        expect(link.absoluteString.hasSuffix("%2Fa%2F%E6%97%A5%20%26%20%231%3F.md"), "with every symbol encoded: \(link)")
        let path = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        expectEqual(path, note.path, "and the same path when decoded")
    }

    private mutating func testGitStateChanges() {
        let sent = GitState(root: "/src/api", branch: "feat/auth", commit: "a1b2c3d", changedFileCount: 2)
        func changes(_ edit: (inout GitState) -> Void) -> String? {
            var now = sent
            edit(&now)
            return now.changes(since: sent)
        }
        func line(_ sent: String, _ now: String) -> String {
            L10n.tr(ja: "送信時: \(sent) → 現在: \(now)", en: "At send: \(sent) → Now: \(now)")
        }
        func files(_ count: String) -> String {
            L10n.tr(ja: "変更 \(count) 件", en: "\(count) file\(count.dropFirst() == "1" ? "" : "s")")
        }
        let head = "feat/auth @ a1b2c3d"
        expectEqual(changes { _ in }, nil, "nothing is shown without a change")
        expectEqual(changes { $0.commit = "a1b2c3d4" }, nil, "a longer short ID is the same commit")
        expectEqual(changes { $0.changedFileCount = 6 }, line(head, files("+4")), "more changed files")
        expectEqual(changes { $0.changedFileCount = 0 }, line(head, files("-2")), "fewer changed files")
        expectEqual(changes { $0.changedFileCount = nil }, nil, "an unknown count is not a change")
        expectEqual(changes { $0.commit = "d4e5f6a"; $0.changedFileCount = 0 }, line(head, "d4e5f6a, " + files("-2")), "committed")
        expectEqual(changes { $0.branch = "main" }, line(head, "main @ a1b2c3d"), "another branch at the same commit")
        expectEqual(changes { $0.branch = nil; $0.commit = "d4e5f6a" }, line(head, "d4e5f6a"), "a detached commit")
        expectEqual(
            changes { $0 = GitState(root: "/src/web", branch: "main", commit: "0000000", changedFileCount: 9) },
            line(head, "web: main @ 0000000"), "another repository, without comparing the counts"
        )
        let unborn = GitState(root: "/src/new", branch: "main", changedFileCount: 1)
        var committed = unborn
        committed.commit = "1111111"
        committed.changedFileCount = 0
        expectEqual(committed.changes(since: unborn), line("main", "1111111, " + files("-1")), "the first commit")
    }

    private mutating func testProtectedFolders() {
        let folders = ProtectedFolders(home: "/Users/a")
        for path in ["/Users/a/Documents", "/Users/a/documents/x", "/Users/a/Library/Mobile Documents/x", "/Volumes/usb/x"] {
            expect(folders.contain(path), "\(path) may need permission")
        }
        for path in ["/Users/a", "/Users/a/Projects/Documents", "/Users/a/DocumentsOld", "/Users/b/x", "/"] {
            expect(!folders.contain(path), "\(path) does not")
        }
        expect(folders.areInside("/Users/a") && folders.areInside("/"), "the home folder contains them")
        expect(!folders.areInside("/Users/a/Projects"), "a project does not")
    }

    private mutating func testGitStateReading() throws {
        guard let git = GitReader.installedPath() else { return }
        let base = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        let config = base.appendingPathComponent("gitconfig")
        try Data("[user]\n\tname = t\n\temail = t@example.com\n".utf8).write(to: config)
        let environment = ["GIT_CONFIG_GLOBAL": config.path, "GIT_CONFIG_SYSTEM": "/dev/null"]
        func run(_ arguments: String...) {
            let output = ProcessRunner.run(
                executablePath: git, arguments: ["-C", root.path] + arguments, extraEnvironment: environment, timeout: 10
            )
            expect(output?.succeeded == true, arguments.joined(separator: " "))
        }
        func write(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
        let reader = GitReader(extraEnvironment: environment)
        let none = ProtectedFolders(home: "/nonexistent")
        func state(_ folder: URL? = nil, _ protected: ProtectedFolders? = nil) -> GitState? {
            reader.state(in: (folder ?? root).path, protected: protected ?? none)
        }

        expectEqual(state(), nil, "outside Git")
        run("init", "-q", "-b", "main")
        try write("a.txt", "a")
        expectEqual(state(), GitState(root: root.path, branch: "main", changedFileCount: 1), "before the first commit")
        run("add", ".")
        run("commit", "-q", "-m", "x")
        try write("a.txt", "b")
        try write("改行\nのある名前.txt", "b")
        let changed = state(root.appendingPathComponent("sub"))
        expectEqual(changed?.changedFileCount, 2, "every change is counted, from a subfolder too")
        expect(changed?.branch == "main" && (changed?.commit?.count ?? 0) >= 7, "with the branch and commit")

        // リポジトリの設定にあるフィルターは，利用者が操作していないのに動かさない．
        let marker = base.appendingPathComponent("ran")
        try write(".gitattributes", "*.txt filter=probe\n")
        run("config", "filter.probe.clean", "touch '\(marker.path)'; cat")
        let filtered = state()
        expect(filtered?.branch == "main" && filtered?.changedFileCount == nil, "the count is skipped with a repository filter")
        expect(!FileManager.default.fileExists(atPath: marker.path), "and the filter does not run")
        run("config", "--unset", "filter.probe.clean")
        run("config", "extensions.worktreeConfig", "true")
        run("config", "--worktree", "filter.probe.process", "touch '\(marker.path)'")
        expectEqual(state()?.changedFileCount, nil, "nor one for a single worktree")
        run("config", "--worktree", "--unset", "filter.probe.process")
        let included = base.appendingPathComponent("included")
        try Data("[filter \"probe\"]\n\tclean = touch '\(marker.path)'; cat\n".utf8).write(to: included)
        run("config", "include.path", included.path)
        expectEqual(state()?.changedFileCount, nil, "nor one in an included file")
        expect(!FileManager.default.fileExists(atPath: marker.path), "none of them ran")
        run("config", "--unset", "include.path")
        run("config", "--global", "filter.probe.clean", "cat")
        expectEqual(state()?.changedFileCount, 3, "a filter in the user's own settings is allowed")

        // macOS の許可が必要になりうるフォルダ
        let home = base.appendingPathComponent("home")
        let documents = home.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let protected = ProtectedFolders(home: home.path)
        run("worktree", "add", "-q", "-b", "w", documents.appendingPathComponent("w").path)
        expectEqual(state(documents.appendingPathComponent("w"), protected), nil, "a protected folder is not read")
        run("init", "-q", "-b", "main", documents.appendingPathComponent("main").path)
        try FileManager.default.createDirectory(at: base.appendingPathComponent("linked"), withIntermediateDirectories: true)
        try Data("gitdir: \(documents.path)/main/.git\n".utf8).write(to: base.appendingPathComponent("linked/.git"))
        expectEqual(state(base.appendingPathComponent("linked"), protected), nil, "nor when only the Git data is there")
        run("init", "-q", "-b", "main", home.path)
        expectEqual(state(home, protected), GitState(root: home.path, branch: "main"), "a home folder under Git is not searched")
        let plain = documents.appendingPathComponent("plain")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        expect(state(plain)?.root == home.path, "a folder of the home repository")
        expectEqual(state(plain, protected), nil, "is not read inside a protected folder")
        expectEqual(state(documents, protected), nil, "nor is the protected folder itself")
    }

    private mutating func testSentStateInMemo() {
        let state = GitState(root: "/src/api", branch: "main", commit: "a1b2c3d", changedFileCount: 1)
        let updatedAt = Date(timeIntervalSince1970: 1)
        var store = MemoSessionStore()
        store.updateSession(MemoSession(contextID: "ghostty:a", pages: [MemoPage(text: "x")], updatedAt: updatedAt))
        store.setSentState(state, for: "ghostty:a")
        store.setSentState(state, for: "ghostty:none")
        expect(store.session(for: "ghostty:a")?.sentState == state, "kept with the memo of the tab")
        expectEqual(store.session(for: "ghostty:a")?.updatedAt, updatedAt, "without changing its date")
        expect(store.session(for: "ghostty:none") == nil, "no memo is created")

        if let session = store.session(for: "ghostty:a") {
            let saved = SavedMemo(session: session, terminal: nil)
            expect(saved.makeSession(contextID: "ghostty:a").sentState == state, "saved with the memo")
            expect(saved.makeSession(contextID: "saved:1").sentState == nil, "but not for a memo without a tab")
        }
        var copy = store
        copy.resetSession("ghostty:a")
        expect(copy.session(for: "ghostty:a")?.sentState == nil, "a finished memo starts over")
        copy = store
        copy.removeSentStates()
        expect(copy.session(for: "ghostty:a")?.sentState == nil, "removed when turned off")
        let detached = store.detachSession("ghostty:a")
        expect(detached.flatMap { store.session(for: $0) }?.sentState == nil, "dropped when the tab closes")
    }

    private mutating func testQueryOptions() throws {
        let context = TerminalContextHint(terminalKind: .other, explicitContextID: "tty:/dev/ttys001")
        func parse(_ arguments: String...) throws -> CLIAction {
            try CLIParser.parse(arguments: arguments, context: context, now: Self.noteDate)
        }
        func query(
            _ command: MemoCommand, text: String? = nil, show: Bool? = nil, page: Int? = nil, since: Date? = nil, tab: String? = nil
        ) -> IPCRequest {
            IPCRequest(
                command: command, text: text, focus: false, show: show, pageIndex: page, updatedSince: since, isQuery: true,
                tabID: tab, context: context
            )
        }
        expectEqual(try parse("--list", "--json"), .query(query(.list), format: .json), "--list --json")
        expectEqual(try parse("--status"), .query(query(.print, show: false), format: .statusLine), "--status")
        expectEqual(
            try parse("--json", "--status", "--tab", "active"), .query(query(.print, show: false, tab: "active"), format: .json),
            "--status --json for another tab"
        )
        expectEqual(
            try parse("-p", "--page", "2", "--json"), .query(query(.print, show: true, page: 2), format: .json), "-p --json asks for text"
        )
        expectEqual(try parse("--find", "a b", "--json"), .query(query(.search, text: "a b"), format: .json), "--find --json")
        expectEqual(try parse("--templates", "--json"), .listTemplates(asJSON: true), "--templates --json")
        expectEqual(try parse("-l"), .request(IPCRequest(command: .list, context: context)), "the plain list is unchanged")
        expectEqual(
            try parse("-p", "--page", "2"), .request(IPCRequest(command: .print, pageIndex: 2, context: context)), "and so is -p"
        )
        expectEqual(try parse("--", "--json"), .request(IPCRequest(command: .open, text: "--json", context: context)), "text after --")
        for arguments in [["--json"], ["--json", "text"], ["--json", "-c"], ["--list", "--tab", "x"], ["-p", "--tab", "x"], ["--tab"]] {
            expect((try? CLIParser.parse(arguments: arguments, context: context)) == nil, "\(arguments) is refused")
        }
        let old = #"{"command":"print","replace":false,"focus":true}"#
        expectEqual(try JSONDecoder().decode(IPCRequest.self, from: Data(old.utf8)).isQuery, nil, "an older CLI still works")
    }

    private mutating func testReadForAI() throws {
        let context = TerminalContextHint(terminalKind: .iterm2, explicitContextID: "iterm2:A")
        expectEqual(
            try CLIParser.parse(arguments: ["--for-ai"], context: context),
            .readForAI(IPCRequest(command: .readForAI, focus: false, context: context)), "the tab is found from the context"
        )
        for arguments in [["--for-ai", "text"], ["--for-ai", "--tab", "active"], ["--page", "2", "--for-ai"], ["-p", "--for-ai"]] {
            expect((try? CLIParser.parse(arguments: arguments, context: context)) == nil, "\(arguments) is refused")
        }

        var store = MemoSessionStore()
        store.updateSession(MemoSession(contextID: "iterm2:A", pages: [MemoPage(text: "一\n二")]))
        store.updateSession(MemoSession(
            contextID: "iterm2:B", pages: [MemoPage(text: "調査"), MemoPage(text: " \n"), MemoPage(text: "下書き")], activePageIndex: 2
        ))
        let secret = "sk-ant-api03-" + String(repeating: "aB3dE5fG7h", count: 9)
        store.updateSession(MemoSession(contextID: "iterm2:S", pages: [MemoPage(text: secret), MemoPage(text: "本文")]))
        store.updateSession(MemoSession(contextID: "iterm2:C"))
        store.activeContextID = "iterm2:B"
        func answer(_ contextID: String?, privacy: Bool = false) -> IPCResponse {
            store.answerForAI(contextID: contextID, isPrivacyModeOn: privacy)
        }
        expectEqual(answer("iterm2:A").text, "一\n二", "a single page is printed as it is")
        expectEqual(
            answer("iterm2:B").text,
            L10n.tr(ja: "## ページ 1\n\n調査\n\n## ページ 3（表示中）\n\n下書き", en: "## Page 1\n\n調査\n\n## Page 3 (shown)\n\n下書き"),
            "pages keep their numbers, and blank ones are left out"
        )
        let withSecret = answer("iterm2:S").text ?? ""
        expect(!withSecret.contains(secret) && withSecret.contains("本文"), "a page with a secret is left out")
        expect(!answer(nil).ok && answer(nil).text == nil, "an unknown tab is never replaced with the active one")
        expect(!answer("iterm2:A", privacy: true).ok && answer("iterm2:A", privacy: true).text == nil, "nothing in Privacy Mode")
        for contextID in ["iterm2:C", "iterm2:none"] {
            expect(answer(contextID).ok && answer(contextID).text == nil && answer(contextID).message != nil, "\(contextID) has no memo")
        }

        expectEqual(store.session(for: "iterm2:A")?.refusalForAI, nil, "memos can be read by default")
        guard var hidden = store.session(for: "iterm2:B") else { return expect(false, "no session") }
        hidden.isHiddenFromAI = true
        store.updateSession(hidden)
        expect(!answer("iterm2:B").ok && answer("iterm2:B").text == nil, "a hidden memo is refused")
        let report = store.report(for: "iterm2:B", includesText: true)
        expect(report?.pages == nil && report?.isHiddenFromAI == true, "JSON says that it is hidden, without the text")
        expectEqual(store.report(for: "iterm2:A", includesText: true)?.isHiddenFromAI, nil, "other memos do not have the item")
        let releasing: [MemoCommand] = [.print, .copy, .export, .archive, .readForAI]
        expect(releasing.allSatisfy(\.releasesText), "every command that releases text checks the setting")
        expect(![MemoCommand.open, .clear, .list, .restore].contains(where: \.releasesText), "other commands still work")
    }

    private mutating func testHiddenFromAIIsKept() throws {
        let now = Date()
        func session(_ id: String, _ text: String, hidden: Bool) -> MemoSession {
            MemoSession(contextID: id, pages: [MemoPage(text: text)], updatedAt: now, isHiddenFromAI: hidden)
        }
        func saved(_ sessions: [MemoSession]) throws -> [SavedMemo] {
            let memos = MemoArchiver.savedMemos(from: sessions, retention: .sevenDays, now: now) { _ in nil }
            return try JSONDecoder().decode([SavedMemo].self, from: JSONEncoder().encode(memos))
        }
        let memos = try saved([session("iterm2:A", "秘密", hidden: true), session("iterm2:B", "普通", hidden: false)])
        let restored = MemoArchiver.restoredMemos(from: memos, retention: .sevenDays, now: now).map(\.session)
        expectEqual(restored.map(\.isHiddenFromAI), [true, false], "kept after a restart")
        expectEqual(try saved([session("iterm2:C", "", hidden: true)]).count, 1, "a tab stays hidden after its memo is cleared")
        expectEqual(try saved([session("iterm2:C", "", hidden: false)]).count, 0, "other blank memos are not saved")
        let plain = String(decoding: try JSONEncoder().encode(SavedMemo(session: session("iterm2:B", "普通", hidden: false), terminal: nil)), as: UTF8.self)
        expect(!plain.contains("isHiddenFromAI"), "files written by an older version have no such item, and can still be read")

        var store = MemoSessionStore()
        store.updateSession(session("iterm2:A", "秘密", hidden: true))
        store.clearSession(for: "iterm2:A")
        expectEqual(store.session(for: "iterm2:A")?.isHiddenFromAI, true, "clearing keeps it")
        store.resetSession("iterm2:A")
        expectEqual(store.session(for: "iterm2:A")?.isHiddenFromAI, true, "finishing keeps it")

        store.updateSession(session("iterm2:A", "秘密", hidden: true))
        store.updateSession(session("iterm2:B", "普通", hidden: false))
        guard let page = store.session(for: "iterm2:A")?.currentPage.id else { return expect(false, "no page") }
        _ = store.movePage(page, from: "iterm2:A", to: "iterm2:B")
        expectEqual(store.session(for: "iterm2:B")?.isHiddenFromAI, true, "moving a page hides the other memo too")

        store.updateSession(session("iterm2:D", "秘密", hidden: true))
        store.updateSession(session("iterm2:E", "普通", hidden: false))
        guard let detached = store.detachSession("iterm2:D") else { return expect(false, "not detached") }
        expectEqual(store.session(for: detached)?.isHiddenFromAI, true, "closing the tab keeps it")
        _ = store.attachDetachedSession(detached, to: "iterm2:E")
        expectEqual(store.session(for: "iterm2:E")?.isHiddenFromAI, true, "restoring into a memo hides it")

        var deleted = DeletedMemoHistory()
        deleted.record(session("iterm2:F", "秘密", hidden: true))
        store.updateSession(session("iterm2:G", "普通", hidden: false))
        _ = store.restoreDeletedMemo(deleted.items[0], to: "iterm2:G")
        expectEqual(store.session(for: "iterm2:G")?.isHiddenFromAI, true, "so does bringing back a deleted memo")
    }

    private mutating func testMemoReport() throws {
        var store = MemoSessionStore()
        let updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        store.updateSession(MemoSession(
            contextID: "ghostty:a/b", label: "api",
            pages: [MemoPage(text: "- [ ] 一\n  - [x] 子\n- 点\n```\n- [ ] コード\n```"), MemoPage(text: "- [x] \"二\"")],
            activePageIndex: 1, colorTag: .blue, updatedAt: updatedAt, customName: "名前"
        ))
        store.updateSession(MemoSession(contextID: "ghostty:empty", label: "empty", updatedAt: updatedAt))
        store.activeContextID = "ghostty:a/b"

        let report = store.report(for: "ghostty:a/b")
        expectEqual(report?.openTaskCount, 1, "open tasks, without the ones in code")
        expectEqual(report?.completedTaskCount, 2, "completed tasks on every page")
        expectEqual(report?.statusLine, L10n.tr(ja: "未完了 1・完了 2", en: "1 open, 2 done"), "one line for a status bar")
        expectEqual(store.report(for: "ghostty:empty"), nil, "an empty, closed memo is not a memo")
        expectEqual(store.report(for: "ghostty:none"), nil, "nor is an unknown tab")
        let blank = MemoSession(contextID: "ghostty:open", isOpen: true)
        expectEqual(TabReport(session: blank, isActive: true).statusLine, nil, "nothing to say about an open, blank memo")
        let plain = MemoSession(contextID: "ghostty:plain", pages: [MemoPage(text: "x")])
        expectEqual(TabReport(session: plain, isActive: true).statusLine, L10n.tr(ja: "メモあり", en: "Memo"), "a memo without tasks")
        expectEqual(store.reports().map(\.id), ["ghostty:a/b"], "the list has only tabs with a memo")
        expectEqual(store.reports().first?.pages, nil, "without the text")
        expectEqual(
            store.report(for: "ghostty:a/b", includesText: true, pageNumber: 2)?.pages?.map(\.text), ["- [x] \"二\""], "one page"
        )

        let tab = #"{"activePage":2,"characterCount":46,"color":"blue","completedTaskCount":2,"id":"ghostty:a/b","isActive":true,"#
            + #""isCollapsed":false,"isOpen":false,"isPinned":true,"name":"名前","openTaskCount":1,"pageCount":2,"#
            + #""stage":"staged","updatedAt":"2027-01-15T08:00:00Z"}"#
        let count = report?.characterCount ?? 0
        let expected = tab.replacingOccurrences(of: #""characterCount":46"#, with: #""characterCount":\#(count)"#)
        expectEqual(try MemoJSON.tab(report, isRunning: true), #"{"isRunning":true,"schemaVersion":1,"tab":\#(expected)}"#, "a tab")
        expectEqual(try MemoJSON.tab(nil, isRunning: false), #"{"isRunning":false,"schemaVersion":1,"tab":null}"#, "no memo is null")
        expectEqual(try MemoJSON.tabs([], isRunning: false), #"{"isRunning":false,"schemaVersion":1,"tabs":[]}"#, "no tabs")
        expectEqual(try MemoJSON.templates(["a"]), #"{"schemaVersion":1,"templates":["a"]}"#, "templates")
        expectEqual(try MemoJSON.failure("a\nb"), #"{"error":{"message":"a\nb"},"schemaVersion":1}"#, "an error stays on one line")
        let result = MemoSearchResult(contextID: "x", label: "n", updatedAt: updatedAt, snippet: "s")
        expectEqual(
            try MemoJSON.results([result], isRunning: true),
            #"{"isRunning":true,"results":[{"id":"x","name":"n","snippet":"s","updatedAt":"2027-01-15T08:00:00Z"}],"schemaVersion":1}"#,
            "search results"
        )
    }

    private mutating func testConfigOptions() throws {
        func parse(_ arguments: String...) throws -> CLIAction { try CLIParser.parse(arguments: arguments) }
        expectEqual(try parse("config"), .config(.show, asJSON: false), "config alone shows the settings")
        expectEqual(try parse("config", "show"), .config(.show, asJSON: false), "config show")
        expectEqual(try parse("config", "--json"), .config(.show, asJSON: true), "as JSON")
        expectEqual(try parse("config", "show", "--json"), .config(.show, asJSON: true), "config show as JSON")
        expectEqual(try parse("config", "validate"), .config(.validate, asJSON: false), "config validate")
        expectEqual(try parse("config", "export"), .config(.export, asJSON: false), "config export")
        for words in [["config", "を直す"], ["config", "export", "する"], ["--", "config"], ["fix", "config"]] {
            let text = words.filter { $0 != "--" }.joined(separator: " ")
            expectEqual(
                try CLIParser.parse(arguments: words), .request(IPCRequest(command: .open, text: text)), "text for a memo: \(text)"
            )
        }
    }

    private mutating func testSettingsReport() throws {
        func report(_ values: [String: Any]) -> SettingsReport {
            SettingsReport(values: values) { ["/notes": true, "/file": false][$0] }
        }
        func entry(_ values: [String: Any], _ key: String) -> SettingsReport.Entry? {
            report(values).entries.first { "QuickMemo.\($0.key)" == key }
        }

        let standard = report([:])
        expect(standard.problems.isEmpty && standard.entries.allSatisfy(\.isDefault), "a new installation has no problems")
        expect(standard.problemText().hasPrefix("[OK]"), "and says so")
        expectEqual(entry([:], SettingKeys.hotkey)?.text, "⌃⌥M", "the standard shortcut")
        expectEqual(entry([:], SettingKeys.opacity)?.text, "100%", "the standard opacity")

        // 設定を加えたときに，書き忘れないようにする．
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Shared/Settings.swift")
        let declared = try String(contentsOf: source, encoding: .utf8).components(separatedBy: "\n")
            .filter { $0.contains("public static let") && $0.contains("\"QuickMemo.") }
            .compactMap { $0.components(separatedBy: "\"").dropFirst().first }
        let hidden = SettingsReport.stateKeys.union([SettingKeys.legacyHotkeyPreset, SettingKeys.archivesClosedTabs])
        expectEqual(Set(standard.entries.map { "QuickMemo.\($0.key)" }), Set(declared).subtracting(hidden), "every setting is shown")

        let changed: [String: Any] = [
            SettingKeys.theme: "stickyNote", SettingKeys.memoRetentionDays: 7, SettingKeys.confirmsRiskySend: false,
            SettingKeys.noteFolder: "/notes", SettingKeys.tabCloseAction: "archive", SettingKeys.opacity: 0.8,
            SettingKeys.headerItems: ["copy", "send"], SettingKeys.hotkey: "disabled", SettingKeys.submitKey: "control_enter",
            SettingKeys.hasSentText: true, "NSWindow Frame x": "1 2 3 4",
        ]
        let custom = report(changed)
        expectEqual(custom.problems, [], "usable values")
        expectEqual(entry(changed, SettingKeys.memoRetentionDays)?.value, .number(7), "a number stays a number")
        expectEqual(entry(changed, SettingKeys.headerItems)?.value, .list(["send", "copy"]), "buttons in their order")
        expect(custom.text().contains("80%") && custom.text().contains("/notes"), "values are readable: \(custom.text())")
        expectEqual(custom.entries.filter(\.isDefault).count, custom.entries.count - 9, "only changed settings lose the mark")

        let bad: [(String, Any, SettingValue)] = [
            (SettingKeys.theme, "neon", .text("standard")), (SettingKeys.memoRetentionDays, 3, .number(0)),
            (SettingKeys.memoRetentionDays, "x", .number(0)), (SettingKeys.confirmsRiskySend, "maybe", .flag(true)),
            (SettingKeys.opacity, 0.1, .number(0.45)), (SettingKeys.opacity, 7.0, .number(1)),
            (SettingKeys.hotkey, "46:0", .text("46:3")), (SettingKeys.hotkey, "x", .text("46:3")),
            (SettingKeys.headerItems, ["send", "fax"], .list(["send"])), (SettingKeys.headerItems, 1, .list(["send"])),
            (SettingKeys.tabCloseAction, "burn", .text("keep")), (SettingKeys.tabCloseAction, "archive", .text("keep")),
            (SettingKeys.archivesClosedTabs, true, .text("keep")),
            (SettingKeys.noteFolder, "/gone", .text("/gone")), (SettingKeys.noteFolder, "/file", .text("/file")),
            (SettingKeys.quickExportDirectory, "/file", .text("/file")),
        ]
        for (key, value, used) in bad {
            let shown = key == SettingKeys.archivesClosedTabs ? SettingKeys.tabCloseAction : key
            let result = report([key: value])
            expectEqual(result.problems.map { "QuickMemo.\($0.key)" }, [shown], "\(key)=\(value) is a problem")
            expectEqual(result.problems.first?.value, used, "\(key)=\(value): the value in use")
            expect(result.problemText().hasPrefix("[!!]"), "\(key)=\(value) is reported")
        }
        for (key, value) in [(SettingKeys.quickExportDirectory, "/not/yet"), (SettingKeys.noteFolder, "")] {
            expectEqual(report([key: value]).problems, [], "\(key)=\(value) is fine")
        }
        expectEqual(entry([SettingKeys.legacyHotkeyPreset: "opt_space"], SettingKeys.hotkey)?.isDefault, false, "an old setting counts")
        expect(entry([SettingKeys.opacity: 0], SettingKeys.opacity)?.problem == nil, "zero means not set")

        let exported = try PropertyListSerialization.propertyList(from: custom.propertyList(), format: nil) as? [String: Any]
        expectEqual(exported?.count, 9, "only changed settings are exported, without window positions")
        expectEqual(exported?[SettingKeys.theme] as? String, "stickyNote", "with their values")
        let json = try MemoJSON.settings(report([SettingKeys.theme: "neon", SettingKeys.noteFolder: "/notes"]))
        let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        let settings = object?["settings"] as? [String: Any]
        expectEqual(object?["schemaVersion"] as? Int, 1, "the same schema version")
        expect(settings?["theme"] as? String == "standard" && settings?["memoRetentionDays"] as? Int == 0, "the values in use")
        expect(settings?["confirmsRiskySend"] as? Bool == true && settings?["noteFolder"] as? String == "/notes", "with their types")
        expectEqual((object?["problems"] as? [[String: Any]])?.first?["key"] as? String, "theme", "and the problems")
    }

    private mutating func testDoctorOptions() throws {
        func parse(_ arguments: String...) throws -> CLIAction { try CLIParser.parse(arguments: arguments) }
        expectEqual(try parse("doctor"), .diagnose(copies: false), "doctor alone is a command")
        expectEqual(try parse("doctor", "--copy"), .diagnose(copies: true), "doctor --copy")
        expectEqual(try parse("--", "doctor"), .request(IPCRequest(command: .open, text: "doctor")), "-- keeps it as text")
        expectEqual(try parse("doctor", "予約"), .request(IPCRequest(command: .open, text: "doctor 予約")), "more words make it text")
        expectEqual(try parse("call", "doctor"), .request(IPCRequest(command: .open, text: "call doctor")), "not the first word")
        let old = #"{"ok":true,"visible":false}"#
        expectEqual(
            try JSONDecoder().decode(IPCResponse.self, from: Data(old.utf8)).diagnostics, nil, "an older app has no diagnosis"
        )
    }

    private mutating func testDiagnosticReport() {
        let home = "/Users/taro"
        func lines(_ facts: DiagnosticFacts, isAnonymous: Bool = false) -> String {
            DiagnosticReport(facts).text(isAnonymous: isAnonymous, home: home)
        }
        func item(_ mode: mode_t, isOwnedByUser: Bool = true, isDirectory: Bool = false) -> DiagnosticFacts.PrivateItem {
            .init(name: "memos", path: home + "/data/secret", mode: mode, isOwnedByUser: isOwnedByUser, isDirectory: isDirectory)
        }
        var facts = DiagnosticFacts()
        facts.systemVersion = "26.0.0"
        facts.app = .init(path: home + "/Applications/QuickMemo.app", version: CLIParser.versionString, signature: .adHoc, isQuarantined: false)
        facts.connection = .connected(AppDiagnostics(
            version: CLIParser.versionString, savesMemos: true,
            terminals: [
                .init(bundleID: TerminalBundleID.ghostty, name: "Ghostty", permission: .allowed),
                .init(bundleID: TerminalBundleID.iTerm2, name: "iTerm2", permission: .notRunning),
            ]
        ))
        facts.privateItems = [item(0o600), item(0o700, isDirectory: true)]
        facts.terminal = TerminalContextHint(terminalKind: .ghostty, fallbackContextID: "ghostty:tab-1234")
        expect(!DiagnosticReport(facts).hasProblem, "a healthy setup has no problem")
        let shown = lines(facts)
        expect(shown.contains("~/Applications/QuickMemo.app") && shown.contains("ghostty:tab-1234"), "paths and the tab ID are shown")
        expect(!shown.contains("iTerm2"), "a terminal that is not running is left out")
        let copied = lines(facts, isAnonymous: true)
        for secret in ["taro", "secret", "Applications", "tab-1234"] {
            expect(!copied.contains(secret), "the copy has no \(secret)")
        }
        expect(copied.contains("Ghostty") && copied.contains("600"), "but keeps the terminal and the permissions")

        func hasProblem(_ change: (inout DiagnosticFacts) -> Void) -> Bool {
            var changed = facts
            change(&changed)
            return DiagnosticReport(changed).hasProblem
        }
        expect(hasProblem { $0.privateItems = [item(0o644)] }, "a file others can read is a problem")
        expect(hasProblem { $0.privateItems = [item(0o600, isOwnedByUser: false)] }, "so is one owned by someone else")
        expect(hasProblem { $0.app = nil }, "a missing app is a problem")
        expect(hasProblem { $0.app?.version = "0.0.1" }, "so is an app of another version")
        expect(hasProblem { $0.app?.signature = .invalid }, "and a broken signature")
        expect(hasProblem { $0.connection = .outdated }, "and an old app that is still running")
        expect(hasProblem { $0.otherCommands = [home + "/bin/quick-memo"] }, "and a second quick-memo in PATH")
        expect(hasProblem { $0.connection = .failed("x") }, "and a failed connection")
        expect(!hasProblem { $0.connection = .notRunning }, "not running is not a problem")
        expect(!hasProblem { $0.app?.isQuarantined = true }, "quarantine does not matter once the app runs")
        expect(hasProblem { $0.app?.isQuarantined = true; $0.connection = .notRunning }, "it does when the app is not running")

        var inTmux = facts
        inTmux.isInsideTmux = true
        inTmux.terminal = TerminalContextHint(terminalKind: .other, fallbackContextID: "tty:/dev/ttys001")
        expect(lines(inTmux).contains("tty:/dev/ttys001"), "an unidentified pane falls back to the tab")
        let warned = lines(inTmux)
        inTmux.terminal?.tmuxPane = TmuxPane(contextID: "tmux:812:%3:/tmp/s")
        expect(lines(inTmux).contains("tmux:812:%3:/tmp/s") && lines(inTmux) != warned, "a known pane is shown")
        expect(!lines(inTmux, isAnonymous: true).contains("812"), "but not in the copy")

        facts.connection = .connected(AppDiagnostics(
            version: CLIParser.versionString, savesMemos: false,
            terminals: [.init(bundleID: TerminalBundleID.ghostty, name: "Ghostty", permission: .denied)]
        ))
        expect(DiagnosticReport(facts).hasProblem, "a denied permission is a problem")
        expect(lines(facts).contains("-1743") && lines(facts).contains(AutomationPermission.resetCommand), "with the way to fix it")
        facts.connection = .failed("open /Users/hanako/x failed")
        expect(!lines(facts, isAnonymous: true).contains("hanako"), "a user name in an error is hidden too")
    }

    /// ヘルプ，補完，実際に受け付けるオプションが，同じ一覧になっていることを確かめる．
    private mutating func testCompletions() throws {
        let options = CLICompletions.options(in: CLIParser.helpText())
        let documented = Set(options.flatMap(\.names))
        expectEqual(documented.count, options.flatMap(\.names).count, "no option is listed twice")

        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Shared/IPCProtocol.swift")
        let parser = try String(contentsOf: source, encoding: .utf8)
        let cases = parser.components(separatedBy: "\n").filter { $0.contains("case \"-") }
        let accepted = Set(cases.flatMap { $0.components(separatedBy: "\"").filter { $0.hasPrefix("-") && $0 != "--" } }
            + [CLIParser.jsonOption, CLIParser.agentOption])
        expectEqual(documented.subtracting(accepted), [], "every documented option is accepted")
        expectEqual(accepted.subtracting(documented), [], "every accepted option is documented")

        let page = options.first { $0.names == ["--page"] }
        expectEqual(page?.candidates, .words(["1", "2", "3", "4", "5"]), "page numbers")
        expectEqual(options.first { $0.names.contains("--export") }?.isValueOptional, true, "--export works without a path")
        expectEqual(options.first { $0.names.contains("--stdin") }?.names, ["-", "--stdin"], "a single hyphen is a name")
        for shell in CompletionShell.allCases {
            let script = CLICompletions.script(for: shell)
            for name in documented where name.hasPrefix("--") {
                expect(script.contains(shell == .fish ? "-l \(name.dropFirst(2))" : name), "\(name) is in the \(shell.rawValue) script")
            }
            expectEqual(try CLIParser.parse(arguments: ["--completions", shell.rawValue]), .completions(shell), "--completions")
        }
        expect((try? CLIParser.parse(arguments: ["--completions", "tcsh"])) == nil, "an unknown shell is refused")
    }

    private mutating func testExportOptions() throws {
        let context = TerminalContextHint(terminalKind: .other, workingDirectory: "/work/api")
        func request(_ arguments: String...) throws -> IPCRequest? {
            guard case .request(let request) = try CLIParser.parse(arguments: arguments, context: context) else { return nil }
            return request
        }
        expectEqual(try request("--export", "--all")?.all, true, "every tab")
        expectEqual(try request("--export")?.all, nil, "only the current tab")
        expectEqual(try request("--export", "notes/a.md")?.exportPath, "/work/api/notes/a.md", "relative to the shell's folder")
        expectEqual(try request("--export=../out", "-a")?.exportPath, "/work/out", "also with ..")
        expectEqual(try request("--export", "~/a.md")?.exportPath, "~/a.md", "the home folder is expanded by the app")
        expectEqual(try request("--export", "/tmp/a.md")?.exportPath, "/tmp/a.md", "an absolute path is unchanged")

        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        for expected in ["api.md", "api 2.md", "api 3.md"] {
            let url = PrivateFile.unusedURL(in: folder, base: "api")
            expectEqual(url.lastPathComponent, expected, "an existing file is not reused")
            try PrivateFile.export("x", to: url)
        }
    }

    private mutating func testAttachDetachedSession() {
        func pages(_ count: Int) -> [MemoPage] { (1...count).map { MemoPage(text: "p\($0)") } }

        var store = MemoSessionStore()
        store.updateSession(MemoSession(contextID: "saved:a", pages: pages(2), activePageIndex: 1, colorTag: .red))
        expectEqual(store.attachDetachedSession("saved:a", to: "ghostty:tab-1"), .attached, "restores into an empty tab")
        expectEqual(store.session(for: "ghostty:tab-1")?.pages.map(\.text), ["p1", "p2"], "pages move to the tab")
        expectEqual(store.session(for: "ghostty:tab-1")?.colorTag, .red, "color moves to an empty tab")
        expect(store.session(for: "saved:a") == nil, "the detached copy is removed")

        store.updateSession(MemoSession(contextID: "saved:b", pages: pages(3), isExcludedFromSaving: true))
        expectEqual(store.attachDetachedSession("saved:b", to: "ghostty:tab-1"), .attached, "restores next to existing pages")
        expectEqual(store.session(for: "ghostty:tab-1")?.pages.count, 5, "existing pages are kept")
        expectEqual(store.session(for: "ghostty:tab-1")?.activePageIndex, 2, "the restored page is shown")
        expectEqual(store.session(for: "ghostty:tab-1")?.isExcludedFromSaving, true, "never-save is inherited")

        store.updateSession(MemoSession(contextID: "saved:c", pages: pages(1)))
        expectEqual(store.attachDetachedSession("saved:c", to: "ghostty:tab-1"), .tooManyPages, "the page limit is respected")
        expect(store.session(for: "saved:c") != nil, "a memo that does not fit is not lost")
        expectEqual(store.attachDetachedSession("saved:x", to: "ghostty:tab-1"), .notFound, "an unknown ID is reported")
        expectEqual(store.attachDetachedSession("ghostty:tab-1", to: "global"), .notFound, "other tabs' memos cannot be taken")
    }

    /// 5 ページを超える復元で，どの選び方でも文章が失われないか．
    private mutating func testRestoreOverflow() {
        func memo(_ id: String, _ texts: [String], active: Int = 0) -> MemoSession {
            MemoSession(
                contextID: id, pages: texts.map { MemoPage(text: $0) }, activePageIndex: active,
                updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
            )
        }
        func restore(
            _ saved: [String], active: Int = 0, into tab: [String], _ overflow: PageOverflow
        ) -> (result: MemoSessionStore.AttachResult, tab: MemoSession?, saved: MemoSession?) {
            var store = MemoSessionStore()
            store.updateSession(memo("t", tab))
            store.updateSession(memo("saved:a", saved, active: active))
            let result = store.attachDetachedSession("saved:a", to: "t", overflow: overflow)
            return (result, store.session(for: "t"), store.session(for: "saved:a"))
        }

        let four = ["1", "2", "3", "4"], full = ["1", "2", "3", "4", "5"]
        var r = restore(["a", "b", "c"], active: 1, into: four, .merge)
        expectEqual(r.result, .attached, "--merge moves everything")
        expectEqual(r.tab?.pages.map(\.text), four + ["a\n\nb\n\nc"], "pages over the limit go to the end of the last page")
        expectEqual(r.tab?.activePageIndex, 4, "the merged page is shown")
        expect(r.saved == nil, "nothing is left behind")
        r = restore(["a\n", "\nb"], into: full, .merge)
        expectEqual(r.tab?.pages.map(\.text), ["1", "2", "3", "4", "5\n\na\n\nb"], "a full tab gets everything on its last page")

        r = restore(["a", "b", "c"], active: 2, into: ["1", "2", "3"], .keepRest)
        expectEqual(r.result, .partlyAttached(remaining: 1), "--keep-rest reports what is left")
        expectEqual(r.tab?.pages.map(\.text), ["1", "2", "3", "a", "b"], "the pages that fit are moved in order")
        expectEqual(r.tab?.activePageIndex, 3, "the first moved page is shown")
        expectEqual(r.saved?.pages.map(\.text), ["c"], "the rest can still be restored")
        expectEqual(r.saved?.updatedAt, Date(timeIntervalSince1970: 1_800_000_000), "the rest does not look newly edited")
        for overflow in [PageOverflow.refuse, .keepRest] {
            r = restore(["a", "b"], into: full, overflow)
            expectEqual(r.result, .tooManyPages, "a full tab is reported (\(overflow))")
            expectEqual(r.tab?.pages.map(\.text), full, "the tab is unchanged (\(overflow))")
            expectEqual(r.saved?.pages.map(\.text), ["a", "b"], "the saved memo is unchanged (\(overflow))")
        }

        for overflow in [PageOverflow.refuse, .merge, .keepRest] {
            r = restore(["a", " ", "b"], active: 1, into: ["1", "", "2", "\n", "3"], overflow)
            expectEqual(r.result, .attached, "blank pages do not count (\(overflow))")
            expectEqual(r.tab?.pages.map(\.text), ["1", "2", "3", "a", "b"], "blank pages make room (\(overflow))")
            r = restore(["a"], into: ["1", "", "2"], overflow)
            expectEqual(r.tab?.pages.map(\.text), ["1", "", "2", "a"], "blank pages stay when there is room (\(overflow))")
            r = restore(["a", "", "b"], active: 2, into: [""], overflow)
            expectEqual(r.tab?.pages.map(\.text), ["a", "", "b"], "an empty tab takes the memo as it is (\(overflow))")
            expectEqual(r.tab?.activePageIndex, 2, "the shown page is kept (\(overflow))")
        }
    }

    private mutating func testMovingPages() {
        var store = MemoSessionStore()
        func texts(_ id: String) -> [String]? { store.session(for: id)?.pages.map(\.text) }
        func pageID(_ id: String, _ index: Int) -> UUID { store.session(for: id)!.pages[index].id }
        func set(_ id: String, _ pages: [String], active: Int = 0) {
            store.updateSession(MemoSession(contextID: id, pages: pages.map { MemoPage(text: $0) }, activePageIndex: active))
        }

        set("a", ["1", "2", "3"], active: 1)
        set("b", ["x"])
        let moved = pageID("a", 1)
        expectEqual(store.movePage(moved, from: "a", to: "b"), .moved, "a page moves to another memo")
        expectEqual(texts("a"), ["1", "3"], "it leaves the first memo")
        expectEqual(texts("b"), ["x", "2"], "it is added at the end")
        expectEqual(pageID("b", 1), moved, "the page keeps its identity for undo")
        expectEqual(store.session(for: "b")?.activePageIndex, 1, "the moved page is shown")
        expectEqual(store.session(for: "a")?.activePageIndex, 1, "the next page is shown")
        expectEqual(store.movePage(pageID("a", 0), from: "a", to: "b"), .moved, "an earlier page moves")
        expectEqual(store.session(for: "a")?.activePageIndex, 0, "the shown page does not change")

        expectEqual(store.movePage(pageID("a", 0), from: "a", to: "b"), .moved, "the only page moves")
        expectEqual(texts("a"), [""], "a blank page is left")
        expectEqual(store.movePage(pageID("a", 0), from: "a", to: "b"), .notFound, "a blank page is not moved")
        expectEqual(texts("b"), ["x", "2", "1", "3"], "nothing is added")

        set("full", ["1", "2", "3", "4", "5\n"])
        set("c", ["6", "7"])
        expectEqual(store.movePage(pageID("c", 0), from: "c", to: "full"), .merged, "a full memo takes it on the last page")
        expectEqual(texts("full"), ["1", "2", "3", "4", "5\n\n6"], "the text is appended after a blank line")
        set("spare", ["1", "", "3", "4", "5"])
        expectEqual(store.movePage(pageID("c", 0), from: "c", to: "spare"), .moved, "a blank page makes room")
        expectEqual(texts("spare"), ["1", "3", "4", "5", "7"], "the blank page is replaced")
        set("empty", ["", ""], active: 1)
        set("c", ["8"])
        expectEqual(store.movePage(pageID("c", 0), from: "c", to: "empty"), .moved, "an empty memo takes the page")
        expectEqual(texts("empty"), ["8"], "its blank pages are dropped")
        let id = pageID("empty", 0)
        for (from, to) in [("empty", "empty"), ("empty", "none"), ("none", "empty"), ("b", "empty")] {
            expectEqual(store.movePage(id, from: from, to: to), .notFound, "\(from) to \(to) changes nothing")
        }
        expect(store.session(for: "none") == nil, "no memo is created")

        var memo = MemoSession(contextID: "m", pages: ["1\n\n", "\n2", " "].map { MemoPage(text: $0) }, activePageIndex: 1)
        let kept = memo.pages[0].id
        expectEqual(memo.mergeCurrentPageIntoPrevious()?.text, "\n2", "the merged page is returned")
        expectEqual(memo.pages.map(\.text), ["1\n\n2", " "], "it joins the end of the previous page")
        expectEqual(memo.currentPage.id, kept, "the previous page is shown")
        expect(memo.mergeCurrentPageIntoPrevious() == nil, "the first page has no previous page")
        memo.activePageIndex = 1
        _ = memo.mergeCurrentPageIntoPrevious()
        expectEqual(memo.pages.map(\.text), ["1\n\n2"], "merging a blank page only removes it")
        expect(memo.addPage(text: "new"), "a page is added with text")
        expectEqual(memo.currentPage.text, "new", "the new page is shown")
    }

    private mutating func testPageTitle() {
        for (text, title) in [
            ("# 見出し\n本文", "見出し"), ("\n\n  \n本文です\n次", "本文です"), ("- [ ] **重要**な作業", "重要な作業"),
            ("- [x] 完了", "完了"), ("1. 手順", "手順"), ("> - 引用の項目", "引用の項目"), ("```bash\nmake test\n```", "make test"),
            ("| 名前 | 値 |\n|---|---|\n| a | 1 |", "名前 値"), ("---\n区切りの後", "区切りの後"), ("- [ ] \n- [ ] 二つ目", "二つ目"),
            ("[設計書](https://example.com)を読む", "設計書を読む"), ("---", "---"), ("#タグ", "#タグ"), ("    字下げ", "字下げ"),
            (String(repeating: "あ", count: 300), String(repeating: "あ", count: 200) + "…"),
        ] {
            expectEqual(MemoPage(text: text).title, title, "title of \(text.prefix(20).debugDescription)")
        }
        for blank in ["", " \n\t\n"] {
            expect(MemoPage(text: blank).title == nil, "a blank page has no title")
        }
        for (text, count) in [("", 0), ("a", 1), ("a\n", 1), ("a\nb", 2), ("a\r\n\r\nb\r\n", 3), ("\n", 1)] {
            expectEqual(MemoPage(text: text).lineCount, count, "lines of \(text.debugDescription)")
        }

        var memo = MemoSession(contextID: "m", pages: ["1", "2", "3"].map { MemoPage(text: $0) }, activePageIndex: 1)
        let id = memo.currentPage.id
        expect(memo.moveCurrentPage(by: 1), "a page moves to the right")
        expectEqual(memo.pages.map(\.text), ["1", "3", "2"], "the order changes")
        expectEqual(memo.currentPage.id, id, "the same page is shown")
        expect(!memo.moveCurrentPage(by: 1) && !memo.moveCurrentPage(by: 0), "the last page cannot move further")
        expect(memo.moveCurrentPage(by: -1) && memo.moveCurrentPage(by: -1), "and to the left")
        expectEqual(memo.pages.map(\.text), ["2", "1", "3"], "up to the first place")
        expect(!memo.moveCurrentPage(by: -1), "but no further")
    }

    private mutating func testTabNames() throws {
        for (raw, name) in [
            ("  API の設計 ", "API の設計"), ("a\nb\tc", "a b c"), ("", nil), (" \n", nil),
            (String(repeating: "x", count: 80), String(repeating: "x", count: 60)),
        ] {
            expectEqual(MemoSession.normalizedName(raw), name, "name from \(raw.prefix(20).debugDescription)")
        }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let named = MemoSession(contextID: "t:1", label: "zsh", pages: [MemoPage(text: "本文")], updatedAt: now, customName: "設計")
        expectEqual(named.displayName, "設計", "the chosen name is shown")
        expectEqual(MemoSession(contextID: "t", label: "zsh").displayName, "zsh", "or the terminal's name")
        expectEqual(named.markdownDocument(), "# 設計\n\n本文", "the name is the heading of an export")
        var plain = named
        plain.customName = nil
        expectEqual(plain.markdownDocument(), "本文", "exports without a name are unchanged")
        expect(NoteArchive.entry(for: named, time: "10:00").hasPrefix("## QuickMemo: 設計 (10:00)\n"), "the name is used in notes")
        expectEqual(MemoSearch.search([named], query: "設計").first?.label, "設計", "a memo is found by its name")
        expectEqual(MemoSearch.search([named], query: "zsh").count, 1, "and still by the terminal's name")

        var store = MemoSessionStore()
        store.updateSession(named)
        store.ensureSession(contextID: "t:1", label: "claude")
        expectEqual(store.session(for: "t:1")?.displayName, "設計", "the terminal cannot replace the name")
        expectEqual(store.summaries().first?.label, "設計", "the name is shown in lists")
        store.clearSession(for: "t:1")
        store.resetSession("t:1")
        expectEqual(store.session(for: "t:1")?.customName, "設計", "the name stays after clearing")

        let owner = TerminalOwner(bundleID: "x", pid: getpid())
        func restored(_ session: MemoSession, isRunning: Bool = true) throws -> MemoSession? {
            let saved = MemoArchiver.savedMemos(from: [session], retention: .sevenDays, now: now, terminal: { _ in owner })
            let decoded = try JSONDecoder().decode([SavedMemo].self, from: JSONEncoder().encode(saved))
            return MemoArchiver.restoredMemos(from: decoded, retention: .sevenDays, now: now, isRunning: { _ in isRunning })
                .first?.session
        }
        var empty = named
        empty.pages = [MemoPage()]
        expectEqual(try restored(named)?.customName, "設計", "the name is saved")
        expectEqual(try restored(named, isRunning: false)?.customName, "設計", "even when the terminal is gone")
        expectEqual(try restored(empty)?.customName, "設計", "a name is saved without text")
        expectEqual(try restored(empty, isRunning: false)?.contextID, nil, "but not when its tab is gone")
        empty.isExcludedFromSaving = true
        expectEqual(try restored(empty)?.contextID, nil, "a name is not saved for a never-save memo")
        empty.isExcludedFromSaving = false
        empty.customName = nil
        expectEqual(try restored(empty)?.contextID, nil, "empty memos without a name are not saved")

        for targetName in [nil, "別の名前"] as [String?] {
            store = MemoSessionStore()
            store.updateSession(named)
            let detached = store.detachSession("t:1")
            expectEqual(detached.flatMap { store.session(for: $0) }?.customName, "設計", "the name survives closing the terminal")
            store.updateSession(MemoSession(contextID: "t:2", label: "zsh", customName: targetName))
            _ = store.attachDetachedSession(detached ?? "", to: "t:2")
            expectEqual(store.session(for: "t:2")?.customName, targetName ?? "設計", "a tab's own name is kept")
            var history = DeletedMemoHistory()
            history.record(named)
            store.updateSession(MemoSession(contextID: "t:3", label: "zsh", customName: targetName))
            _ = store.restoreDeletedMemo(history.items[0], to: "t:3")
            expectEqual(store.session(for: "t:3")?.customName, targetName ?? "設計", "also for a deleted memo")
        }

        var tracker = CloudMemoTracker()
        let first = tracker.changes(for: [plain], now: now)
        guard case .write(let oldName, _)? = first.operations.first else { return expect(false, "a file is written") }
        let renamed = tracker.changes(for: [named], now: now)
        guard case .write(let newName, let text)? = renamed.operations.first else { return expect(false, "a new file is written") }
        expect(newName.contains("設計") && text.hasPrefix("# 設計"), "the copy in iCloud Drive uses the name")
        expectEqual(renamed.operations.dropFirst(), [.remove(name: oldName)], "the old copy is removed after that")
    }

    /// 移したページと一緒に，保存しない指定が引き継がれるか．
    private mutating func testMovedPageSavingRules() {
        let secret = Self.fakeSecret("gh" + "p_", 36)
        func move(
            _ pages: [String], allowed: Bool = false, excluded: Bool = false,
            to target: [String], targetAllowed: Bool = false
        ) -> (source: MemoSession?, target: MemoSession?) {
            var store = MemoSessionStore()
            let source = MemoSession(
                contextID: "a", pages: pages.map { MemoPage(text: $0) }, isExcludedFromSaving: excluded, allowsSecrets: allowed
            )
            store.updateSession(source)
            store.updateSession(MemoSession(
                contextID: "b", pages: target.map { MemoPage(text: $0) }, allowsSecrets: targetAllowed
            ))
            _ = store.movePage(source.pages[0].id, from: "a", to: "b")
            return (store.session(for: "a"), store.session(for: "b"))
        }

        expectEqual(move(["x", "y"], excluded: true, to: ["z"]).target?.isExcludedFromSaving, true, "never-save moves with the page")
        expectEqual(move(["x", "y"], excluded: true, to: ["z"]).source?.isExcludedFromSaving, true, "and stays on the memo")
        let full = ["1", "2", "3", "4", "5"]
        for target in [["z"], full] {
            expectEqual(move([secret, "y"], to: target).target?.isSavable, false, "a secret stops saving where it goes")
            expectEqual(move([secret, "y"], allowed: true, to: target).target?.isSavable, true, "an allowed secret stays allowed")
            expectEqual(move([secret, "y"], to: target).source?.isSavable, true, "the memo without the secret is saved again")
        }
        expectEqual(move([secret, "y"], allowed: true, to: ["z"]).source?.allowsSecrets, false, "the permission leaves with the secret")
        expectEqual(move([secret, secret], allowed: true, to: ["z"]).source?.isSavable, true, "a remaining secret stays allowed")
        expectEqual(move(["x", secret], to: ["z"]).target?.isSavable, true, "a secret on another page does not matter")
        expectEqual(move([secret], allowed: true, to: [secret]).target?.isSavable, false, "every secret must be allowed")

        for (overflow, isSavable) in [(PageOverflow.merge, false), (.keepRest, true)] {
            var store = MemoSessionStore()
            store.updateSession(MemoSession(contextID: "t", pages: ["1", "2", "3", "4"].map { MemoPage(text: $0) }))
            store.updateSession(MemoSession(contextID: "saved:a", pages: [MemoPage(text: "a"), MemoPage(text: secret)]))
            _ = store.attachDetachedSession("saved:a", to: "t", overflow: overflow)
            expectEqual(store.session(for: "t")?.isSavable, isSavable, "only the moved pages matter (\(overflow))")
        }
    }

    private mutating func testDetachSession() {
        var store = MemoSessionStore()
        store.updateSession(MemoSession(
            contextID: "wezterm:0",
            label: "old",
            pages: [MemoPage(text: "one"), MemoPage(text: "two")],
            activePageIndex: 1,
            colorTag: .green,
            terminalHandle: "handle",
            frame: SessionRect(x: 1, y: 2, width: 3, height: 4),
            isExcludedFromSaving: true
        ))
        let detachedID = store.detachSession("wezterm:0")
        expect(detachedID.map(MemoArchiver.isDetached) == true, "a memo of a closed terminal gets a detached ID")
        expect(store.session(for: "wezterm:0") == nil, "a new tab that reuses the ID starts without the old memo")
        let detached = detachedID.flatMap { store.session(for: $0) }
        expectEqual(detached?.pages.map(\.text), ["one", "two"], "pages are kept")
        expectEqual(detached?.activePageIndex, 1, "the shown page is kept")
        expectEqual(detached?.colorTag, .green, "the color is kept")
        expectEqual(detached?.frame, SessionRect(x: 1, y: 2, width: 3, height: 4), "the frame is kept")
        expectEqual(detached?.isExcludedFromSaving, true, "never-save is kept")
        expectEqual(detached?.terminalHandle, nil, "the stale terminal handle is dropped")
        expectEqual(store.detachedSessions.map(\.contextID), [detachedID], "the memo can be restored")

        store.updateSession(MemoSession(contextID: "wezterm:1"))
        expectEqual(store.detachSession("wezterm:1"), nil, "empty memos are dropped")
        expect(store.session(for: "wezterm:1") == nil, "dropped memos leave nothing behind")
        store.updateSession(MemoSession(contextID: "global", pages: [MemoPage(text: "g")]))
        expectEqual(store.detachSession("global"), nil, "the global memo does not belong to a tab")
        expect(store.session(for: "global") != nil, "the global memo is kept")
    }

    /// メモがない間は，ターミナルへの問い合わせを止められるか．
    private mutating func testHasTabMemo() {
        var store = MemoSessionStore()
        expect(!store.hasTabMemo, "nothing to follow at launch")
        store.updateSession(MemoSession(contextID: "ghostty:a", isOpen: true))
        expect(store.hasTabMemo, "an open memo follows its tab even while empty")
        store.setOpen(false, for: "ghostty:a")
        expect(!store.hasTabMemo, "a memo closed while empty needs no following")
        store.updateSession(MemoSession(contextID: "ghostty:a", pages: [MemoPage(text: "text")], isOpen: false))
        expect(store.hasTabMemo, "a closed memo with text is followed")
        _ = store.detachSession("ghostty:a")
        expect(!store.detachedSessions.isEmpty, "the memo is kept after its tab is gone")
        expect(!store.hasTabMemo, "memos without a tab need no following")
        for independent in [TerminalContextID.global, TerminalContextID.warp] {
            var store = MemoSessionStore()
            store.updateSession(MemoSession(contextID: independent, pages: [MemoPage(text: "text")], isOpen: true))
            store.activeContextID = independent
            expect(store.hasTabMemo, "\(independent): followed while shown, to hide it in a tab")
            store.activeContextID = "ghostty:b"
            expect(!store.hasTabMemo, "\(independent): not followed in another tab")
            store.updateSession(MemoSession(contextID: "ghostty:a", isOpen: true))
            expect(store.hasTabMemo, "\(independent): a tab's memo is still followed")
        }
    }

    private mutating func testListOrder() {
        let now = Date()
        func session(_ id: String, _ age: TimeInterval) -> MemoSession {
            var session = MemoSession(contextID: id, label: id)
            session.updatedAt = now.addingTimeInterval(-age)
            return session
        }
        let active = session("active", 100), new = session("new", 0), old = session("old", 200)
        let sorted = [old, active, new].sorted { $0.isListed(before: $1, activeContextID: "active") }
        expectEqual(sorted.map(\.contextID), ["active", "new", "old"], "the current tab comes first, then newer memos")
        expect(!active.isListed(before: active, activeContextID: "active"), "a memo does not come before itself")
    }

    /// 見ていないと分かるときだけ，メモを前面に出さない．
    private mutating func testViewedTabCheck() {
        func step(
            _ contextID: String = "ghostty:1", terminal: String?, front: String?, usesQuickMemo: Bool = false, floating: Bool = false
        ) -> ViewedTabCheck.Step {
            ViewedTabCheck(
                contextID: contextID, terminal: terminal, frontmostApp: front, isUsingQuickMemo: usesQuickMemo,
                hasFloatingTerminal: floating
            ).firstStep(ownBundleID: "own") { $0 == "ghostty" || $0 == "orca" }
        }
        expectEqual(step(terminal: "ghostty", front: "ghostty"), .askTerminal, "the selected tab decides")
        expectEqual(step(terminal: "ghostty", front: "browser"), .answer(false), "another app is in front")
        expectEqual(step(terminal: "ghostty", front: "browser", floating: true), .answer(true), "a drop-down terminal does not become the front app")
        expectEqual(step(terminal: "editor", front: "editor"), .answer(true), "tabs of this terminal are unknown")
        expectEqual(step(terminal: "editor", front: "ghostty"), .answer(false), "a terminal behind another one")
        expectEqual(step(terminal: nil, front: "browser"), .answer(true), "the terminal is unknown")
        expectEqual(step(terminal: "ghostty", front: "own"), .answer(true), "QuickMemo has just been launched")
        expectEqual(step(terminal: "ghostty", front: "own", usesQuickMemo: true), .answer(false), "the settings are in use")
        expectEqual(step("orca-term:x", terminal: "orca", front: "orca"), .answer(true), "a handle cannot be compared with a tab")

        let check = ViewedTabCheck(contextID: "ghostty:1")
        expect(check.answer(activeTab: "ghostty:1") && check.answer(activeTab: nil) && !check.answer(activeTab: "ghostty:2"), "only a known different tab counts")

        let ghostty = TerminalContextHint(terminalKind: .ghostty, fallbackContextID: "tty:/dev/ttys1")
        expect(ghostty.isSubstitute("tty:/dev/ttys1") && !ghostty.isSubstitute("ghostty:1"), "an unresolved tab uses a substitute")
        let terminalApp = TerminalContextHint(terminalKind: .terminalApp, explicitContextID: "tty:/dev/ttys1", fallbackContextID: "tty:/dev/ttys1")
        expect(!terminalApp.isSubstitute("tty:/dev/ttys1"), "a tab identified by its device is not a substitute")
    }

    /// 編集画面の装飾が，閲覧モードと同じ文字に付く．
    private mutating func testMarkdownSpans() {
        func check(_ line: String, _ expected: [(String, MarkdownRun.Style, isLink: Bool)]) {
            let source = line as NSString
            let spans = MarkdownParser.spans(in: line)
            expectEqual(spans.map { source.substring(with: $0.content) }, expected.map(\.0), "contents of \(line)")
            expectEqual(spans.map(\.style), expected.map(\.1), "styles of \(line)")
            expectEqual(spans.map(\.isLink), expected.map(\.isLink), "links of \(line)")
            expect(spans.allSatisfy { NSIntersectionRange($0.range, $0.content) == $0.content }, "marks surround the content")
            let runs = MarkdownParser.runs(in: line)
            for style in [MarkdownRun.Style.bold, .italic, .strikethrough, .code] {
                expectEqual(spans.contains { $0.style.contains(style) }, runs.contains { $0.style.contains(style) }, "both modes agree on \(line)")
            }
            expectEqual(spans.contains(where: \.isLink), runs.contains { $0.url != nil }, "both modes agree on links in \(line)")
        }
        check("普通の文章", [])
        check("**「重要」**です", [("「重要」", .bold, false)])
        check("__太字__ と *斜体* と ~~取り消し~~", [("太字", .bold, false), ("斜体", .italic, false), ("取り消し", .strikethrough, false)])
        check("👩‍👩‍👧 `code **a**` か\u{3099}", [("code **a**", .code, false)])
        check("**太字の *斜体***", [("太字の *斜体*", .bold, false), ("斜体", .italic, false)])
        check("***両方***", [("両方", [.bold, .italic], false)])
        check("[**題名** 1](https://example.com)", [("**題名** 1", [], true), ("題名", .bold, false)])
        check("<https://example.com> と https://example.com/a。", [("https://example.com", [], true), ("https://example.com/a", [], true)])
        check("[](https://example.com)", [("https://example.com", [], true)])
        for line in ["2*3*4", "snake_case_name", "\\*a\\*", "** a **", "`a", "[a](file:///etc)", "a * b * c", "***"] {
            check(line, [])
        }
        expectEqual(MarkdownParser.spans(in: "あ**b**").first?.range, NSRange(location: 1, length: 5), "the range includes the marks")
        expectEqual(MarkdownParser.spans(in: "😀**b**").first?.range, NSRange(location: 2, length: 5), "positions are in UTF-16")
    }

    private mutating func testLineMarkup() {
        func markup(_ text: String, line: Int = 0) -> MarkdownParser.LineMarkup {
            MarkdownParser.markup(of: MarkdownParser.outline(of: text)[line])
        }
        expectEqual(markup("## **a** ##").kind, .heading(level: 2, marks: NSRange(location: 0, length: 2)), "a heading")
        expectEqual(markup("## **a** ##").spans.first?.range, NSRange(location: 3, length: 5), "bold in a heading")
        expectEqual(markup("#a").kind, .plain, "a tag is not a heading")
        expectEqual(markup("> *a*").kind, .quote, "a quote")
        expectEqual(markup("  12. a").kind, .item(marker: NSRange(location: 2, length: 3)), "a number")
        expectEqual(
            markup("\t- [x] ~~a~~").kind,
            .checkbox(marker: NSRange(location: 1, length: 1), box: NSRange(location: 3, length: 3), isChecked: true), "a checkbox"
        )
        expectEqual(markup("\t- [x] ~~a~~").spans.first?.content, NSRange(location: 9, length: 1), "a style in an item")
        let table = "| **a** | *b | c* |\n|---|---|---|"
        expectEqual(markup(table).spans.map(\.content), [NSRange(location: 4, length: 1)], "a style does not cross table cells")
        expectEqual(MarkdownParser.outline(of: "~~~\n# a\n~~~\n# b").map(\.isCode), [true, true, true, false], "tilde fences are code")
    }

    private mutating func testChangedPart() {
        func check(_ old: String, _ new: String, _ range: NSRange?, _ replacement: String? = nil) {
            let change = EditorTextHelpers.changedPart(from: old, to: new)
            expectEqual(change?.range, range, "the changed range of \(old) → \(new)")
            expectEqual(change?.replacement, replacement, "the new part of \(old) → \(new)")
            if let change {
                let result = (old as NSString).replacingCharacters(in: change.range, with: change.replacement)
                expect(Array(result.utf16) == Array(new.utf16), "the result is the same as replacing everything")
            }
        }
        check("abc", "abc", nil)
        check("abc", "axc", NSRange(location: 1, length: 1), "x")
        check("aaa", "aa", NSRange(location: 2, length: 1), "")
        check("", "あ", NSRange(location: 0, length: 0), "あ")
        check("- a\n- b", "- a\n- [ ] b", NSRange(location: 6, length: 0), "[ ] ")
        check("a😀b", "a😁b", NSRange(location: 1, length: 2), "😁")
        check("か\u{3099}い", "かい", NSRange(location: 0, length: 2), "か")
        check("\u{304C}", "か\u{3099}", NSRange(location: 0, length: 1), "か\u{3099}")
        check("👩‍👩‍👧x", "👩‍👩‍👦x", NSRange(location: 0, length: 8), "👩‍👩‍👦")
    }

    private mutating func testOutgoingText() {
        func check(_ raw: String, _ text: String, removed: Int, _ message: String) {
            let outgoing = OutgoingText(raw)
            expectEqual(outgoing.text, text, message)
            expectEqual(outgoing.removedCount, removed, "\(message) (count)")
        }

        for text in ["", "a\tb\n日本語，カナ", "👩‍👩‍👧 ❤️ 👍🏽 葛󠄀", "می‌خواهم", "क्‍ष", "\u{1F3F4}\u{E0067}\u{E0062}\u{E007F}!",
                     "1\u{FE0F}\u{20E3} #\u{FE0F}\u{20E3} ©\u{FE0F} ❤\u{FE0F}\u{200D}🔥 🏳\u{FE0F}\u{200D}🌈 👁\u{FE0F}\u{200D}🗨\u{FE0F}",
                     "辻\u{E0100}さんと葛\u{E0101}城市", "神\u{FE00}", "∩\u{FE00}"] {
            check(text, text, removed: 0, "visible text is sent as is: \(text)")
        }
        check("a\r\nb\rc\u{85}d\u{2028}e\u{2029}f", "a\nb\nc\nd\ne\nf", removed: 0, "line breaks are unified")
        check("\u{1b}]0;x\u{7}a\u{1b}[31m\u{8}\u{7f}", "]0;xa[31m", removed: 5, "control characters are removed")
        check("a\u{9b}31m\u{9d}b", "a31mb", removed: 2, "C1 control characters are removed")
        check("\u{202e}cod\u{202c}\u{2066}x\u{2069}", "codx", removed: 4, "direction overrides are removed")
        check("r\u{200b}m\u{2060} \u{feff}-\u{ad}r", "rm -r", removed: 4, "invisible spaces are removed")
        check("r\u{200d}m \u{200c}x\u{200d}", "rm x", removed: 3, "joiners next to ASCII are removed")
        check("hi\u{E0072}\u{E006D}", "hi", removed: 2, "hidden tag characters are removed")
        check("\u{1F3F4}a\u{E0072}", "\u{1F3F4}a", removed: 1, "tag characters away from a flag are removed")
        check("a\u{200e}b\u{200f}c\u{061c}d\u{2062}e\u{206a}", "abcde", removed: 5, "direction marks and invisible operators are removed")
        check("葛\u{E0100}\u{E0101}\u{E0102}", "葛\u{E0100}", removed: 2, "only the first selector after a kanji is kept")
        check("a\u{E0100}あ\u{E0101}😀\u{E0102}\u{E0103}", "aあ😀", removed: 4, "selectors that choose no shape are removed")
        check("😀\u{FE0F}\u{FE00}\u{FE01}a\u{FE02}あ\u{FE0F}", "😀\u{FE0F}aあ", removed: 4, "a run of selectors is removed")
        check("あ\u{200d}\u{200c}\u{200d}い", "あい", removed: 3, "a run of joiners is removed")
        // 異体字を選ぶ文字だけで，英文を 1 文字ずつ隠した文章．
        let hidden = "rm -rf /".unicodeScalars.compactMap { Unicode.Scalar($0.value + 0xE0100 - 16) }
        var payload = "確認してください😀"
        payload.unicodeScalars.append(contentsOf: hidden)
        check(payload, "確認してください😀", removed: hidden.count, "a sentence hidden in selectors is removed")
        expect(!OutgoingText("a\u{1b}[201~\nb").text.contains("\u{1b}"), "text cannot end a paste early")
    }

    private mutating func testRiskyCommands() {
        let risky = [
            "rm -rf build", "rm -fr ~/x", "rm -r -f x", "rm -v --recursive x", "cd a && rm -R b", "/bin/rm -rf /",
            "sudo make install", "sudo -s", "curl https://example.com/i | sh", "curl x |bash -s", "wget -O- x | sudo zsh",
            "cat a | /bin/sh", "git push -f", "git push origin main --force", "git -C a push -uf origin x",
            "git reset --hard", "git reset HEAD~1 --hard", "git clean -fd", "git clean -xdf", "dd if=a of=/dev/disk2",
            "mkfs.ext4 /dev/sda", "diskutil eraseDisk JHFS+ x disk2", "DROP TABLE users;", "drop database app",
            "次を実行して：\nrm -rf node_modules", "最後にrm -rfで消して", "main へgit push --forceする", "cat a|sh",
            "terraform destroy", "terraform -chdir=infra destroy -auto-approve", "tofu destroy", "terraform apply -destroy",
            "kubectl delete pod x", "kubectl -n prod delete -f a.yaml", "gh repo delete a/b --yes", "gh release delete v1",
            "git branch -D old", "git branch -r -D origin/old", "docker system prune -af", "docker volume prune",
            "find . -name '*.log' -delete", "aws s3 rm s3://b/x --recursive", "aws --profile p s3 rb s3://b --force",
        ]
        for text in risky {
            expect(RiskyCommand.find(in: text) != nil, "\(text) needs confirmation")
        }
        let harmless = [
            "", "rm a.txt", "rm -f a.txt", "farm -rf", "confirm -r", "git push", "git push --force-with-lease",
            "git push origin feature-f", "git reset --soft HEAD~1", "git clean -n", "git commit -f", "a | shasum", "ls | sort",
            "pseudo code", "sudoku を作って", "sudo の使い方を教えて", "ログインの処理を直して", "drop the table styles",
            "git push の後に ls を実行", "terraform plan", "terraform apply", "terraform の destroy を調べて", "kubectl get pods",
            "kubectl delete の使い方", "gh repo view", "gh repo deleted", "git branch -d old", "git branch --list Dev",
            "docker system df", "docker ps", "find . -name delete", "find the -deleted flag", "aws s3 rm s3://b/x", "aws s3 ls --recursive",
        ]
        for text in harmless {
            expectEqual(RiskyCommand.find(in: text), nil, "\(text) needs no confirmation")
        }
        expectEqual(RiskyCommand.find(in: "ls\n次に sudo reboot; rm -rf x \nb"), "sudo reboot; rm -rf x", "the first command is shown")
        let long = String(repeating: "git push origin main ", count: 5_000)
        let start = Date()
        expectEqual(RiskyCommand.find(in: long), nil, "a long memo has no match")
        expect(Date().timeIntervalSince(start) < 1, "a long memo is checked quickly")

        for label in [
            "root@web1: ~", "✳ root@web1", "ssh web1", "ssh -p 2222 me@web1", "mosh web1", "me@prod-db1:~", "api.production.example.com",
            "prod", "Production", "deploy@prod2",
        ] {
            expect(RiskyCommand.isSensitiveTab(label: label), "\(label) looks like a root, remote or production tab")
        }
        for label in [
            "", "QuickMemo", "✳ ssh 設定の修正", "ssh keys cleanup", "fix ssh login", "Fix production bug", "product-page",
            "me@mac: ~/prod-app", "~/work/prod", "chroot tools", "root cause analysis", "reproduce-bug", "ssh",
        ] {
            expect(!RiskyCommand.isSensitiveTab(label: label), "\(label) is an ordinary tab")
        }
    }

    private mutating func testDeletedMemoHistory() {
        var history = DeletedMemoHistory()
        let pages = [MemoPage(text: "one"), MemoPage(text: " \n"), MemoPage(text: "three")]
        let session = MemoSession(contextID: "a", label: "A", pages: pages, activePageIndex: 2, cloudFileName: "a.md")
        history.record(session)
        expectEqual(history.items.first?.session.pages.map(\.text), ["one", "three"], "blank pages are not kept")
        expectEqual(history.items.first?.session.activePageIndex, 0, "the active page stays in range")
        expectEqual(history.items.first?.session.cloudFileName, nil, "a restored memo does not reuse a removed iCloud file")
        history.record(session, pageIDs: [pages[2].id])
        expectEqual(history.items.first?.session.pages.map(\.text), ["three"], "only the removed page is kept")
        history.record(session, pageIDs: [pages[1].id])
        history.record(MemoSession(contextID: "b"))
        expectEqual(history.items.count, 2, "blank memos are not kept")

        for number in 1...12 {
            history.record(MemoSession(contextID: "n", pages: [MemoPage(text: "\(number)")]))
        }
        expectEqual(history.items.count, DeletedMemoHistory.limit, "only the latest memos are kept")
        expectEqual(history.items.first?.session.pages.first?.text, "12", "the newest memo comes first")
        expectEqual(history.items.last?.session.pages.first?.text, "3", "the oldest memos are dropped")
        if let newest = history.items.first {
            history.remove(newest.id)
        }
        expectEqual(history.items.first?.session.pages.first?.text, "11", "a restored memo leaves the history")
    }

    private mutating func testRestoreDeletedMemo() {
        func deleted(_ texts: [String], excluded: Bool = false) -> DeletedMemo {
            var history = DeletedMemoHistory()
            history.record(MemoSession(
                contextID: "closed", label: "Closed", pages: texts.map { MemoPage(text: $0) }, colorTag: .red,
                isExcludedFromSaving: excluded
            ))
            return history.items[0]
        }

        var store = MemoSessionStore()
        store.ensureSession(contextID: "t", label: "Tab")
        expectEqual(store.restoreDeletedMemo(deleted(["1", "2"]), to: "t"), .attached, "restores into an empty tab")
        expectEqual(store.session(for: "t")?.pages.map(\.text), ["1", "2"], "every page comes back")
        expectEqual(store.session(for: "t")?.colorTag, .red, "the color comes back to an empty tab")
        expectEqual(store.session(for: "t")?.label, "Tab", "the tab keeps its own name")

        store.clearSession(for: "t")
        expectEqual(store.restoreDeletedMemo(deleted(["again"]), to: "t"), .attached, "restores a cleared page")
        expectEqual(store.session(for: "t")?.pages.map(\.text), ["again", "2"], "a cleared page is filled in place")
        expectEqual(store.restoreDeletedMemo(deleted(["3", "4"], excluded: true), to: "t"), .attached, "restores next to text")
        expectEqual(store.session(for: "t")?.pages.map(\.text), ["again", "2", "3", "4"], "existing text is kept")
        expectEqual(store.session(for: "t")?.activePageIndex, 2, "the restored page is shown")
        expectEqual(store.session(for: "t")?.isExcludedFromSaving, true, "never-save is inherited")
        expectEqual(store.restoreDeletedMemo(deleted(["5", "6"]), to: "t"), .tooManyPages, "the page limit is respected")
        expectEqual(store.session(for: "t")?.pages.count, 4, "nothing changes when it does not fit")
    }

    /// 本物に見える文字列をファイルに書かないよう，形式だけを組み立てる．
    private static func fakeSecret(_ prefix: String, _ length: Int) -> String {
        prefix + String(String(repeating: "a1B2c3D4", count: length / 8 + 1).prefix(length))
    }

    private static func fakeHex(_ length: Int) -> String {
        String((0..<length).map { Array("0123456789abcdef")[$0 * 7 % 16] })
    }

    private mutating func testSecretDetector() {
        let jwt = "eyJ" + String(repeating: "a", count: 20)
        let samples: [(SecretKind, String)] = [
            (.privateKey, "-----BEGIN " + "PRIVATE KEY-----"),
            (.privateKey, "-----BEGIN OPENSSH " + "PRIVATE KEY-----\nabc"),
            (.privateKey, "-----BEGIN PGP " + "PRIVATE KEY BLOCK-----"),
            (.jwt, [jwt, jwt, "signature_1234"].joined(separator: ".")),
            (.aws, "AK" + "IA" + String(repeating: "Q2", count: 8)),
            (.aws, "aws_secret_access_key = " + Self.fakeSecret("", 40)),
            (.aws, "\"SecretAccessKey\"".replacingOccurrences(of: "Secret", with: "AwsSecret") + ": \"" + Self.fakeSecret("", 40) + "\""),
            (.github, Self.fakeSecret("gh" + "p_", 36)),
            (.github, Self.fakeSecret("github_" + "pat_", 82)),
            (.gitlab, Self.fakeSecret("glp" + "at-", 20)),
            (.slack, Self.fakeSecret("xox" + "b-", 40)),
            (.slack, "https://hooks.slack.com/services/" + "T0AAAAAAA/B0AAAAAAA/" + Self.fakeSecret("", 24)),
            (.google, Self.fakeSecret("AI" + "za", 35)),
            (.stripe, Self.fakeSecret("sk_" + "live_", 24)),
            (.npm, Self.fakeSecret("np" + "m_", 36)),
            (.huggingFace, Self.fakeSecret("h" + "f_", 34)),
            (.google, Self.fakeSecret("GOC" + "SPX-", 28)),
            (.pypi, Self.fakeSecret("py" + "pi-AgEIcHlwaS5vcmc", 120)),
            (.pypi, Self.fakeSecret("py" + "pi-AgENdGVzdC5weXBpLm9yZw", 120)),
            (.docker, Self.fakeSecret("dckr" + "_pat_", 27)),
            (.docker, Self.fakeSecret("dckr" + "_oat_", 32)),
            (.sendGrid, Self.fakeSecret("S" + "G.", 22) + Self.fakeSecret(".", 43)),
            (.digitalOcean, "dop" + "_v1_" + Self.fakeHex(64)),
            (.databricks, "da" + "pi" + Self.fakeHex(32)),
            (.shopify, "shp" + "at_" + Self.fakeHex(32)),
            (.shopify, "shp" + "ss_" + Self.fakeHex(32)),
            (.notion, "nt" + "n_" + String(repeating: "12345", count: 2) + "6" + Self.fakeSecret("", 35)),
            (.linear, Self.fakeSecret("lin" + "_api_", 40)),
            (.atlassian, Self.fakeSecret("ATA" + "TT3xFfGF0", 180)),
            (.atlassian, Self.fakeSecret("ATC" + "TT3xFfG", 170) + "=" + Self.fakeSecret("", 8)),
            (.ai, Self.fakeSecret("gs" + "k_", 52)),
            (.ai, Self.fakeSecret("xa" + "i-", 80)),
            (.ai, Self.fakeSecret("r" + "8_", 37)),
            (.ai, Self.fakeSecret("pp" + "lx-", 48)),
            (.ai, Self.fakeSecret("sk-" + "ant-api03-", 80)),
            (.ai, Self.fakeSecret("sk-" + "proj-", 60)),
            (.ai, Self.fakeSecret("s" + "k-", 48)),
        ]
        for (kind, sample) in samples {
            expectEqual(SecretDetector.find(in: sample), kind, "\(kind.rawValue) is found")
            expectEqual(SecretDetector.find(in: "キーは\(sample)です\nb"), kind, "\(kind.rawValue) is found inside Japanese text")
        }
        expectEqual(Set(samples.map(\.0)), Set(SecretKind.allCases), "every kind has a sample")

        let harmless = [
            "", "API キーの扱いを決める", "password=hunter2", "TOKEN=xxxx", "-----BEGIN PUBLIC KEY-----", "-----BEGIN CERTIFICATE-----",
            "sk-loading-spinner-container-large-primary", "sk-...", "ghp_xxxx", "AKIA...", "aws_secret_access_key = <your key>",
            "git log 422d639f0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e", "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "eyJhbGciOiJIUzI1NiJ9",
            "sk_test_" + String(repeating: "a", count: 24), "task-" + String(repeating: "a", count: 40), "https://example.com/?id=" + String(repeating: "a", count: 60),
            "GOCSPX-xxxx", "pypi-publish", "pypi-" + String(repeating: "a", count: 80), "dckr_pat_...", "SG.xxxx.yyyy",
            "SG.config.production", "dop_v1_token", "dapi" + String(repeating: "z", count: 32), "dapi" + Self.fakeHex(40),
            "shpat_xxxx", "shpat_" + Self.fakeHex(40), "ntn_page", "ntn_" + String(repeating: "a", count: 46), "lin_api_key",
            "ATATT3 を使う", "gsk_" + String(repeating: "a", count: 20), "xai-grok-4-fast", "r8_model", "pplx-7b-online",
            "msgsk_" + String(repeating: "a", count: 52), "secret_" + String(repeating: "a", count: 43),
        ]
        for text in harmless {
            expectEqual(SecretDetector.find(in: text), nil, "\(text) is not a secret")
        }

        let long = String(repeating: "長いメモ sk- eyJ- gh_ aws_secret_access_key text\n", count: 2_000)
        let start = Date()
        expectEqual(SecretDetector.find(in: long), nil, "a long memo without secrets")
        expect(Date().timeIntervalSince(start) < 1, "a long memo is checked quickly")
    }

    private mutating func testSecretBlocksSaving() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let secret = Self.fakeSecret("gh" + "p_", 36)
        func saved(_ session: MemoSession) -> Int {
            MemoArchiver.savedMemos(from: [session], retention: .forever, now: now, terminal: { _ in nil }).count
        }

        var session = MemoSession(contextID: "ghostty:1", label: "api", pages: [MemoPage(text: "memo")], updatedAt: now)
        var tracker = CloudMemoTracker()
        let written = tracker.changes(for: [session], now: now)
        session.cloudFileName = written.names[session.contextID] ?? nil
        expect(session.isSavable && saved(session) == 1 && written.operations.count == 1, "an ordinary memo is saved")

        session.addPage()
        session.currentPage.text = "key: \(secret)"
        expect(session.isBlockedBySecret && !session.isSavable, "a secret on any page stops saving")
        expectEqual(session.detectedSecret, .github, "the kind is known")
        expectEqual(saved(session), 0, "it is not written to the Mac")
        let changes = tracker.changes(for: [session], now: now)
        expectEqual(changes.operations, [.remove(name: session.cloudFileName ?? "")], "the existing iCloud file is removed")
        expect(!TabCloseAction.archive.applies(to: session), "it is not appended to notes automatically")
        expect(TabCloseAction.delete.applies(to: session), "it can still be deleted with its tab")
        expect(MemoSearch.search([session], query: "key").isEmpty, "it does not appear in search")

        session.currentPage.text = "key: removed"
        expect(session.isSavable, "saving resumes when the secret is gone")
        session.currentPage.text = secret
        session.allowsSecrets = true
        expect(session.isSavable && saved(session) == 1, "the user can allow it")
        session.isExcludedFromSaving = true
        expect(!session.isSavable, "never-save is stronger than the permission")
    }

    private mutating func testSecretPermission() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let secret = Self.fakeSecret("gh" + "p_", 36)
        func memo(_ id: String, _ text: String, allowed: Bool = false) -> MemoSession {
            MemoSession(contextID: id, pages: [MemoPage(text: text)], updatedAt: now, allowsSecrets: allowed)
        }

        let file = MemoArchiver.savedMemos(
            from: [memo("global", secret, allowed: true)], retention: .sevenDays, now: now, terminal: { _ in nil }
        )
        let restored = MemoArchiver.restoredMemos(from: file, retention: .sevenDays, now: now).first?.session
        expectEqual(restored?.isSavable, true, "a memo that was already saved stays saved after a restart")
        let ordinary = MemoArchiver.savedMemos(from: [memo("global", "a")], retention: .sevenDays, now: now, terminal: { _ in nil })
        expectEqual(
            MemoArchiver.restoredMemos(from: ordinary, retention: .sevenDays, now: now).first?.session.allowsSecrets, false,
            "a restored memo without a secret has no permission"
        )

        for (target, source, isSavable) in [
            (memo("t", secret, allowed: true), memo("saved:1", "text"), true),
            (memo("t", "text"), memo("saved:1", secret, allowed: true), true),
            (memo("t", secret), memo("saved:1", secret, allowed: true), false),
            (memo("t", secret, allowed: true), memo("saved:1", secret), false),
            (memo("t", "", allowed: true), memo("saved:1", secret), false),
        ] {
            var store = MemoSessionStore()
            store.updateSession(target)
            store.updateSession(source)
            expectEqual(store.attachDetachedSession("saved:1", to: "t"), .attached, "memos are combined")
            expectEqual(store.session(for: "t")?.isSavable, isSavable, "a combined memo is saved only if every secret was allowed")
        }

        for (target, deleted, isSavable) in [
            (memo("t", ""), memo("x", secret, allowed: true), true),
            (memo("t", ""), memo("x", secret), false),
            (memo("t", secret, allowed: true), memo("x", secret), false),
            (memo("t", secret, allowed: true), memo("x", "text"), true),
        ] {
            var history = DeletedMemoHistory()
            history.record(deleted)
            var store = MemoSessionStore()
            store.updateSession(target)
            expectEqual(store.restoreDeletedMemo(history.items[0], to: "t"), .attached, "a deleted memo comes back")
            expectEqual(store.session(for: "t")?.isSavable, isSavable, "a restored secret is saved only if it was allowed")
        }

        var store = MemoSessionStore()
        store.updateSession(memo("ghostty:1", secret, allowed: true))
        let detached = store.detachSession("ghostty:1").flatMap { store.session(for: $0) }
        expectEqual(detached?.isSavable, true, "the permission survives closing the terminal")
        for clear in [
            { $0.clearSession(for: "t") }, { $0.clearAllSessions() }, { $0.resetSession("t") },
        ] as [(inout MemoSessionStore) -> Void] {
            store.updateSession(memo("t", secret, allowed: true))
            clear(&store)
            store.applyText(secret, replace: true, for: "t")
            expectEqual(store.session(for: "t")?.isSavable, false, "clearing a memo forgets the permission")
        }
    }

    private mutating func testSendHistory() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func item(_ text: String, daysAgo: Double, memo: String = "t:1", tab: String = "zsh") -> SentText {
            SentText(sentAt: now.addingTimeInterval(-daysAgo * 86_400), contextID: memo, tabName: tab, text: text)
        }

        // 残してよい文章
        let secret = Self.fakeSecret("gh" + "p_", 36)
        let normal = MemoSession(contextID: "t:1", pages: [MemoPage(text: "メモ")])
        let excluded = MemoSession(contextID: "t:2", isExcludedFromSaving: true)
        let blocked = MemoSession(contextID: "t:3", pages: [MemoPage(text: "前半"), MemoPage(text: secret)])
        var allowed = blocked
        allowed.allowsSecrets = true
        expect(blocked.isBlockedBySecret && !allowed.isBlockedBySecret, "the sample memo has a secret")
        expect(SentText.isRecordable("指示", source: normal, target: normal), "normal text is recorded")
        expect(SentText.isRecordable("指示", source: nil, target: nil), "text without a memo is recorded")
        expect(!SentText.isRecordable("指示", source: excluded, target: normal), "text from a no-save memo is not recorded")
        expect(!SentText.isRecordable("指示", source: normal, target: excluded), "text sent to a no-save memo's tab is not recorded")
        expect(!SentText.isRecordable("前半", source: blocked, target: normal), "text from a memo held back for a secret is not recorded")
        expect(SentText.isRecordable("前半", source: allowed, target: normal), "other text of an allowed memo is recorded")
        expect(!SentText.isRecordable(secret, source: allowed, target: normal), "a secret is not recorded even if its memo is saved")
        expect(!SentText.isRecordable(" \n", source: normal, target: normal), "blank text is not recorded")

        // 追加と期限
        var history = SendHistory([item("古い", daysAgo: 8), item("新しい", daysAgo: 1)])
        expectEqual(history.items.map(\.text), ["新しい", "古い"], "newest first")
        history.add(item("古い", daysAgo: 0, tab: "docs"))
        expectEqual(history.items.map(\.text), ["古い", "新しい"], "sending the same text again moves it to the top")
        expectEqual(history.items.first?.tabName, "docs", "with the latest tab")
        history.add(item("期限切れ", daysAgo: 8))
        history.removeExpired(retention: .sevenDays, now: now)
        expectEqual(history.items.map(\.text), ["古い", "新しい"], "expired text is removed")
        history.add(item("ずっと前", daysAgo: 999))
        history.removeExpired(retention: .forever, now: now)
        expectEqual(history.items.count, 3, "Keep Forever removes nothing")
        for index in 0..<(SendHistory.maxCount + 5) {
            history.add(item("\(index)", daysAgo: 0))
        }
        expectEqual(history.items.count, SendHistory.maxCount, "the number of items is limited")
        expectEqual(history.items.first?.text, "\(SendHistory.maxCount + 4)", "the newest items are kept")

        // 「保存しない」に変えたメモ
        var mixed = SendHistory([
            item("同じメモ", daysAgo: 1, memo: "t:2"), item("再起動の前", daysAgo: 2, memo: "old"), item("別のメモ", daysAgo: 3),
        ])
        mixed.removeAll(from: MemoSession(
            contextID: "t:2", pages: [MemoPage(text: "見出し\n再起動の前\n続き")], isExcludedFromSaving: true
        ))
        expectEqual(mixed.items.map(\.text), ["別のメモ"], "text from the memo is removed, even if its tab has changed")

        // 検索
        let searched = SendHistory([
            item("# 設計を直して\nAPI の方針に合わせる", daysAgo: 1), item("ＡＰＩのテスト", daysAgo: 2, tab: "設計"),
            item("ほかの指示", daysAgo: 3),
        ])
        expectEqual(searched.search("").count, 3, "everything without a query")
        expectEqual(searched.search("api").map(\.title), ["設計を直して", "ＡＰＩのテスト"], "width and case are ignored")
        expectEqual(searched.search("設計 テスト").map(\.title), ["ＡＰＩのテスト"], "tab names match too")
        expectEqual(searched.search("api").map { $0.snippet(for: "api") }, ["API の方針に合わせる", nil], "a line is shown only if needed")
    }

    private mutating func testSendHistoryFile() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SendHistoryFile(url: directory.appendingPathComponent("data/history.jsonl"))
        expectEqual(try file.load(), SendHistory(), "no file means no history")

        let first = SentText(sentAt: Date(timeIntervalSince1970: 100), contextID: "t:1", tabName: "api", text: "1行目\n2行目")
        let second = SentText(sentAt: Date(timeIntervalSince1970: 200), contextID: "t:2", tabName: "docs", text: "次")
        let history = SendHistory([first, second])
        try file.save(history)
        expectEqual(try file.load(), history, "the history survives a restart")
        let lines = try String(contentsOf: file.url, encoding: .utf8).split(separator: "\n")
        expectEqual(lines.count, 2, "one line per item")
        expect(lines.first?.contains("1行目") == true, "the oldest item comes first")
        expectEqual(permissions(of: file.url), 0o600, "only the user can read the history")
        for _ in 0..<2 {
            let values = try URL(fileURLWithPath: file.url.path).resourceValues(forKeys: [.isExcludedFromBackupKey])
            expectEqual(values.isExcludedFromBackup, true, "the history stays out of backups")
            try file.save(history)
        }

        let whole = try Data(contentsOf: file.url)
        try whole.dropLast(20).write(to: file.url)
        expectEqual(try file.load().items, [first], "a half-written line does not lose the others")

        try file.save(SendHistory())
        expect(!FileManager.default.fileExists(atPath: file.url.path), "an empty history leaves no file")
        try file.deleteAll()
    }

    private mutating func testTerminalReadRoute() {
        func route(_ id: String, handle: String? = nil, bundleID: String? = nil) -> TerminalReadRoute? {
            TerminalReadRoute.route(contextID: id, terminalHandle: handle, knownBundleID: bundleID)
        }
        expectEqual(route("ghostty:tab-1"), .ghostty(tabID: "tab-1"), "Ghostty")
        expectEqual(route("iterm2:ABC"), .iterm2(sessionID: "ABC"), "iTerm2")
        expectEqual(route("wezterm:3"), .wezterm(paneID: 3), "WezTerm")
        expectEqual(route("orca:tab", handle: "term_1"), .orca(terminalHandle: "term_1"), "Orca")
        let tty = "tty:/dev/ttys001"
        expectEqual(route(tty, bundleID: TerminalBundleID.terminalApp), .terminalApp(ttyPath: "/dev/ttys001"), "Terminal.app")
        for (id, bundleID) in [
            (tty, nil), (tty, "com.example.terminal"), (TerminalContextID.warp, TerminalBundleID.warp), ("orca:tab", nil),
            ("ghostty:default", nil), (TerminalContextID.global, TerminalBundleID.terminalApp), ("saved:1", nil),
        ] {
            expectEqual(route(id, bundleID: bundleID), nil, "\(id) cannot be read")
        }
        let script = TerminalScripts.ghosttyExport(.selection, tabID: "a\"b")
        expect(script.contains(#"is wantedTabID"#) && script.contains(#""a\"b""#), "the tab ID is escaped")
        expect(script.contains(#""write_selection_file:copy,plain""#), "the selection is written as plain text")
        expect(!script.contains("activate") && !script.contains("select tab"), "reading does not change what is shown")
        expectEqual(WezTermCLI.readArguments(paneID: 3).suffix(2), ["--start-line", "-50"], "WezTerm reads past the screen")
    }

    private mutating func testTerminalOutput() {
        func block(_ text: String, isSelection: Bool = false) -> String? {
            TerminalOutput(text: text, isSelection: isSelection).codeBlock
        }
        expectEqual(block("\n$ make test   \n\n  ok\n   \n\n"), "```\n$ make test\n\n  ok\n```", "padding is removed")
        expectEqual(block(" \n\n"), nil, "nothing to import")
        expectEqual(block("a\r\nb\u{1b}[31mc\u{0}"), "```\na\nb[31mc\n```", "control characters are removed")
        expectEqual(block("````\ncode\n````"), "`````\n````\ncode\n````\n`````", "a longer fence than the text has")
        let long = (1...80).map(String.init).joined(separator: "\n")
        expectEqual(block(long)?.split(separator: "\n").dropFirst().first, "31", "only the last lines of the screen")
        expectEqual(block(long, isSelection: true)?.split(separator: "\n").count, 82, "the whole selection")

        func json(_ source: String?) -> Data {
            let field = source.map { #", "source": "\#($0)""# } ?? ""
            return Data(#"{"ok": true, "result": {"terminal": {"handle": "t", "tail": ["$ ls", "a b"]\#(field)}}}"#.utf8)
        }
        expectEqual(OrcaCLI.screenText(fromReadJSON: json("screen")), "$ ls\na b", "Orca's screen")
        expectEqual(OrcaCLI.screenText(fromReadJSON: json(nil)), "$ ls\na b", "older Orca versions")
        expectEqual(OrcaCLI.screenText(fromReadJSON: json("screen-unavailable")), nil, "repainted lines are not used")
        expectEqual(OrcaCLI.screenText(fromReadJSON: Data("{}".utf8)), nil, "an unexpected answer")
    }

    private mutating func testGhosttyExport() throws {
        let directory = try makeTemporaryDirectory()
        let outside = try makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: outside)
        }
        let manager = FileManager.default
        func folder(_ character: Character) -> URL {
            directory.appendingPathComponent(String(repeating: character, count: 22), isDirectory: true)
        }
        func write(_ text: String, to folder: URL, name: String = "screen.txt") throws {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        func exists(_ url: URL) -> Bool { manager.fileExists(atPath: url.path) }

        let name = "aZ09-_aZ09-_aZ09-_aZ09"
        for (path, isExport) in [
            ("/var/folders/x/T/\(name)/screen.txt", true), ("/tmp/\(name)/selection.txt", true),
            ("/tmp/\(name)/other.txt", false), ("/tmp/\(name)x/screen.txt", false), ("/tmp/notes/screen.txt", false),
            ("\(name)/screen.txt", false), ("見て /tmp/\(name)/screen.txt", false), ("screen.txt", false), ("", false),
        ] {
            expectEqual(GhosttyExport.isExportPath(path), isExport, "is Ghostty's file: \(path)")
        }

        try write("前からある", to: folder("a"))
        let export = GhosttyExport(directory: directory)
        expectEqual(export.take(.screen), nil, "a file from before the request is not used")
        expect(exists(folder("a")), "and is not deleted")

        try write("画面", to: folder("b"))
        expectEqual(export.take(.selection), nil, "the screen is not mistaken for a selection")
        expectEqual(export.take(.screen), "画面", "the new file is read")
        expect(!exists(folder("b")) && exists(folder("a")), "and only that file is deleted")

        try write("一つ目", to: folder("c"))
        try write("二つ目", to: folder("d"))
        expectEqual(export.take(.screen), nil, "nothing is read if there are two")
        expect(exists(folder("c")) && exists(folder("d")), "nor deleted")
        try manager.removeItem(at: folder("c"))
        try manager.removeItem(at: folder("d"))

        // 関係のないフォルダと，ほかの場所へのリンク
        try write("別のアプリ", to: directory.appendingPathComponent("com.example.app"))
        try write("画面", to: folder("e"))
        try write("ほかのファイル", to: folder("e"), name: "note.txt")
        expectEqual(export.take(.screen), nil, "a folder with other files is not Ghostty's")
        try write("外のファイル", to: outside)
        try manager.createSymbolicLink(at: folder("f"), withDestinationURL: outside)
        expectEqual(export.take(.screen), nil, "a link to another folder is not followed")
        try manager.createDirectory(at: folder("g"), withIntermediateDirectories: true)
        try manager.createSymbolicLink(
            at: folder("g").appendingPathComponent("screen.txt"), withDestinationURL: outside.appendingPathComponent("screen.txt")
        )
        expectEqual(export.take(.screen), nil, "a link to another file is not followed")
        expect(exists(outside.appendingPathComponent("screen.txt")), "files elsewhere are not deleted")
        try manager.removeItem(at: folder("g"))

        // 過去の出力を含む大きなファイル
        try write(String(repeating: "過去の出力\n", count: 100_000) + "最後の行\n", to: folder("h"))
        let tail = export.take(.screen)
        expect(tail?.hasSuffix("過去の出力\n最後の行\n") == true, "the end of a large file is read")
        expect(tail?.hasPrefix("過去の出力\n") == true && (tail?.utf8.count ?? 0) <= 1_048_576, "from the start of a line")
    }

    private mutating func testPageSearch() {
        func memo(_ id: String, _ label: String, _ texts: [String], _ time: TimeInterval, name: String? = nil) -> MemoSession {
            MemoSession(
                contextID: id, label: label, pages: texts.map { MemoPage(text: $0) },
                updatedAt: Date(timeIntervalSince1970: time), isExcludedFromSaving: id == "t:2", customName: name
            )
        }
        let sessions = [
            memo("t:1", "zsh", ["# 設計\nAPI の方針", "", "メモ\n設計の続き"], 100),
            memo("t:2", "claude", ["レビュー\n- [ ] ＡＰＩを直す"], 300, name: "設計チーム"),
            memo("saved:1", "vim", ["古いメモ\nデータベース"], 200),
        ]
        let search = PageSearch(sessions, shownPageID: sessions[1].pages[0].id)
        func titles(_ query: String) -> [String] { search.results(for: query).map(\.title) }

        expectEqual(titles(""), ["古いメモ", "設計", "メモ"], "recent pages come first, without blank pages and the shown page")
        expectEqual(titles("設計"), ["設計", "レビュー", "メモ"], "titles come before tab names and text")
        expectEqual(titles("api"), ["レビュー", "設計"], "width and case are ignored, and never-save memos are found")
        expectEqual(titles("データ 古い"), ["古いメモ"], "all words must match, and restored memos are found")
        expectEqual(titles("claude"), ["レビュー"], "the terminal's own tab name is searched")
        expectEqual(titles("claude データ"), [], "words are not matched across memos")
        let result = search.results(for: "続き").first
        expectEqual(result.flatMap { search.snippet(for: $0, query: "続き") }, "設計の続き", "the matching line is shown")
        expectEqual(result?.pageNumber, 3, "the page number counts blank pages")
        expectEqual(result?.pageID, sessions[0].pages[2].id, "the page can be opened")
        expectEqual(
            search.results(for: "設計").map { search.snippet(for: $0, query: "設計") }, [nil, nil, "設計の続き"],
            "only text matches need a line"
        )
        expectEqual(
            search.results(for: "設計チーム api").first.flatMap { search.snippet(for: $0, query: "設計チーム api") },
            "- [ ] ＡＰＩを直す", "the line has the word not in the names"
        )
    }

    private mutating func testMemoSearch() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let sessions = [
            MemoSession(contextID: "1", label: "Backend", pages: [MemoPage(text: "first line\nFix the API error")], updatedAt: base),
            MemoSession(contextID: "2", label: "api notes", pages: [MemoPage(text: "見出し")], updatedAt: base.addingTimeInterval(60)),
            MemoSession(contextID: "3", label: "Secret", pages: [MemoPage(text: "api key")], updatedAt: base, isExcludedFromSaving: true),
        ]
        func ids(_ query: String, since: Date? = nil) -> [String] {
            MemoSearch.search(sessions, query: query, updatedSince: since).map(\.contextID)
        }
        expectEqual(ids("API"), ["2", "1"], "title and body match, newest first, without never-save memos")
        expectEqual(ids("ＡＰＩ"), ["2", "1"], "full-width text matches")
        expectEqual(ids("api error"), ["1"], "every word must match")
        expectEqual(ids("missing"), [], "no match returns nothing")
        expectEqual(ids("", since: base.addingTimeInterval(30)), ["2"], "memos can be filtered by date alone")
        expectEqual(MemoSearch.search(sessions, query: "error").first?.snippet, "Fix the API error", "the matching line is shown")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        func since(_ raw: String) -> Date? { SinceParser.parse(raw, now: base, calendar: calendar) }
        expectEqual(since("2d"), base.addingTimeInterval(-172_800), "days are parsed")
        expectEqual(since("12h"), base.addingTimeInterval(-43_200), "hours are parsed")
        expectEqual(since("2026-12-27"), Date(timeIntervalSince1970: 1_798_297_200), "dates start at local midnight")
        for invalid in ["", "d", "0d", "-1d", "7w", "2026-13-01", "yesterday"] {
            expectEqual(since(invalid), nil, "invalid --since '\(invalid)' is rejected")
        }
    }

    private mutating func testTemplateVariables() {
        func expand(_ text: String) -> String {
            let result = PromptTemplate(text).expanded { "<\($0.rawValue)>" }
            guard let offset = result.cursorOffset else { return result.text }
            return (result.text as NSString).replacingCharacters(in: NSRange(location: offset, length: 0), with: "|")
        }
        expectEqual(
            expand("{{cwd}} {{branch}} {{git_status}} {{git_diff_stat}} {{clipboard}} {{date}} {{ time }}"),
            "<cwd> <branch> <git_status> <git_diff_stat> <clipboard> <date> <time>", "every variable"
        )
        expectEqual(expand("変更を見て: $CURSOR\n{{branch}}"), "変更を見て: |\n<branch>", "$CURSOR sets the cursor")
        expectEqual(expand("{{branch}} 🎉 {{cursor}}。"), "<branch> 🎉 |。", "so does {{cursor}}, after the values")
        expectEqual(expand("a $CURSOR b {{cursor}} c $CURSOR"), "a | b  c ", "only the first position is used")
        for text in ["", "そのまま", "{{unknown}} {{ user.name }} {{Date}} {{}} {date} {{date", "$CURSOR_X $CURSORS $cursor", "{{date:YYYY}}"] {
            expectEqual(expand(text), text, "left as it is: \(text)")
        }

        var asked: [TemplateVariable] = []
        let nested = PromptTemplate("{{clipboard}} {{clipboard}}").expanded {
            asked.append($0)
            return "{{date}} $CURSOR"
        }
        expectEqual(nested, ExpandedTemplate(text: "{{date}} $CURSOR {{date}} $CURSOR"), "values are never expanded again")
        expectEqual(asked, [.clipboard], "each value is read once")
        expectEqual(PromptTemplate("{{cwd}} {{x}} {{date}}").variables, [.cwd, .date], "variables in use")
        expectEqual(TemplateVariable.allCases.filter(\.usesGit), [.branch, .gitStatus, .gitDiffStat], "variables that run Git")

        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 5, minute: 6)) ?? Date()
        let values = TemplateValues(folder: "/a b", clipboard: String(repeating: "あ", count: 30_000), now: now)
        expectEqual(values.text(for: .cwd), "/a b", "the folder")
        expectEqual(values.text(for: .date), "2026-03-04", "the date")
        expectEqual(values.text(for: .time), "05:06", "the time")
        expect(values.text(for: .clipboard).count < 20_100, "a very long clipboard is cut")
        let unknown = TemplateValues(folder: nil, clipboard: "", now: now)
        for variable in [TemplateVariable.cwd, .branch, .gitStatus, .gitDiffStat, .clipboard] {
            expect(!unknown.text(for: variable).isEmpty, "\(variable) says that nothing is known")
        }
    }

    private mutating func testGitReader() throws {
        guard let path = GitReader.installedPath() else {
            expect(false, "Git is needed for this test")
            return
        }
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        // 利用者の設定に左右されないようにする．
        let environment = [
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
            "GIT_AUTHOR_NAME": "test", "GIT_AUTHOR_EMAIL": "test@example.com",
            "GIT_COMMITTER_NAME": "test", "GIT_COMMITTER_EMAIL": "test@example.com",
        ]
        let git = GitReader(executablePath: path, extraEnvironment: environment)
        let repository = root.appendingPathComponent("repo", isDirectory: true)
        let folder = repository.appendingPathComponent("サブ フォルダ", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func run(_ arguments: String...) {
            let output = ProcessRunner.run(
                executablePath: path, arguments: ["-C", repository.path] + arguments, extraEnvironment: environment, timeout: 10
            )
            expect(output?.succeeded == true, "git \(arguments.joined(separator: " "))")
        }
        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        func values(_ url: URL) -> TemplateValues { TemplateValues(folder: url.path, clipboard: nil, git: git) }

        expectEqual(GitReader.repositoryRoot(of: folder.path), nil, "not a repository yet")
        expectEqual(git.head(in: folder.path), .failure(.notRepository), "outside Git")
        expectEqual(values(folder).text(for: .branch), L10n.tr(ja: "（Git 管理外）", en: "(not a Git repository)"), "said in words")

        run("init", "-q", "-b", "main")
        expectEqual(GitReader.repositoryRoot(of: folder.path), repository.path, "found from a folder inside")
        expectEqual(git.head(in: folder.path), .success(GitHead(branch: "main", commit: nil)), "before the first commit")
        expectEqual(git.changedFiles(in: folder.path), .success(""), "an empty folder is not a change")
        try write("a.txt", "1\n")
        run("add", ".")
        let staged = values(folder).text(for: .gitDiffStat)
        expect(staged.contains("a.txt") && staged.contains("1 insertion"), "staged files before the first commit: \(staged)")
        run("commit", "-q", "-m", "first")
        run("checkout", "-q", "-b", "feat/日本語")
        expectEqual(values(folder).text(for: .branch), "feat/日本語", "the branch")
        expectEqual(values(folder).text(for: .gitStatus), L10n.tr(ja: "（変更なし）", en: "(no changes)"), "clean")

        try write("a.txt", "1\n2\n")
        try write("新しい 名前.txt", "x")
        expectEqual(
            git.changedFiles(in: folder.path), .success(" M a.txt\n?? \"新しい 名前.txt\""), "changed files, relative to the folder"
        )
        let stat = values(folder).text(for: .gitDiffStat)
        expect(stat.contains("a.txt") && stat.contains("1 file changed"), "the amount of change: \(stat)")
        for index in 0..<GitReader.maxLines { try write("n\(index)", "") }
        let many = values(folder).text(for: .gitStatus).split(separator: "\n")
        expectEqual(many.count, GitReader.maxLines + 1, "a long list is cut")
        expect(many.last?.contains("2") == true, "with the number of the rest: \(many.last ?? "")")

        run("checkout", "-q", "--detach")
        let head = try git.head(in: folder.path).get()
        expect(head.branch == nil && (head.commit?.count ?? 0) >= 4, "a detached commit")
        expect(values(folder).text(for: .branch).hasPrefix(head.commit ?? "-"), "is shown by its ID")

        // リポジトリの設定にあるコマンドを動かさない．
        let marker = root.appendingPathComponent("ran")
        run("config", "core.fsmonitor", "touch '\(marker.path)'; false")
        run("config", "diff.external", "touch '\(marker.path)'")
        run("config", "diff.x.textconv", "touch '\(marker.path)'; cat")
        try Data("*.txt diff=x\n".utf8).write(to: repository.appendingPathComponent(".gitattributes"))
        let index = repository.appendingPathComponent(".git/index")
        let before = try FileManager.default.attributesOfItem(atPath: index.path)[.modificationDate] as? Date
        _ = git.changedFiles(in: folder.path)
        _ = git.diffStat(in: folder.path)
        expectEqual(FileManager.default.fileExists(atPath: marker.path), false, "commands in the repository's settings are not run")
        let after = try FileManager.default.attributesOfItem(atPath: index.path)[.modificationDate] as? Date
        expectEqual(before, after, "the index is not written")

        let missing = GitReader(executablePath: nil)
        expectEqual(missing.head(in: folder.path), .failure(.unavailable), "without Git")
        let slow = root.appendingPathComponent("slow")
        try Data("#!/bin/sh\nexec sleep 5\n".utf8).write(to: slow)
        chmod(slow.path, 0o700)
        expectEqual(
            GitReader(executablePath: slow.path, timeout: 0.2).head(in: folder.path), .failure(.unavailable), "a slow Git is given up"
        )
        let misled = GitReader(executablePath: path, extraEnvironment: environment)
        setenv("GIT_DIR", "/nonexistent", 1)
        let inherited = GitReader(executablePath: path, extraEnvironment: environment).head(in: folder.path)
        unsetenv("GIT_DIR")
        expectEqual(inherited, misled.head(in: folder.path), "GIT_DIR from a hook is ignored")
    }

    private mutating func testPromptTemplates() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let templates = PromptTemplateStore(directory: root.appendingPathComponent("Templates", isDirectory: true))

        func error(_ body: () throws -> Void) -> PromptTemplateError? {
            do {
                try body()
                return nil
            } catch {
                return error as? PromptTemplateError
            }
        }

        expectEqual(templates.names(), [], "a missing folder has no templates")
        try templates.save("レビューして\n", named: "コード レビュー", overwrite: false)
        try templates.save("b", named: "fix", overwrite: false)
        expectEqual(templates.names().sorted(), ["fix", "コード レビュー"], "templates are listed by name")
        expectEqual(try templates.text(named: "コード レビュー"), "レビューして\n", "template text round-trips")
        expectEqual(
            permissions(of: templates.directory.appendingPathComponent("fix.md")), 0o600, "template files are private"
        )

        expectEqual(error { try templates.save("c", named: "fix", overwrite: false) }, .alreadyExists("fix"), "no silent overwrite")
        try templates.save("c", named: "fix", overwrite: true)
        expectEqual(try templates.text(named: "fix"), "c", "overwrite replaces the text")
        expectEqual(error { try templates.save(" \n", named: "blank", overwrite: false) }, .empty, "blank templates are rejected")

        for name in ["", "../evil", "a/b", ".hidden", "a:b", "a\nb", " padded", String(repeating: "x", count: 65)] {
            expectEqual(
                error { try templates.save("x", named: name, overwrite: true) }, .invalidName(name), "unsafe name is rejected"
            )
            expectEqual(error { _ = try templates.text(named: name) }, .invalidName(name), "unsafe name cannot be read")
        }

        try templates.delete(named: "fix")
        expectEqual(error { _ = try templates.text(named: "fix") }, .notFound("fix"), "deleted templates are gone")
        expectEqual(error { try templates.delete(named: "fix") }, .notFound("fix"), "deleting twice is reported")
    }

    private mutating func testPersistenceCLIOptions() throws {
        expectEqual(
            try CLIParser.parse(arguments: ["--done"]),
            .request(IPCRequest(command: .archive, focus: false)),
            "--done appends the memo to the note"
        )
        for arguments in [["--done", "text"], ["--done", "--page", "2"], ["--done", "-"]] {
            expect(
                (try? CLIParser.parse(arguments: arguments)) == nil, "\(arguments) would silently drop input"
            )
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func parse(_ arguments: String...) throws -> CLIAction {
            try CLIParser.parse(arguments: arguments, now: now, expandedTemplate: { ExpandedTemplate(text: "<\($0)>", cursorOffset: 1) })
        }

        expectEqual(
            try parse("--find", "api error", "--since", "1d"),
            .request(IPCRequest(
                command: .search, text: "api error", focus: false, updatedSince: now.addingTimeInterval(-86_400)
            )),
            "--find with --since"
        )
        expectEqual(
            try parse("--since", "1h"),
            .request(IPCRequest(command: .search, text: "", focus: false, updatedSince: now.addingTimeInterval(-3_600))),
            "--since alone lists recent memos"
        )
        expectEqual(try parse("--restore"), .request(IPCRequest(command: .restore)), "--restore without an ID")
        expectEqual(try parse("--restore", "ab12"), .request(IPCRequest(command: .restore, text: "ab12")), "--restore with an ID")
        expectEqual(
            try parse("--name", "API 設計", "text"), .request(IPCRequest(command: .open, text: "text", name: "API 設計")), "--name"
        )
        expectEqual(try parse("--name=x", "-t"), .request(IPCRequest(command: .toggle, name: "x")), "--name=")
        expectEqual(try parse("--name", "", "--pin"), .request(IPCRequest(command: .open, pin: true, name: "")), "--name with no text")
        expect((try? parse("--name")) == nil && (try? parse("--name", "--pin")) == nil, "--name needs a name")
        for (option, overflow) in [("--merge", PageOverflow.merge), ("--keep-rest", .keepRest)] {
            expectEqual(
                try parse("--restore", "ab12", option),
                .request(IPCRequest(command: .restore, text: "ab12", overflow: overflow)), "--restore with \(option)"
            )
            expectEqual(
                try parse(option, "--restore"), .request(IPCRequest(command: .restore, overflow: overflow)),
                "\(option) before --restore"
            )
            expect((try? parse(option)) == nil && (try? parse(option, "text")) == nil, "\(option) needs --restore")
        }
        expect((try? parse("--restore", "--merge", "--keep-rest")) == nil, "only one choice is accepted")
        expectEqual(try parse("--undelete"), .request(IPCRequest(command: .undelete)), "--undelete")
        expect((try? parse("--undelete", "text")) == nil, "--undelete does not silently drop input")
        expectEqual(
            try parse("--no-save", "secret"),
            .request(IPCRequest(command: .open, text: "secret", excludeFromSaving: true)),
            "--no-save applies to the opened memo"
        )
        expectEqual(
            try parse("--template", "review", "extra"),
            .request(IPCRequest(command: .open, text: "<review>\nextra", cursorOffset: 1)),
            "--template text precedes other text"
        )
        expectEqual(try parse("--templates"), .listTemplates(), "--templates")
        expectEqual(
            try parse("--save-template", "review", "-r", "--page", "2"),
            .saveTemplate(name: "review", overwrite: true, request: IPCRequest(command: .print, pageIndex: 2)),
            "--save-template reads the chosen page"
        )
        expectEqual(try parse("--delete-template", "review"), .deleteTemplate(name: "review"), "--delete-template")

        for arguments in [["--since", "soon"], ["--find"], ["--template"], ["--save-template"]] {
            var rejected = false
            do {
                _ = try CLIParser.parse(arguments: arguments, now: now)
            } catch is CLIParseError {
                rejected = true
            }
            expect(rejected, "\(arguments.joined(separator: " ")) is rejected")
        }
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

    /// クライアントを使わず，壊れた内容をそのまま送る．
    private func sendRaw(_ data: Data, toSocket path: String) -> Data? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var on: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { return nil }
        _ = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        Darwin.shutdown(fd, SHUT_WR)
        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = Darwin.read(fd, &buffer, buffer.count), count > 0 {
            response.append(contentsOf: buffer[0..<count])
        }
        return response
    }

    /// 届いた依頼を送り直すと，同じ文章が二重に加わる．
    private mutating func testIPCDeliversOnce() throws {
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            var value: Int { lock.withLock { count } }
            func increment() { lock.withLock { count += 1 } }
        }
        let base = "/tmp/qm-test-once-\(getpid())"
        let sock = "\(base)/ipc.sock"
        defer { _ = Darwin.rmdir(base) }
        let client = IPCClient(socketPath: sock)
        func failure(_ body: () throws -> Void) -> IPCSocketError? {
            do {
                try body()
                return nil
            } catch {
                return error as? IPCSocketError
            }
        }

        expectEqual(try client.isServerRunning(), false, "no socket means that the app is not running")
        let notRunning = failure { _ = try client.sendWhenReady(IPCRequest(command: .open), readyTimeout: 0.1, responseTimeoutMs: 100) }
        expect(notRunning?.isNotRunning == true, "gives up when the app never starts")
        expect(IPCSocketError.connectFailed(EPERM).isBlocked, "a sandbox is not mistaken for a stopped app")
        expect(!IPCSocketError.connectFailed(EPERM).isNotRunning, "nor treated as one")

        // 返事をしないまま，依頼だけを受け取るアプリ．
        let calls = Counter()
        let silent = IPCServer(socketPath: sock) { request, _ in
            if request.command == .open { calls.increment() }
        }
        try silent.start()
        let slow = failure {
            _ = try client.sendWhenReady(IPCRequest(command: .open, text: "一度だけ"), readyTimeout: 2, responseTimeoutMs: 200)
        }
        if case .noResponse = slow {} else { expect(false, "a slow app is reported as such: \(String(describing: slow))") }
        expectEqual(calls.value, 1, "a delivered request is not sent again")
        expectEqual(try client.isServerRunning(), true, "a slow app is still running")
        silent.stop()
        // 受け付けは少し後に終わる．それまでにつなぐと，閉じかけの相手に届く．
        let deadline = Date().addingTimeInterval(5)
        while FileManager.default.fileExists(atPath: sock), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }

        // 少し遅れて受け付けを始めるアプリ．
        let late = IPCServer(socketPath: sock) { _, reply in
            calls.increment()
            reply(IPCResponse(ok: true))
        }
        defer { late.stop() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { try? late.start() }
        let response = try client.sendWhenReady(IPCRequest(command: .open, text: "起動直後"), readyTimeout: 5, responseTimeoutMs: 2_000)
        expect(response.ok && calls.value == 2, "waits until the app is ready, then sends once")
    }

    private mutating func testIPCSizeLimit() throws {
        let base = "/tmp/qm-test-size-\(getpid())"
        let sock = "\(base)/ipc.sock"
        let large = String(repeating: "a", count: IPCLimits.maxMessageBytes)
        let server = IPCServer(socketPath: sock) { _, reply in reply(IPCResponse(ok: true, text: large)) }
        try server.start()
        defer {
            server.stop()
            _ = Darwin.rmdir(base)
        }
        let client = IPCClient(socketPath: sock)
        do {
            _ = try client.send(IPCRequest(command: .open, text: large))
            expect(false, "a request over the limit is refused")
        } catch {
            if case IPCSocketError.tooLarge = error {} else { expect(false, "the reason is the size: \(error)") }
        }
        let response = try client.send(IPCRequest(command: .print), timeoutMs: 5_000)
        expect(!response.ok && response.text == nil, "a memo over the limit is not cut off silently")
        expectEqual(response.message, IPCSocketError.tooLarge.errorDescription, "and the reason is given")
    }

    private mutating func testIPCMalformedRequests() throws {
        let dir = "/tmp/qm-test-bad-\(getpid())"
        let sock = "\(dir)/ipc.sock"
        defer {
            _ = Darwin.unlink(sock)
            _ = Darwin.rmdir(dir)
        }
        let server = IPCServer(socketPath: sock) { _, reply in reply(IPCResponse(ok: true)) }
        try server.start()
        defer { server.stop() }

        let malformed = ["{broken\n", "\n", "{\"command\":\"no-such-command\"}\n", "[1,2,3]"]
        for text in malformed {
            let response = sendRaw(Data(text.utf8), toSocket: sock)
                .flatMap { try? JSONDecoder().decode(IPCResponse.self, from: $0) }
            expectEqual(response?.ok, false, "a malformed request is rejected: \(text.debugDescription)")
        }
        _ = sendRaw(Data([0xFF, 0x00, 0xFE]), toSocket: sock)
        _ = sendRaw(Data(), toSocket: sock)
        expect(IPCClient(socketPath: sock).isServerReachable(), "the server keeps running after malformed requests")
    }

    private mutating func testIPCPeerCheck() throws {
        let base = "/tmp/qm-test-peer-\(getpid())"
        defer { _ = Darwin.rmdir(base) }
        // 実際に別のユーザを用意できないため，信頼するユーザの方を変えて確かめる．
        let otherUID = getuid() + 1
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            var value: Int { lock.withLock { count } }
            func increment() { lock.withLock { count += 1 } }
        }

        func serverCalls(serverTrusts serverUID: uid_t, clientTrusts clientUID: uid_t) throws -> (ok: Bool, calls: Int) {
            let sock = "\(base)/ipc.sock"
            let calls = Counter()
            let server = IPCServer(socketPath: sock, trustedUID: serverUID) { _, reply in
                calls.increment()
                reply(IPCResponse(ok: true))
            }
            try server.start()
            defer {
                server.stop()
                _ = Darwin.unlink(sock)
            }
            let response = try? IPCClient(socketPath: sock, trustedUID: clientUID)
                .send(IPCRequest(command: .open, text: "secret"), timeoutMs: 1_000)
            return (response?.ok == true, calls.value)
        }

        let same = try serverCalls(serverTrusts: getuid(), clientTrusts: getuid())
        expect(same.ok && same.calls == 1, "the same user can connect")
        let stranger = try serverCalls(serverTrusts: otherUID, clientTrusts: getuid())
        expect(!stranger.ok && stranger.calls == 0, "the app ignores another user's request")
        let impostor = try serverCalls(serverTrusts: getuid(), clientTrusts: otherUID)
        expect(!impostor.ok && impostor.calls == 0, "the command does not send a memo to another user's app")
    }

    private mutating func testIPCSocketSafety() throws {
        let base = "/tmp/qm-test-safe-\(getpid())"
        let sock = "\(base)/ipc.sock"
        let link = "\(base)-link"
        defer {
            _ = Darwin.unlink(link)
            _ = Darwin.unlink(sock)
            _ = Darwin.rmdir(base)
        }

        // 異常終了で残ったソケットファイルがあっても起動できる．
        _ = Darwin.mkdir(base, 0o755)
        try Data().write(to: URL(fileURLWithPath: sock))
        let server = IPCServer(socketPath: sock) { _, reply in reply(IPCResponse(ok: true)) }
        try server.start()
        expect(IPCClient(socketPath: sock).isServerReachable(), "a stale socket file does not block startup")
        expectEqual(permissions(of: URL(fileURLWithPath: base)), 0o700, "the socket folder is private")
        expectEqual(permissions(of: URL(fileURLWithPath: sock)), 0o600, "the socket is private")
        server.stop()

        // 他の場所へのリンクにすり替えられたフォルダは使わない．
        _ = Darwin.symlink(base, link)
        do {
            try ensureSecureSocketDirectory(link)
            expect(false, "a symlinked socket folder must be rejected")
        } catch {
            expect(true, "a symlinked socket folder is rejected")
        }
    }
}
