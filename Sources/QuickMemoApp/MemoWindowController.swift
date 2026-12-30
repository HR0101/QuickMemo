import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class MemoTextView: NSTextView {
    var onEscapePressed: (() -> Void)?
    var onTextMutated: (() -> Void)?
    static let usualPlaceholder = L10n.tr(ja: "一時メモを入力…", en: "Quick temporary note…")
    /// 初めて送るまで表示する．手順どおりに試すと，接続と送信を確かめられる．
    static let firstStepsPlaceholder = L10n.tr(
        ja: "はじめに\n1. ここに「テスト」と入力\n2. ⌘↩ で，元のタブの入力欄に入ることを確認\n3. 入らないときは，ターミナルで m doctor を実行",
        en: "Getting started\n1. Type “test” here\n2. Press ⌘↩ and check that it appears in the tab’s input line\n3. If it does not, run m doctor in the terminal"
    )

    var placeholderText = usualPlaceholder {
        didSet { needsDisplay = true }
    }

    var placeholderAttributes: [NSAttributedString.Key: Any] = [:]
    var pasteboard = NSPasteboard.general
    /// メモのタブで作業しているフォルダ．ファイルを相対パスで表すために使う．
    var workingFolder: () -> String? = { nil }
    var images = PastedImageStore()
    var onImageSaveFailed: (() -> Void)?

    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]
    private static let upArrowKeyCode: UInt16 = 126
    private static let downArrowKeyCode: UInt16 = 125

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !hasMarkedText() {
            drawPlaceholder(placeholderText, attributes: placeholderAttributes)
        }
    }

    // NSTextView は cancelOperation を実装していないため，super を呼ぶと例外になる．
    override func cancelOperation(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if let scrollView = enclosingScrollView, scrollView.isFindBarVisible {
            scrollView.isFindBarVisible = false
            return
        }
        onEscapePressed?()
    }

    override func insertNewline(_ sender: Any?) {
        if !hasMarkedText(),
           let result = EditorTextHelpers.handleReturnAutoList(in: string, selectedRange: selectedRange())
        {
            replaceFullTextUndoably(result.newText, newSelection: result.newRange)
            return
        }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        if !hasMarkedText() {
            let result = EditorTextHelpers.indentLines(in: string, selectedRange: selectedRange(), indent: true)
            replaceFullTextUndoably(result.newText, newSelection: result.newRange)
            return
        }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if !hasMarkedText() {
            let result = EditorTextHelpers.indentLines(in: string, selectedRange: selectedRange(), indent: false)
            replaceFullTextUndoably(result.newText, newSelection: result.newRange)
            return
        }
        super.insertBacktab(sender)
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let isArrow = event.keyCode == Self.upArrowKeyCode || event.keyCode == Self.downArrowKeyCode
        guard isArrow, modifiers.subtracting(.shift) == .option, !hasMarkedText() else {
            super.keyDown(with: event)
            return
        }
        let isUp = event.keyCode == Self.upArrowKeyCode
        if modifiers.contains(.shift) {
            perform(MarkdownEditing.duplicateLines(in: string, selection: selectedRange(), up: isUp))
        } else if let edit = MarkdownEditing.moveLines(in: string, selection: selectedRange(), up: isUp) {
            perform(edit)
        }
    }

    /// 選択している文字に URL を貼り付けたときは，リンクにする．
    override func paste(_ sender: Any?) {
        if !hasMarkedText(), selectedRange().length > 0,
           let pasted = pasteboard.string(forType: .string),
           let edit = MarkdownEditing.link(pasting: pasted, in: string, selection: selectedRange())
        {
            perform(edit)
            return
        }
        if insertAttachment(from: pasteboard) {
            scrollRangeToVisible(selectedRange())
            return
        }
        super.paste(sender)
        convertPastedPath()
    }

    /// 画像だけをコピーしたときも，「ペースト」を選べるようにする．
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), attachmentType(in: pasteboard) != nil {
            return isEditable
        }
        return super.validateUserInterfaceItem(item)
    }

    // MARK: - ファイルと画像

    // 標準の動作では，ファイルは絶対パスになり，画像はドロップできない．

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        [.fileURL] + super.acceptableDragTypes + Self.imageTypes
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingEntered(sender)
        return attachmentType(in: sender.draggingPasteboard) == nil ? operation : .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingUpdated(sender)
        return attachmentType(in: sender.draggingPasteboard) == nil ? operation : .copy
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let isReady = super.prepareForDragOperation(sender)
        return isReady || attachmentType(in: sender.draggingPasteboard) != nil
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard attachmentType(in: sender.draggingPasteboard) != nil else {
            return super.performDragOperation(sender)
        }
        if hasMarkedText() {
            unmarkText()
        }
        let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        setSelectedRange(NSRange(location: index, length: 0))
        return insertAttachment(from: sender.draggingPasteboard)
    }

    /// ファイルか画像の種類．文字として扱うときは nil．
    /// 表計算の表などは文字と画像の両方を持つため，画像は文字がないときだけ使う．
    private func attachmentType(in pasteboard: NSPasteboard) -> NSPasteboard.PasteboardType? {
        let type = pasteboard.availableType(from: [.fileURL, .string] + Self.imageTypes)
        return type == .string ? nil : type
    }

    /// - Returns: 文字として扱うときは false．
    private func insertAttachment(from pasteboard: NSPasteboard) -> Bool {
        switch attachmentType(in: pasteboard) {
        case nil:
            return false
        case .fileURL?:
            let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
            insertFiles(pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? [])
        default:
            insertImage(from: pasteboard)
        }
        return true
    }

    private func insertFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let folder = workingFolder()
        do {
            insertReferences(try urls.map { url in
                FileReference.text(for: try images.keepingShortLivedFile(url).path, in: folder)
            })
        } catch {
            onImageSaveFailed?()
        }
    }

    /// 画像は埋め込まず，一時フォルダに保存した場所を書く．
    private func insertImage(from pasteboard: NSPasteboard) {
        let png = pasteboard.data(forType: .png)
            ?? pasteboard.data(forType: .tiff).flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
        do {
            guard let png else { throw CocoaError(.fileReadCorruptFile) }
            insertReferences([FileReference.text(for: try images.save(png).path, in: workingFolder())])
        } catch {
            onImageSaveFailed?()
        }
    }

    private func insertReferences(_ references: [String]) {
        if hasMarkedText() {
            unmarkText()
        }
        let range = selectedRange()
        let text = FileReference.insertion(of: references, in: string, at: range)
        perform(TextEdit(
            range: range, replacement: text, selection: NSRange(location: range.location + text.utf16.count, length: 0)
        ))
    }

    /// 作業フォルダの中のパスだけを貼り付けたときは，`@相対パス` に変える．⌘Z で元のパスに戻せるよう，貼り付けとは分ける．
    private func convertPastedPath() {
        guard !hasMarkedText(), let pasted = pasteboard.string(forType: .string), let folder = workingFolder(),
              let mention = FileReference.mention(forPastedPath: pasted, in: folder)
        else { return }
        let end = selectedRange().location
        let range = NSRange(location: end - pasted.utf16.count, length: pasted.utf16.count)
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.hasMarkedText(), range.location >= 0, self.selectedRange().location == end,
                  end <= (self.string as NSString).length, (self.string as NSString).substring(with: range) == pasted,
                  !MarkdownEditing.isCode(in: self.string, at: range)
            else { return }
            let remaining = (self.string as NSString).replacingCharacters(in: range, with: "")
            let text = FileReference.insertion(of: [mention], in: remaining, at: NSRange(location: range.location, length: 0))
            self.perform(TextEdit(
                range: range, replacement: text, selection: NSRange(location: range.location + text.utf16.count, length: 0)
            ))
        }
    }

    func toggle(_ mark: MarkdownMark) {
        guard !hasMarkedText(),
              let edit = MarkdownEditing.toggle(mark, in: string, selection: selectedRange())
        else { return }
        perform(edit)
    }

    /// 直前の入力とは別に，⌘Z 1 回で戻せるように書き換える．
    private func perform(_ edit: TextEdit) {
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        replaceCharacters(in: edit.range, with: edit.replacement)
        didChangeText()
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
    }

    override func mouseDown(with event: NSEvent) {
        if !hasMarkedText(),
           event.clickCount == 1,
           let layoutManager,
           let textContainer
        {
            let viewPoint = convert(event.locationInWindow, from: nil)
            let containerPoint = NSPoint(
                x: viewPoint.x - textContainerOrigin.x,
                y: viewPoint.y - textContainerOrigin.y
            )
            var fraction: CGFloat = 0
            let charIdx = layoutManager.characterIndex(
                for: containerPoint,
                in: textContainer,
                fractionOfDistanceBetweenInsertionPoints: &fraction
            )
            if let hit = EditorTextHelpers.toggleCheckboxIfHit(at: charIdx, in: string) {
                let glyphRange = layoutManager.glyphRange(forCharacterRange: hit.replaceRange, actualCharacterRange: nil)
                let boxRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                    .insetBy(dx: -4, dy: -3)
                if boxRect.contains(containerPoint) {
                    if shouldChangeText(in: hit.replaceRange, replacementString: hit.replacement) {
                        replaceCharacters(in: hit.replaceRange, with: hit.replacement)
                        didChangeText()
                        onTextMutated?()
                    }
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    /// 変わる部分だけを，直前の入力とは別に ⌘Z で戻せるように書き換える．
    /// - Parameter newSelection: 書き換えた後に選ぶ範囲．省略すると，カーソルを末尾に置く．
    func replaceFullTextUndoably(_ newText: String, newSelection: NSRange? = nil) {
        var didNotifyViaDelegate = true
        if let change = EditorTextHelpers.changedPart(from: string, to: newText) {
            breakUndoCoalescing()
            if shouldChangeText(in: change.range, replacementString: change.replacement) {
                replaceCharacters(in: change.range, with: change.replacement)
                didChangeText()
            } else {
                string = newText
                didNotifyViaDelegate = false
            }
        }
        let length = (string as NSString).length
        let selection = newSelection ?? NSRange(location: length, length: 0)
        let location = min(max(0, selection.location), length)
        setSelectedRange(NSRange(location: location, length: min(max(0, selection.length), length - location)))
        if !didNotifyViaDelegate {
            onTextMutated?()
        }
    }
}

@MainActor
final class MemoPanel: NSPanel {
    var onZoomInShortcut: (() -> Void)?
    var onSendToTerminalShortcut: ((Bool) -> Void)?
    var onSendNextShortcut: (() -> Void)?
    var onOrderOut: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func orderOut(_ sender: Any?) {
        onOrderOut?()
        super.orderOut(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Caps Lock（入力の切り替えにも使われる）やテンキーの印が付いていても，同じキー操作として扱う．
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == .command, event.charactersIgnoringModifiers == "=" {
            onZoomInShortcut?()
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            if flags == .command {
                onSendToTerminalShortcut?(false)
                return true
            }
            if flags == [.command, .shift] {
                onSendToTerminalShortcut?(true)
                return true
            }
            if flags == [.command, .option] {
                // 押し続けても，次の指示まで送らない．
                if !event.isARepeat {
                    onSendNextShortcut?()
                }
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// メモからターミナルへの送信．
struct TerminalSendRequest {
    var contextID: String?
    var terminalHandle: String?
    var text: OutgoingText
    var submit: Bool
    /// 送れた後も，続けて操作できるようにメモを前面に残すか．
    var staysInMemo: Bool
}

/// 一斉送信の送り先．
struct BroadcastTarget: Equatable {
    var contextID: String
    /// Orca の端末．
    var terminalHandle: String?
}

/// 複数のタブへ送った結果．どちらにも入っていないタブには，何も届いていない．
struct BroadcastOutcome: Equatable {
    var sent: Set<String> = []
    /// 貼り付けた後，実行するキーだけを押せなかったタブ．
    var pastedOnly: Set<String> = []

    var reached: Set<String> { sent.union(pastedOnly) }
}

@MainActor
final class MemoWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSMenuItemValidation {
    private static let headerHeight: CGFloat = 36
    private static let headerButtonSize: CGFloat = 22
    private static let pagePillSize = NSSize(width: 18, height: 18)
    /// 右上の知らせに入れる，タブの名前の長さ．
    private static let toastLabelLimit = 12
    private static let headerButtonSpacing: CGFloat = 4
    private static let headerFadeDuration: TimeInterval = 0.15
    /// 色ラベルや左右の余白など，ボタンとページ番号以外がヘッダで使う幅．
    private static let headerFixedWidth: CGFloat = 84
    private static let expandedMinSize = NSSize(width: 320, height: 180)
    private static let collapsedMinSize = NSSize(width: 320, height: 36)

    private let panel: MemoPanel
    private let textView: MemoTextView
    private let highlighter: MarkdownHighlighter
    private let scrollView: NSScrollView
    private let preview = MarkdownPreview()
    private let paper: MemoPaperView
    private let sentStateBar = SentStateBar()
    let sentStateTracker = SentStateTracker()
    private let separator: NSBox
    private let accentStrip: NSView
    private let colorButton: NSButton
    private let titleLabel: NSTextField
    private let pagesStack: NSStackView
    private let countLabel: NSTextField
    private let viewModeButton = NSButton()
    private let sendButton: NSButton
    private let finishButton: NSButton
    private let privacyButton: NSButton
    private let collapseButton: NSButton
    private let pinButton: NSButton
    private let copyButton: NSButton
    private let clearButton: NSButton
    private let shortcutsButton = NSButton()
    private let moreButton = NSButton()
    private let secretButton = NSButton()
    private let addPageButton = NSButton()

    private var store = MemoSessionStore()
    private var undoManagers: [UUID: UndoManager] = [:]
    private var deletedMemos = DeletedMemoHistory()
    private var isApplyingProgrammaticState = false
    private var fontSize = CGFloat(AppPreferences.shared.fontSize)
    /// 変換中に届き，確定を待っている，表示中のページへの文章．
    private var pendingCommandTexts: [CommandText] = []
    private static let newline = UInt16(UInt8(ascii: "\n"))

    private var style = MemoStyle(theme: .standard, colorTag: .none, isDark: false)
    private var appearanceObservation: NSKeyValueObservation?
    private var statusToastWorkItem: DispatchWorkItem?
    private var isSendingInstruction = false
    private var isBroadcasting = false
    private var isReadingTerminal = false
    /// 送り終えたが，日本語の変換中で完了の印を付けていない指示．
    private var unmarkedInstructions: [SentInstruction] = []
    private var loadedContextID: String?
    private var loadedPageID: UUID?
    /// 幅が足りないときは，文字数を出さない．
    private var hasRoomForCount = true
    private var isMouseInside = false
    private var isMoreMenuOpen = false

    private struct CommandText {
        var text: String
        var replace: Bool
    }

    private let onStateChanged: (() -> Void)?
    var isAppActive: () -> Bool = { NSApp.isActive }
    var pasteboard = NSPasteboard.general
    var onReturnFocusToTerminal: (() -> Void)?
    /// 指定したメモをノートへ追記してクリアする．
    var onFinishRequested: ((_ contextID: String) -> Result<URL, Error>)?
    /// 追記先のノートを開く．まだなければ false を返す．
    var onOpenNoteRequested: ((_ contextID: String) -> Result<Bool, Error>)?
    var onSendToTerminalRequested: ((
        _ request: TerminalSendRequest, _ completion: @escaping @MainActor (TerminalSendResult) -> Void
    ) -> Void)?
    /// クリップボードを使わずに送れる，開いているタブか．
    var canSendDirectly: ((_ contextID: String, _ terminalHandle: String?) -> Bool)?
    var onBroadcastRequested: ((
        _ text: String, _ targets: [BroadcastTarget], _ submit: Bool,
        _ completion: @escaping @MainActor (BroadcastOutcome) -> Void
    ) -> Void)?
    /// リポジトリごとの制約と却下案．
    var decisionKeeper: DecisionKeeper?
    var chooseDecisions: (DecisionPrompt) -> DecisionPrompt.Choice = { $0.ask() }
    var confirmDecisionDeletion: (Int) -> Bool = { DecisionPrompt.confirmDeletion(count: $0) }
    var chooseBroadcastTabs: (BroadcastPrompt) -> BroadcastPrompt.Choice = { $0.ask() }
    var reportBroadcastFailure: (BroadcastFailure) -> Void = { $0.makeAlert().runModal() }
    /// 元に戻しにくい操作を実行する前の確認．
    var confirmRiskySend: (SendWarning) -> SendWarning.Choice = { $0.ask() }
    /// パレットに加える，メニューバーだけにある操作．
    var onPaletteCommandsRequested: (() -> [PaletteCommand])?
    /// 送信履歴を受け取る．保存がオフで，履歴を残していないときは nil．
    var onSendHistoryRequested: (() -> SendHistory?)?
    /// 送った文章のうち，履歴に残してよいものを知らせる．
    var onTextSent: ((SentText) -> Void)?
    var onTerminalReadRequested: ((
        _ contextID: String, _ terminalHandle: String?, _ completion: @escaping @MainActor (TerminalReadResult) -> Void
    ) -> Void)?
    /// メモのタブで作業しているフォルダを調べる．
    var onWorkingFolderRequested: ((_ contextID: String) -> String?)?
    let palette = CommandPaletteController()
    let shortcutList = ShortcutListController()
    var askTabName: (TabNamePrompt) -> String? = { $0.ask() }
    var choosePageOverflow: (PageOverflowPrompt) -> PageOverflowPrompt.Choice = { $0.ask() }

    /// 設定画面を開く．表示するタブを指定しなければ，前回のタブを開く．
    var onSettingsRequested: ((SettingsTab?) -> Void)?

    @objc func showSettings() {
        onSettingsRequested?(nil)
    }

    @objc private func showHeaderSettings() {
        onSettingsRequested?(.display)
    }

    /// 設定画面や保存先の選択画面など，メモ以外のウインドウを操作しているか．
    private var isOtherWindowKey: Bool {
        palette.isShown || NSApp.keyWindow.map { $0 !== panel && $0 !== shortcutList.window } ?? false
    }

    /// 利用者が QuickMemo を使っているか．
    /// この間はターミナルに入力できないため，届いたコマンドは，AI やスクリプトが実行したものとみなす．
    private var isUserWorkingHere: Bool {
        isAppActive() && panel.isVisible
    }

    /// コマンドを受け取っても，画面を変えないか．
    /// - Parameter isTabViewed: コマンドを実行したタブを，利用者が見ているか．
    func keepsScreen(isTabViewed: Bool) -> Bool {
        isUserWorkingHere || !isTabViewed
    }

    /// 利用者がメモを操作しているか．
    private var isMemoFocused: Bool {
        NSApp.isActive && panel.isVisible && !isOtherWindowKey
    }

    var isWindowVisible: Bool {
        panel.isVisible
    }

    var activeContextID: String? {
        store.activeContextID
    }

    var hasTabMemo: Bool {
        store.hasTabMemo
    }

    /// 現在のタブを調べられないときに，以前のタブのメモを開いて別のタブへ送ってしまうのを防ぐ．
    func forgetActiveTab() {
        saveCurrentSessionUIState()
        store.activeContextID = nil
        onStateChanged?()
    }

    var isPrivacyModeOn: Bool {
        AppPreferences.shared.isPrivacyModeOn
    }

    /// オフにしたときは，前面のターミナルのメモが次の追従で表示される．
    func setPrivacyMode(_ isOn: Bool) {
        AppPreferences.shared.isPrivacyModeOn = isOn
        guard isOn else {
            onStateChanged?()
            return
        }
        let wasActive = NSApp.isActive
        hideTemporarily()
        if wasActive {
            onReturnFocusToTerminal?()
        }
    }

    @objc func turnOnPrivacyMode() {
        setPrivacyMode(true)
    }

    /// 席を離れたときに，設定されていればメモを隠す．戻っても，利用者が解除するまでは表示しない．
    func hideOnLock() {
        guard AppPreferences.shared.hidesOnLock, !isPrivacyModeOn else { return }
        setPrivacyMode(true)
    }

    func setExcludedFromCapture(_ isExcluded: Bool) {
        AppPreferences.shared.isExcludedFromCapture = isExcluded
        applyCaptureExclusion()
        onStateChanged?()
    }

    private func applyCaptureExclusion() {
        panel.sharingType = AppPreferences.shared.isExcludedFromCapture ? .none : .readOnly
    }

    var isPinned: Bool {
        guard let activeID = store.activeContextID, let session = store.session(for: activeID) else {
            return true
        }
        return session.isPinnedOnTop
    }

    var currentText: String {
        guard let activeID = store.activeContextID else { return "" }
        if activeID == loadedContextID {
            return textView.string
        }
        return store.session(for: activeID)?.currentPage.text ?? ""
    }

    func text(for contextID: String, pageIndexOneBased: Int? = nil) -> String {
        saveCurrentSessionUIState()
        guard let session = store.session(for: contextID) else { return "" }
        if let p = pageIndexOneBased {
            let idx = p - 1
            guard idx >= 0 && idx < session.pages.count else { return "" }
            return session.pages[idx].text
        }
        return session.currentPage.text
    }

    func allSessions() -> [MemoSession] {
        saveCurrentSessionUIState()
        return Array(store.sessions.values)
    }

    func sessionSnapshot(for contextID: String) -> MemoSession? {
        saveCurrentSessionUIState()
        return store.session(for: contextID)
    }

    /// 終わったメモを，全ページまとめて消す．閉じたタブのメモは，設定も含めて取り除く．
    /// - Parameter isRecoverable: 後から戻せるように控えるか．ノートに残したメモでは不要．
    func discardFinishedMemo(_ contextID: String, isTabClosed: Bool, isRecoverable: Bool) {
        saveCurrentSessionUIState()
        if let session = store.session(for: contextID) {
            if isRecoverable {
                deletedMemos.record(session)
            }
            for page in session.pages {
                undoManagers[page.id] = nil
            }
        }
        sentStateTracker.discardCapture(for: contextID)
        if isTabClosed {
            store.removeSession(contextID)
        } else {
            store.resetSession(contextID)
        }
        if loadedContextID == contextID {
            // 表示中の内容が，消したメモとして保存し直されるのを防ぐ．
            pendingCommandTexts = []
            loadedContextID = nil
            loadedPageID = nil
            let wasActive = isMemoFocused
            panel.orderOut(nil)
            if wasActive {
                onReturnFocusToTerminal?()
            }
        }
        onStateChanged?()
    }

    /// 画面に出しているメモは，編集していなくても使っているとみなし，保存の期限を数え直す．
    func extendShownMemo(retention: MemoRetention, now: Date = Date()) {
        guard panel.isVisible, var session = loadedContextID.flatMap({ store.session(for: $0) }),
              retention.isExpired(updatedAt: session.updatedAt, now: now)
        else { return }
        session.updatedAt = now
        store.updateSession(session)
    }

    // MARK: - 消したメモ

    var recentlyDeletedMemos: [DeletedMemo] {
        deletedMemos.items
    }

    /// 消したメモを，指定したタブへ戻して表示する．
    /// - Parameter id: 指定しなければ，最後に消したメモ．
    func restoreDeletedMemo(
        _ id: UUID? = nil,
        to contextID: String,
        label: String? = nil,
        terminalWindowFrame: NSRect? = nil,
        focus: Bool,
        inBackground: Bool = false
    ) -> MemoSessionStore.AttachResult {
        saveCurrentSessionUIState()
        let shownPageID = loadedPageID
        guard let memo = deletedMemos.items.first(where: { id == nil || $0.id == id }) else { return .notFound }
        let result = store.restoreDeletedMemo(memo, to: contextID)
        guard result == .attached else { return result }
        deletedMemos.remove(memo.id)
        if loadedContextID == contextID {
            // 表示中の古い内容で，戻したページを上書きしないようにする．
            loadedContextID = nil
            loadedPageID = nil
        }
        showMovedMemo(
            contextID, label: label, terminalWindowFrame: terminalWindowFrame, focus: focus, shownPageID: shownPageID,
            inBackground: inBackground
        )
        return result
    }

    /// 戻したメモを表示する．画面を変えないときは，そのタブへ移ったときに表示する．
    private func showMovedMemo(
        _ contextID: String, label: String?, terminalWindowFrame: NSRect?, focus: Bool, shownPageID: UUID?, inBackground: Bool
    ) {
        guard inBackground else {
            openSession(contextID: contextID, label: label, terminalWindowFrame: terminalWindowFrame, focus: focus)
            return
        }
        var session = store.ensureSession(contextID: contextID, label: label)
        session.isOpen = true
        // 利用者が見ているページは，戻したページに切り替えない．
        if let shownIndex = session.pages.firstIndex(where: { $0.id == shownPageID }) {
            session.activePageIndex = shownIndex
        }
        session.updatedAt = Date()
        store.updateSession(session)
        // 表示中のメモに戻したときは，その場で内容だけを入れ替える．
        if loadedContextID == nil, panel.isVisible {
            if let shown = store.activeContextID.flatMap({ store.session(for: $0) }) {
                loadSessionIntoUI(shown, terminalWindowFrame: terminalWindowFrame, moveCursorToEnd: false)
            } else {
                panel.orderOut(nil)
            }
        }
        onStateChanged?()
    }

    @objc func restoreLastDeletedMemo() {
        restoreDeletedMemoToCurrentTab(nil)
    }

    func restoreDeletedMemoToCurrentTab(_ id: UUID?) {
        let contextID = store.activeContextID ?? "global"
        if restoreDeletedMemo(id, to: contextID, focus: true) == .tooManyPages {
            NSSound.beep()
            showStatusToast(L10n.tr(ja: "最大\(MemoSession.maxPages)ページ", en: "Max \(MemoSession.maxPages) pages"))
        }
    }

    // MARK: - Header Items

    // MARK: - 秘密の情報

    /// 秘密の情報を見つけたために保存を止めている，表示中のメモ．保存先がなければ，知らせる必要もない．
    private var blockedSession: MemoSession? {
        let preferences = AppPreferences.shared
        let hasDestination = preferences.memoRetention.isEnabled || preferences.copiesToCloud || preferences.noteFolder != nil
        guard hasDestination, let session = loadedContextID.flatMap({ store.session(for: $0) }),
              session.isBlockedBySecret, !session.isExcludedFromSaving
        else { return nil }
        return session
    }

    /// 保存を止めている間は，右上に印を出し続ける．
    private func updateSecretWarning() {
        let secret = blockedSession?.detectedSecret
        guard secretButton.isHidden != (secret == nil) else { return }
        secretButton.isHidden = secret == nil
        updateHeaderFit()
        updateHeaderVisibility(animated: false)
        if secret != nil {
            showStatusToast(L10n.tr(ja: "秘密の情報のため保存しません", en: "Secret found: not saved"), color: style.warning)
        }
    }

    @objc private func showSecretMenu() {
        let position = NSPoint(x: 0, y: secretButton.isFlipped ? secretButton.bounds.maxY + 4 : -4)
        makeSecretMenu()?.popUp(positioning: nil, at: position, in: secretButton)
    }

    func makeSecretMenu() -> NSMenu? {
        guard let secret = blockedSession?.detectedSecret else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let lines = [
            L10n.tr(ja: "\(secret.displayName)を見つけたため，このメモを保存していません", en: "Not saved: found a \(secret.displayName)"),
            L10n.tr(ja: "QuickMemo を終了すると消えます", en: "It is gone when QuickMemo quits"),
        ]
        for line in lines {
            menu.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
        }
        menu.addItem(.separator())
        let preferences = AppPreferences.shared
        let isFullyEncrypted = preferences.encryptsMemos && !preferences.copiesToCloud && preferences.noteFolder == nil
        let allowItem = menu.addItem(
            withTitle: isFullyEncrypted
                ? L10n.tr(ja: "このメモを保存する", en: "Save This Memo Anyway")
                : L10n.tr(ja: "このメモを保存する（暗号化されません）", en: "Save This Memo Anyway (Not Encrypted)"),
            action: #selector(allowSavingSecrets),
            keyEquivalent: ""
        )
        allowItem.target = self
        return menu
    }

    @objc private func allowSavingSecrets() {
        guard let contextID = loadedContextID else { return }
        setExcludedFromSaving(false, for: contextID)
    }

    /// 右上に出す項目の設定や，保存先を変えた後に呼ぶ．
    func applyHeaderPreferences() {
        updateSecretWarning()
        if let session = loadedContextID.flatMap({ store.session(for: $0) }) {
            rebuildPagePills(for: session)
        }
        updateHeaderFit()
        updateSelectionStatus(text: textView.string)
        updateHeaderVisibility(animated: false)
    }

    private func headerButton(for item: HeaderItem) -> NSButton? {
        switch item {
        case .viewMode: return viewModeButton
        case .send: return sendButton
        case .finish: return finishButton
        case .copy: return copyButton
        case .pin: return pinButton
        case .collapse: return collapseButton
        case .privacy: return privacyButton
        case .clear: return clearButton
        case .shortcuts: return shortcutsButton
        case .addPage, .charCount: return nil
        }
    }

    private var isCollapsed: Bool {
        loadedContextID.flatMap { store.session(for: $0) }?.isCollapsed ?? false
    }

    /// 今の状態で使える項目か．
    private func isAvailable(_ item: HeaderItem) -> Bool {
        switch item {
        case .finish:
            return AppPreferences.shared.noteFolder != nil
        case .addPage:
            let pageCount = loadedContextID.flatMap { store.session(for: $0) }?.pages.count ?? 1
            return pageCount < MemoSession.maxPages
        default:
            return true
        }
    }

    private func isShownInHeader(_ item: HeaderItem) -> Bool {
        // 折りたたんだメモは，設定にかかわらず元に戻すボタンを出す．
        AppPreferences.shared.headerItems.contains(item) || (item == .collapse && isCollapsed)
    }

    /// 選んだ項目を出す．サブページが多く幅が足りないときは，優先度の低い項目から「⋯」のメニューへ移す．
    /// NSStackView の自動で外す機能は，幅を戻しても元に戻らないため使わない．
    private func updateHeaderFit() {
        let itemWidth = Self.headerButtonSize + Self.headerButtonSpacing
        let available = panel.frame.width - Self.headerFixedWidth - pagesStack.fittingSize.width
        // 「⋯」と，保存を止めている印は必ず出す．
        var used = secretButton.isHidden ? itemWidth : itemWidth * 2
        for item in HeaderItem.displayPriority {
            let isWanted = isShownInHeader(item) && isAvailable(item)
            if isWanted {
                used += itemWidth
            }
            let isShown = isWanted && used <= available
            if let button = headerButton(for: item) {
                button.isHidden = !isShown
            } else {
                hasRoomForCount = used + itemWidth <= available
            }
        }
        updateCountVisibility()
    }

    private func updateCountVisibility() {
        countLabel.isHidden = countLabel.stringValue.isEmpty || !hasRoomForCount
    }

    /// 設定に応じて，マウスを乗せている間だけボタンを出す．配置は変えず，透明にするだけにする．
    private func updateHeaderVisibility(animated: Bool) {
        let isShown = !AppPreferences.shared.showsHeaderOnHover || isMouseInside || isMoreMenuOpen || shortcutList.isShown
        let buttons = HeaderItem.allCases.compactMap(headerButton(for:)) + [moreButton, addPageButton]
        // 選択中の文字数と送信などの結果は，操作の手がかりになるため常に出す．
        let isCountFixed = !visibleSelection.isEmpty || statusToastWorkItem != nil
        var alphas: [(view: NSView, alpha: CGFloat)] = buttons.map { button in
            let isFixed = button === collapseButton && isCollapsed
            return (button, isShown || isFixed ? 1 : 0)
        }
        alphas.append((countLabel, isShown || isCountFixed ? 1 : 0))

        let isAnimated = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = isAnimated ? Self.headerFadeDuration : 0
            for (view, alpha) in alphas where view.alphaValue != alpha {
                view.animator().alphaValue = alpha
            }
        }
    }

    override func mouseEntered(with event: NSEvent) {
        isMouseInside = true
        updateHeaderVisibility(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isMouseInside = false
        updateHeaderVisibility(animated: true)
    }

    @objc private func showMoreMenu() {
        isMoreMenuOpen = true
        let position = NSPoint(x: 0, y: moreButton.isFlipped ? moreButton.bounds.maxY + 4 : -4)
        makeMoreMenu().popUp(positioning: nil, at: position, in: moreButton)
        isMoreMenuOpen = false
        refreshMouseInside()
    }

    /// メニューなどを開いていた間に動いた，マウスの位置を反映する．
    private func refreshMouseInside() {
        isMouseInside = panel.frame.contains(NSEvent.mouseLocation)
        updateHeaderVisibility(animated: true)
    }

    /// 右上に出していない項目と，出す項目を選ぶ設定への入口を並べる．
    func makeMoreMenu() -> NSMenu {
        let menu = NSMenu()
        if !SendQueue.pending(in: textView.string).isEmpty {
            let sendNextItem = menu.addItem(
                withTitle: L10n.tr(ja: "次の指示を送信して実行", en: "Send & Submit Next Item"),
                action: #selector(sendNextInstruction),
                keyEquivalent: "\r"
            )
            sendNextItem.keyEquivalentModifierMask = [.command, .option]
            sendNextItem.target = self
            menu.addItem(.separator())
        }
        for item in HeaderItem.allCases where isAvailable(item) {
            guard let command = menuCommand(for: item) else { continue }
            let isInHeader = headerButton(for: item).map { !$0.isHidden } ?? isShownInHeader(item)
            guard !isInHeader else { continue }
            if item == .clear {
                menu.addItem(.separator())
            }
            let menuItem = menu.addItem(withTitle: item.displayName, action: command.action, keyEquivalent: command.key)
            menuItem.keyEquivalentModifierMask = command.modifiers
            menuItem.target = self
        }
        if canExtractSelection {
            menu.addItem(makeExtractSelectionItem())
        }
        let pageMenu = makePageMenu()
        if !pageMenu.items.isEmpty {
            let pageItem = menu.addItem(
                withTitle: L10n.tr(ja: "このページを移動・結合", en: "Move or Merge This Page"), action: nil, keyEquivalent: ""
            )
            pageItem.submenu = pageMenu
        }
        let paletteItem = menu.addItem(
            withTitle: L10n.tr(ja: "メモと操作を検索…", en: "Search Memos and Commands…"),
            action: #selector(showPalette),
            keyEquivalent: "p"
        )
        paletteItem.keyEquivalentModifierMask = [.command, .shift]
        paletteItem.target = self
        let historyItem = menu.addItem(
            withTitle: L10n.tr(ja: "送信履歴…", en: "Send History…"), action: #selector(showSendHistory), keyEquivalent: "y"
        )
        historyItem.target = self
        let broadcastItem = menu.addItem(
            withTitle: L10n.tr(ja: "複数のタブへ送る…", en: "Send to Several Tabs…"),
            action: #selector(broadcastToTabs),
            keyEquivalent: ""
        )
        broadcastItem.target = self
        let importItem = menu.addItem(
            withTitle: L10n.tr(ja: "ターミナルの出力を取り込む", en: "Import Terminal Output"),
            action: #selector(importTerminalOutput),
            keyEquivalent: "i"
        )
        importItem.keyEquivalentModifierMask = [.command, .shift]
        importItem.target = self
        let renameItem = menu.addItem(
            withTitle: L10n.tr(ja: "タブの名前を変更…", en: "Rename This Tab…"), action: #selector(renameTab), keyEquivalent: ""
        )
        renameItem.target = self
        let hideFromAIItem = menu.addItem(
            withTitle: L10n.tr(ja: "このメモを AI に見せない", en: "Hide This Memo from AI"),
            action: #selector(toggleHiddenFromAI),
            keyEquivalent: ""
        )
        hideFromAIItem.state = loadedContextID.flatMap { store.session(for: $0) }?.isHiddenFromAI == true ? .on : .off
        hideFromAIItem.target = self
        if AppPreferences.shared.noteFolder != nil {
            menu.addItem(withTitle: Self.openNoteTitle, action: #selector(openNote), keyEquivalent: "").target = self
        }
        if !DecisionParser.entries(in: textView.string).isEmpty {
            menu.addItem(withTitle: Self.recordDecisionsTitle, action: #selector(recordDecisions), keyEquivalent: "").target = self
        }
        if decisionKeeper?.hasRecords == true {
            menu.addItem(withTitle: Self.showDecisionsTitle, action: #selector(showDecisions), keyEquivalent: "").target = self
        }
        if ChecklistTidy.hasCompleted(in: textView.string) {
            let completedItem = menu.addItem(
                withTitle: L10n.tr(ja: "完了した項目", en: "Completed Items"), action: nil, keyEquivalent: ""
            )
            completedItem.submenu = makeCompletedItemsMenu()
        }
        if !deletedMemos.items.isEmpty {
            let restoreItem = menu.addItem(
                withTitle: L10n.tr(ja: "消したメモを戻す", en: "Restore Deleted Memo"),
                action: #selector(restoreLastDeletedMemo),
                keyEquivalent: "t"
            )
            restoreItem.keyEquivalentModifierMask = [.command, .shift]
            restoreItem.target = self
        }
        if let last = menu.items.last, !last.isSeparatorItem {
            menu.addItem(.separator())
        }
        let settingsItem = menu.addItem(
            withTitle: L10n.tr(ja: "表示するボタンを選ぶ…", en: "Choose Buttons…"),
            action: #selector(showHeaderSettings),
            keyEquivalent: ""
        )
        settingsItem.target = self
        return menu
    }

    /// 今のページでできる操作だけを並べる．
    private func makePageMenu() -> NSMenu {
        let menu = NSMenu()
        guard let session = loadedContextID.flatMap({ store.session(for: $0) }) else { return menu }
        for (title, action, isAvailable) in [
            (L10n.tr(ja: "左へ移動", en: "Move Left"), #selector(movePageLeft), session.activePageIndex > 0),
            (
                L10n.tr(ja: "右へ移動", en: "Move Right"), #selector(movePageRight),
                session.activePageIndex < session.pages.count - 1
            ),
        ] where isAvailable {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        if session.activePageIndex > 0 {
            let mergeItem = menu.addItem(
                withTitle: L10n.tr(ja: "前のページの末尾に結合", en: "Append to the Previous Page"),
                action: #selector(mergePageIntoPrevious),
                keyEquivalent: ""
            )
            mergeItem.target = self
        }
        let destinations = store.summaries().filter {
            $0.contextID != session.contextID && !MemoArchiver.isDetached($0.contextID)
        }
        guard !destinations.isEmpty, !textView.string.allSatisfy(\.isWhitespace) else { return menu }
        if !menu.items.isEmpty {
            menu.addItem(.separator())
        }
        // 見出しは，動作のない項目として無効になる．
        menu.addItem(withTitle: L10n.tr(ja: "別のタブのメモへ移す", en: "Move to Another Tab's Memo"), action: nil, keyEquivalent: "")
        for summary in destinations {
            let item = menu.addItem(withTitle: summary.menuTitle, action: #selector(movePage(_:)), keyEquivalent: "")
            item.representedObject = summary.contextID
            item.indentationLevel = 1
            item.target = self
        }
        return menu
    }

    private func makeExtractSelectionItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: L10n.tr(ja: "選択範囲を新しいページに移す", en: "Move Selection to New Page"),
            action: #selector(extractSelectionToNewPage),
            keyEquivalent: ""
        )
        item.target = self
        return item
    }

    private func makeCompletedItemsMenu() -> NSMenu {
        let menu = NSMenu()
        let moveItem = menu.addItem(
            withTitle: L10n.tr(ja: "末尾へ移動", en: "Move to End"),
            action: #selector(moveCompletedItemsToEnd),
            keyEquivalent: "l"
        )
        moveItem.keyEquivalentModifierMask = [.command, .shift]
        moveItem.target = self
        let removeItem = menu.addItem(
            withTitle: L10n.tr(ja: "削除", en: "Delete"), action: #selector(removeCompletedItems), keyEquivalent: ""
        )
        removeItem.target = self
        return menu
    }

    private func menuCommand(
        for item: HeaderItem
    ) -> (action: Selector, key: String, modifiers: NSEvent.ModifierFlags)? {
        switch item {
        case .viewMode: return (#selector(toggleViewMode), "e", .command)
        case .send: return (#selector(sendToTerminalPasteOnly), "\r", .command)
        case .finish: return (#selector(finishMemo), "d", [.command, .shift])
        case .copy: return (#selector(copyAll), "c", [.command, .shift])
        case .addPage: return (#selector(addSubPage), "t", .command)
        case .pin: return (#selector(togglePin), "p", .command)
        case .collapse: return (#selector(toggleCollapse), "m", .command)
        case .privacy: return (#selector(turnOnPrivacyMode), "h", [.command, .shift])
        case .clear: return (#selector(clearMemo), "k", .command)
        case .shortcuts: return (#selector(toggleShortcutList), "/", .command)
        case .charCount: return nil
        }
    }

    @objc func finishMemo() {
        guard let contextID = store.activeContextID ?? loadedContextID,
              case .failure(let error)? = onFinishRequested?(contextID)
        else { return }
        activateCurrentApp()
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "メモを追記できませんでした．メモは残っています", en: "The memo was not appended. It has been kept")
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    static var openNoteTitle: String {
        L10n.tr(ja: "追記先のノートを開く", en: "Open the Note for This Memo")
    }

    @objc func openNote() {
        guard let contextID = store.activeContextID ?? loadedContextID, let result = onOpenNoteRequested?(contextID) else { return }
        switch result {
        case .success(true):
            break
        case .success(false):
            showNoteProblem(L10n.tr(ja: "ノートはまだありません", en: "There is no note yet"), detail: L10n.tr(
                ja: "「完了」でメモを追記すると作られます．", en: "It is created when you append a memo with Done."
            ))
        case .failure(let error):
            showNoteProblem(
                L10n.tr(ja: "ノートを開けませんでした", en: "The note could not be opened"), detail: error.localizedDescription
            )
        }
    }

    private func showNoteProblem(_ message: String, detail: String) {
        activateCurrentApp()
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }

    // MARK: - 制約と却下案

    static var recordDecisionsTitle: String {
        L10n.tr(ja: "制約と却下案を記録", en: "Record Constraints and Dead-Ends")
    }

    static var showDecisionsTitle: String {
        L10n.tr(ja: "記録した制約と却下案…", en: "Constraints and Dead-Ends…")
    }

    /// 選択範囲か表示中のページから，「制約: …」と「却下案: …」の行を記録する．
    @objc func recordDecisions() {
        guard let contextID = loadedContextID, let decisionKeeper, !textView.hasMarkedText() else { return }
        let selection = visibleSelection
        let entries = DecisionParser.entries(in: selection.isEmpty ? textView.string : selection)
        guard !entries.isEmpty else {
            showStatusToast(L10n.tr(ja: "「制約:」などの行がありません", en: "No “Constraint:” lines"))
            return
        }
        do {
            guard store.session(for: contextID)?.isExcludedFromSaving != true else { throw DecisionError.excludedMemo }
            let count = try decisionKeeper.record(entries, for: contextID)
            showStatusToast(count == 0
                ? L10n.tr(ja: "記録済みです", en: "Already recorded")
                : L10n.tr(ja: "\(count)件を記録しました", en: "Recorded \(count)"))
        } catch {
            showNoteProblem(L10n.tr(ja: "記録できませんでした", en: "Nothing was recorded"), detail: error.localizedDescription)
        }
    }

    /// タブで作業しているリポジトリの記録を見て，メモに加えるか，書き出すか，削除する．
    @objc func showDecisions() {
        guard let contextID = loadedContextID, let pageID = loadedPageID, let decisionKeeper, !textView.hasMarkedText() else {
            return
        }
        do {
            let listing = try decisionKeeper.listing(for: contextID)
            guard !listing.decisions.isEmpty else {
                showStatusToast(L10n.tr(ja: "このリポジトリの記録はありません", en: "Nothing recorded here"))
                return
            }
            let prompt = DecisionPrompt(repositoryName: listing.repositoryName, decisions: listing.decisions)
            switch chooseDecisions(prompt) {
            case .attach(let decisions):
                // 選んでいる間に表示が変わったときは，別のメモに書き込まない．
                guard loadedContextID == contextID, loadedPageID == pageID, let summary = DecisionSummary.text(for: decisions)
                else { return }
                insertBlock(summary)
                showStatusToast(L10n.tr(ja: "メモに加えました", en: "Added to the memo"))
            case .export(let decisions):
                let count = try decisionKeeper.export(decisions, for: contextID)
                showStatusToast(count == 0
                    ? L10n.tr(ja: "書き出し済みです", en: "Already exported")
                    : L10n.tr(ja: "\(count)件を書き出しました", en: "Exported \(count)"))
            case .delete(let decisions):
                guard !decisions.isEmpty, confirmDecisionDeletion(decisions.count) else { return }
                try decisionKeeper.remove(decisions, for: contextID)
                showStatusToast(L10n.tr(ja: "\(decisions.count)件を削除しました", en: "Deleted \(decisions.count)"))
            case .cancel:
                break
            }
        } catch {
            showNoteProblem(
                L10n.tr(ja: "制約と却下案を使えませんでした", en: "Constraints and dead-ends could not be used"),
                detail: error.localizedDescription
            )
        }
    }

    func addRestoredSessions(_ sessions: [MemoSession]) {
        for session in sessions where store.session(for: session.contextID) == nil {
            store.updateSession(session)
        }
        onStateChanged?()
    }

    func setCloudFileName(_ name: String?, for contextID: String) {
        store.setCloudFileName(name, for: contextID)
    }

    func setCloudDigest(_ digest: String, forFile name: String) {
        store.setCloudDigest(digest, forFile: name)
    }

    var detachedSessions: [MemoSession] {
        store.detachedSessions
    }

    /// 終了したターミナルのメモをタブから切り離す．
    func detachSessions(_ contextIDs: [String]) {
        saveCurrentSessionUIState()
        for contextID in contextIDs where !MemoArchiver.isTabIndependent(contextID) {
            let detachedID = store.detachSession(contextID)
            if store.activeContextID == contextID {
                store.activeContextID = detachedID
            }
            if loadedContextID == contextID {
                // 編集中に消えないよう，表示中のメモは新しい ID のまま表示を続ける．
                loadedContextID = detachedID
                if detachedID == nil {
                    loadedPageID = nil
                    panel.orderOut(nil)
                }
            }
        }
        onStateChanged?()
    }

    /// 復元したメモを指定したタブへ移して表示する．
    func attachDetachedSession(
        _ detachedID: String,
        to contextID: String,
        label: String?,
        terminalWindowFrame: NSRect? = nil,
        focus: Bool,
        overflow: PageOverflow = .refuse,
        inBackground: Bool = false
    ) -> MemoSessionStore.AttachResult {
        saveCurrentSessionUIState()
        let shownPageID = loadedPageID
        let previous = store.session(for: contextID)
        let result = store.attachDetachedSession(detachedID, to: contextID, overflow: overflow)
        guard result.isAttached else { return result }
        clearUndoOfChangedPages(since: previous)
        // 移動元や移動先を表示中のまま保存し直すと，移したページが古い内容に戻ってしまう．
        if loadedContextID == detachedID || loadedContextID == contextID {
            loadedContextID = nil
            loadedPageID = nil
        }
        showMovedMemo(
            contextID, label: label, terminalWindowFrame: terminalWindowFrame, focus: focus, shownPageID: shownPageID,
            inBackground: inBackground
        )
        return result
    }

    /// 一覧から選んだメモを開く．復元したメモはタブに結び付いていないため，現在のタブへ移して開く．
    func openSessionFromList(_ contextID: String) {
        if MemoArchiver.isDetached(contextID), let activeID = activeContextID, !MemoArchiver.isDetached(activeID) {
            openDetachedSession(contextID, in: activeID)
        } else {
            activateSessionFromMenu(contextID: contextID)
        }
    }

    // MARK: - ショートカットの一覧

    @objc func toggleShortcutList() {
        guard !shortcutList.isShown else {
            shortcutList.close()
            return
        }
        guard panel.isVisible, let menu = NSApp.mainMenu else { return }
        let columns = ShortcutGroup.columns(in: menu, hotkey: AppPreferences.shared.hotkey)
        shortcutList.show(columns, from: shortcutsButton.isHidden ? moreButton : shortcutsButton)
        updateHeaderVisibility(animated: true)
    }

    private func configureShortcutList() {
        shortcutList.onClose = { [weak self] in
            self?.refreshMouseInside()
        }
        panel.onOrderOut = { [weak self] in
            self?.shortcutList.close()
        }
    }

    /// 一覧を開いているときの Esc は，メモではなく一覧を閉じる．
    private func handleEscape() {
        if shortcutList.isShown {
            shortcutList.close()
        } else {
            closeCurrentSession()
        }
    }

    // MARK: - パレット

    @objc func showPalette() {
        guard !palette.isShown, let menu = NSApp.mainMenu else { return }
        shortcutList.close()
        saveCurrentSessionUIState()
        palette.show(over: panel, content: PaletteContent(
            pages: PageSearch(Array(store.sessions.values), shownPageID: loadedPageID),
            commands: PaletteCommand.available(in: menu, target: self) + (onPaletteCommandsRequested?() ?? []),
            history: onSendHistoryRequested?() ?? SendHistory()
        ))
    }

    @objc func showSendHistory() {
        guard !palette.isShown else { return }
        shortcutList.close()
        let history = onSendHistoryRequested?()
        palette.show(over: panel, content: PaletteContent(
            history: history ?? SendHistory(), isHistoryOnly: true, isHistoryOff: history == nil
        ))
    }

    /// ショートカットを押したときは理由を表示する操作も，今使えなければパレットには並べない．
    func isAvailableInPalette(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showPalette):
            return false
        case #selector(sendNextInstruction):
            return !SendQueue.pending(in: textView.string).isEmpty
        case #selector(recordDecisions):
            return !DecisionParser.entries(in: textView.string).isEmpty
        case #selector(moveCompletedItemsToEnd), #selector(removeCompletedItems):
            return ChecklistTidy.hasCompleted(in: textView.string)
        default:
            return validateMenuItem(item)
        }
    }

    private func configurePalette() {
        palette.onOpenPage = { [weak self] page in
            self?.openPage(page)
        }
        palette.onSendPage = { [weak self] page, submit in
            self?.sendPage(page, submit: submit)
        }
        palette.onInsertSent = { [weak self] item in
            self?.insertAtCursor(item.text)
        }
        palette.onResend = { [weak self] item, submit in
            self?.send(text: item.text, from: item.contextID, submit: submit)
        }
    }

    private func openPage(_ page: PageSearchResult) {
        if page.contextID != loadedContextID || !panel.isVisible {
            openSessionFromList(page.contextID)
        }
        // 復元したメモは，今のタブのメモに移っている．移さなかったときは，ページも切り替えない．
        guard var session = loadedContextID.flatMap({ store.session(for: $0) }),
              let index = session.pages.firstIndex(where: { $0.id == page.pageID }), index != session.activePageIndex
        else { return }
        saveCurrentSessionUIState()
        session = store.ensureSession(contextID: session.contextID)
        session.activePageIndex = index
        showChangedPages(of: session)
    }

    /// 見つけたページを，開かずに今のタブへ送る．
    private func sendPage(_ page: PageSearchResult, submit: Bool) {
        guard let text = store.session(for: page.contextID)?.pages.first(where: { $0.id == page.pageID })?.text else { return }
        send(text: text, from: page.contextID, submit: submit)
    }

    /// 復元したメモを指定したタブへ移して開く．入り切らないときは，どうするかを尋ねる．
    func openDetachedSession(_ detachedID: String, in contextID: String) {
        guard attachDetachedSession(detachedID, to: contextID, label: nil, focus: true) == .tooManyPages else { return }
        switch choosePageOverflow(PageOverflowPrompt(freePageCount: freePageCount(for: contextID))) {
        case .merge:
            _ = attachDetachedSession(detachedID, to: contextID, label: nil, focus: true, overflow: .merge)
        case .keepRest:
            _ = attachDetachedSession(detachedID, to: contextID, label: nil, focus: true, overflow: .keepRest)
        case .openSeparately:
            activateSessionFromMenu(contextID: detachedID)
        case .cancel:
            break
        }
    }

    /// 指定したタブに加えられるページの数．
    func freePageCount(for contextID: String) -> Int {
        store.session(for: contextID)?.freePageCount ?? MemoSession.maxPages
    }

    /// 編集画面を通さずに文章が変わったページでは，前の文章を前提にした取り消しができない．
    private func clearUndoOfChangedPages(since previous: MemoSession?) {
        guard let previous, let current = store.session(for: previous.contextID) else { return }
        let texts = Dictionary(uniqueKeysWithValues: previous.pages.map { ($0.id, $0.text) })
        for page in current.pages where texts[page.id].map({ $0 != page.text }) == true {
            undoManagers[page.id]?.removeAllActions()
        }
    }

    /// 利用者の指定か，秘密の情報を見つけたために，保存していないか．
    var isActiveSessionExcludedFromSaving: Bool {
        guard let session = store.activeContextID.flatMap({ store.session(for: $0) }) else { return false }
        return session.isExcludedFromSaving || session.isBlockedBySecret
    }

    /// - Parameter allowsFutureSecrets: 保存を許可するとき，これから書く秘密の情報も許可するか．
    func setExcludedFromSaving(_ excluded: Bool, for contextID: String? = nil, allowsFutureSecrets: Bool = false) {
        let targetID = contextID ?? store.activeContextID ?? "global"
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: targetID)
        session.isExcludedFromSaving = excluded
        session.allowsSecrets = !excluded && (allowsFutureSecrets || session.detectedSecret != nil)
        store.updateSession(session)
        updateSecretWarning()
        onStateChanged?()
    }

    /// 解除するコマンドは，AI も実行できるため作らない．
    @objc func toggleHiddenFromAI() {
        saveCurrentSessionUIState()
        guard var session = loadedContextID.flatMap({ store.session(for: $0) }) else { return }
        session.isHiddenFromAI.toggle()
        store.updateSession(session)
        showStatusToast(session.isHiddenFromAI
            ? L10n.tr(ja: "AI に見せません", en: "Hidden from AI")
            : L10n.tr(ja: "AI が読めます", en: "AI can read it"))
        onStateChanged?()
    }

    @objc func renameTab() {
        guard let session = loadedContextID.flatMap({ store.session(for: $0) }),
              let name = askTabName(TabNamePrompt(currentName: session.customName ?? "", automaticName: session.label))
        else { return }
        renameSession(name, for: session.contextID)
    }

    /// メモに使うタブの名前を付ける．空なら，ターミナルが付けた名前に戻す．
    func renameSession(_ rawName: String, for contextID: String) {
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: contextID)
        let name = MemoSession.normalizedName(rawName)
        guard session.customName != name else { return }
        session.customName = name
        session.updatedAt = Date()
        if AppPreferences.shared.copiesToCloud {
            // 次に書き出すときに，新しい名前のファイルに置き換える．
            session.cloudFileName = nil
            session.cloudDigest = nil
        }
        store.updateSession(session)
        if loadedContextID == contextID {
            updateHeader(for: session)
        }
        onStateChanged?()
    }

    /// テンプレートなどの文字列を，取り消し可能な形でカーソル位置に挿入する．
    func insertAtCursor(_ text: String) {
        if !panel.isVisible {
            reopenLastActiveOrDefault()
        }
        setViewMode(false)
        textView.insertText(text, replacementRange: textView.selectedRange())
        presentPanel(focus: true, moveCursorToEnd: false)
    }

    private func moveCursor(to location: Int) {
        let range = NSRange(location: min(max(0, location), (textView.string as NSString).length), length: 0)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    /// テンプレートの変数を置き換えて，カーソルの位置に挿入する．
    func insertTemplate(_ template: PromptTemplate) {
        if !panel.isVisible {
            reopenLastActiveOrDefault()
        }
        guard let contextID = loadedContextID, let pageID = loadedPageID else { return }
        let variables = template.variables
        let values = TemplateValues(
            folder: onWorkingFolderRequested?(contextID),
            clipboard: variables.contains(.clipboard) ? textView.pasteboard.string(forType: .string) : nil
        )
        guard variables.contains(where: \.usesGit) else {
            insertExpanded(template.expanded(values.text(for:)))
            return
        }
        let wasVisible = panel.isVisible
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let expanded = template.expanded(values.text(for:))
            DispatchQueue.main.async {
                guard let self else { return }
                // 調べる間に表示が変わったときは，別のメモに書き込まない．
                guard self.loadedContextID == contextID, self.loadedPageID == pageID, self.panel.isVisible == wasVisible,
                      !self.textView.hasMarkedText()
                else {
                    self.showStatusToast(L10n.tr(ja: "挿入を中止しました", en: "Insertion canceled"))
                    return
                }
                self.insertExpanded(expanded)
            }
        }
    }

    private func insertExpanded(_ template: ExpandedTemplate) {
        let start = textView.selectedRange().location
        insertAtCursor(template.text)
        if let offset = template.cursorOffset {
            moveCursor(to: start + offset)
        }
    }

    func sessionSummaries() -> [SessionSummary] {
        saveCurrentSessionUIState()
        return store.summaries()
    }

    func tabReports() -> [TabReport] {
        saveCurrentSessionUIState()
        return store.reports()
    }

    func answerForAI(contextID: String?) -> IPCResponse {
        saveCurrentSessionUIState()
        return store.answerForAI(contextID: contextID, isPrivacyModeOn: isPrivacyModeOn)
    }

    func refusalForAI(for contextID: String) -> String? {
        store.session(for: contextID)?.refusalForAI
    }

    func tabReport(for contextID: String, includesText: Bool, pageNumber: Int?) -> TabReport? {
        saveCurrentSessionUIState()
        return store.report(for: contextID, includesText: includesText, pageNumber: pageNumber)
    }

    init(onStateChanged: (() -> Void)? = nil) {
        self.onStateChanged = onStateChanged

        let initialRect = NSRect(origin: .zero, size: AppPreferences.shared.memoSize)
        self.panel = MemoPanel(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.textView = MemoTextView(frame: NSRect(x: 0, y: 0, width: 440, height: 284))
        self.highlighter = MarkdownHighlighter(textView: textView)
        if !AppPreferences.shared.hasSentText {
            textView.placeholderText = MemoTextView.firstStepsPlaceholder
        }
        self.scrollView = NSScrollView()
        self.paper = MemoPaperView(
            headerHeight: Self.headerHeight, editor: textView, preview: preview.textView, style: style
        )
        self.separator = NSBox()
        self.accentStrip = NSView()
        self.colorButton = NSButton()
        self.titleLabel = NSTextField(labelWithString: "Quick Memo")
        self.pagesStack = NSStackView()
        self.countLabel = NSTextField(labelWithString: L10n.charCount(0))
        self.sendButton = NSButton()
        self.finishButton = NSButton()
        self.privacyButton = NSButton()
        self.collapseButton = NSButton()
        self.pinButton = NSButton()
        self.copyButton = NSButton()
        self.clearButton = NSButton()

        super.init(window: panel)

        configureWindow()
        configureUI()
        configurePalette()
        configureShortcutList()
        applyTheme()
        applyOpacity(AppPreferences.shared.opacity, persist: false)
        applyCaptureExclusion()
        // 常に暗いテーマではウインドウの外観を固定するため，アプリ全体の外観を見る．
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.applyTheme() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureWindow() {
        panel.delegate = self
        panel.title = "Quick Memo"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.minSize = Self.expandedMinSize
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.onZoomInShortcut = { [weak self] in
            self?.increaseFontSize()
        }
        panel.onSendToTerminalShortcut = { [weak self] submit in
            self?.sendToTerminal(submit: submit)
        }
        panel.onSendNextShortcut = { [weak self] in
            self?.sendNextInstruction()
        }
    }

    private func configureUI() {
        let rootView = NSVisualEffectView()
        rootView.material = .windowBackground
        rootView.blendingMode = .behindWindow
        rootView.state = .active
        rootView.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = rootView

        accentStrip.wantsLayer = true
        accentStrip.isHidden = true
        accentStrip.translatesAutoresizingMaskIntoConstraints = false

        let headerView = NSView()
        headerView.translatesAutoresizingMaskIntoConstraints = false

        colorButton.isBordered = false
        colorButton.title = ""
        colorButton.wantsLayer = true
        colorButton.layer?.cornerRadius = 5
        colorButton.toolTip = L10n.tr(ja: "カラーラベルを切り替え (⌘1〜6)", en: "Cycle Color Tag (⌘1–6)")
        colorButton.setAccessibilityLabel(L10n.tr(ja: "カラーラベル", en: "Color Tag"))
        colorButton.target = self
        colorButton.action = #selector(cycleColorTag)
        colorButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            colorButton.widthAnchor.constraint(equalToConstant: 10),
            colorButton.heightAnchor.constraint(equalToConstant: 10),
        ])

        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        pagesStack.orientation = .horizontal
        pagesStack.alignment = .centerY
        pagesStack.spacing = 3
        pagesStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        pagesStack.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        // 幅が足りないときは，タイトル，文字数の順に縮める．
        countLabel.lineBreakMode = .byTruncatingTail
        countLabel.setContentCompressionResistancePriority(.defaultLow + 1, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        configureHeaderButton(
            viewModeButton,
            symbolName: "book",
            toolTip: "",
            action: #selector(toggleViewMode)
        )
        configureHeaderButton(
            sendButton,
            symbolName: "paperplane",
            toolTip: L10n.tr(ja: "ターミナルへ貼付 (⌘↩) / Enter送信 (⇧⌘↩)", en: "Paste to Terminal (⌘↩) / Submit (⇧⌘↩)"),
            action: #selector(handleSendButtonClick)
        )
        configureHeaderButton(
            finishButton,
            symbolName: "checkmark.circle",
            toolTip: L10n.tr(ja: "完了：ノートに追記してクリア (⇧⌘D)", en: "Done: Append to Notes and Clear (⇧⌘D)"),
            action: #selector(finishMemo)
        )
        configureHeaderButton(
            privacyButton,
            symbolName: "eye.slash",
            toolTip: L10n.tr(ja: "プライバシーモード: メモを隠す (⇧⌘H)", en: "Privacy Mode: Hide Memos (⇧⌘H)"),
            action: #selector(turnOnPrivacyMode)
        )
        configureHeaderButton(
            collapseButton,
            symbolName: "chevron.up",
            toolTip: L10n.tr(ja: "ミニバーに折りたたむ / 展開 (⌘M)", en: "Collapse / Expand Mini-Bar (⌘M)"),
            action: #selector(toggleCollapse)
        )
        configureHeaderButton(
            pinButton,
            symbolName: "pin.fill",
            toolTip: L10n.tr(ja: "常に最前面表示を切り替え (⌘P)", en: "Toggle Always on Top (⌘P)"),
            action: #selector(togglePin)
        )
        configureHeaderButton(
            copyButton,
            symbolName: "doc.on.doc",
            toolTip: L10n.tr(ja: "全文をコピー (⌘⇧C)", en: "Copy All (⌘⇧C)"),
            action: #selector(copyAll)
        )
        configureHeaderButton(
            clearButton,
            symbolName: "trash",
            toolTip: L10n.tr(ja: "このページをクリア (⌘K)", en: "Clear Current Page (⌘K)"),
            action: #selector(clearMemo)
        )
        configureHeaderButton(
            shortcutsButton,
            symbolName: "keyboard",
            toolTip: L10n.tr(ja: "ショートカット一覧 (⌘/)", en: "Keyboard Shortcuts (⌘/)"),
            action: #selector(toggleShortcutList)
        )
        configureHeaderButton(
            moreButton,
            symbolName: "ellipsis",
            toolTip: L10n.tr(ja: "その他の操作", en: "More"),
            action: #selector(showMoreMenu)
        )
        configureHeaderButton(
            secretButton,
            symbolName: "exclamationmark.shield",
            toolTip: L10n.tr(ja: "秘密の情報を見つけたため，保存していません", en: "Not saved because a secret was found"),
            action: #selector(showSecretMenu)
        )
        secretButton.isHidden = true
        configureAddPageButton()

        let buttonStack = NSStackView(views: [
            countLabel, secretButton, shortcutsButton, viewModeButton, finishButton, privacyButton, collapseButton, pinButton,
            clearButton, copyButton, sendButton, moreButton,
        ])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = Self.headerButtonSpacing
        buttonStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        buttonStack.translatesAutoresizingMaskIntoConstraints = false

        headerView.addSubview(colorButton)
        headerView.addSubview(titleLabel)
        headerView.addSubview(pagesStack)
        headerView.addSubview(buttonStack)

        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        textView.delegate = self
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 440, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 14, height: 12)
        textView.onEscapePressed = { [weak self] in
            self?.handleEscape()
        }
        textView.onTextMutated = { [weak self] in
            self?.handleEditorDidChange()
        }
        // 書式のない編集画面は，登録しない限りドロップを受け取らない．
        textView.registerForDraggedTypes(textView.acceptableDragTypes)
        textView.workingFolder = { [weak self] in
            guard let self, let contextID = self.loadedContextID else { return nil }
            return self.onWorkingFolderRequested?(contextID)
        }
        textView.onImageSaveFailed = { [weak self] in
            self?.showStatusToast(L10n.tr(ja: "ファイルを保存できませんでした", en: "Couldn't save the file"))
        }

        scrollView.documentView = textView

        sentStateBar.onDismiss = { [weak self] in
            guard let self, let contextID = self.loadedContextID else { return }
            self.setSentState(nil, for: contextID)
        }

        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.isHidden = true
        preview.textView.delegate = self
        preview.textView.undoManagerProvider = { [weak self] in
            self?.textView.undoManager
        }
        preview.textView.onEscapePressed = { [weak self] in
            self?.handleEscape()
        }
        preview.textView.onCheckboxClicked = { [weak self] offset in
            self?.toggleCheckbox(at: offset)
        }
        preview.textView.onLinkClicked = { url in
            NSWorkspace.shared.open(url)
        }

        paper.translatesAutoresizingMaskIntoConstraints = false
        paper.follow(scrollView)
        paper.follow(preview)

        rootView.addSubview(paper)
        rootView.addSubview(headerView)
        rootView.addSubview(accentStrip)
        rootView.addSubview(separator)
        rootView.addSubview(scrollView)
        rootView.addSubview(preview)
        rootView.addSubview(sentStateBar)

        NSLayoutConstraint.activate([
            paper.topAnchor.constraint(equalTo: rootView.topAnchor),
            paper.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            paper.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            paper.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            accentStrip.topAnchor.constraint(equalTo: rootView.topAnchor),
            accentStrip.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            accentStrip.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            accentStrip.heightAnchor.constraint(equalToConstant: 2.5),

            headerView.topAnchor.constraint(equalTo: rootView.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            colorButton.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 40),
            colorButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: colorButton.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            pagesStack.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            pagesStack.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            buttonStack.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -10),
            buttonStack.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            buttonStack.leadingAnchor.constraint(greaterThanOrEqualTo: pagesStack.trailingAnchor, constant: 6),

            separator.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: sentStateBar.topAnchor),

            sentStateBar.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            sentStateBar.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            sentStateBar.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            preview.topAnchor.constraint(equalTo: scrollView.topAnchor),
            preview.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
        ])

        rootView.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self
        ))
        applyHeaderPreferences()
    }

    private func configureHeaderButton(
        _ button: NSButton,
        symbolName: String,
        toolTip: String,
        action: Selector
    ) {
        button.bezelStyle = .accessoryBarAction
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip)
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        button.toolTip = toolTip
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Self.headerButtonSize),
            button.heightAnchor.constraint(equalToConstant: Self.headerButtonSize),
        ])
    }

    private func applyEditorBaseFormatting() {
        let font = style.typeface.font(size: fontSize)
        let paragraphStyle = style.paragraphStyle(fontSize: fontSize)

        textView.font = font
        textView.textColor = style.ink
        textView.insertionPointColor = style.accent
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: style.ink,
            .paragraphStyle: paragraphStyle,
        ]
        textView.placeholderAttributes = style.placeholderAttributes(fontSize: fontSize)
        highlighter.setLook(style: style, fontSize: fontSize)
        textView.needsDisplay = true
        paper.update(style: style, fontSize: fontSize)
    }

    // MARK: - Theme

    /// テーマか外観が変わったときに呼ぶ．
    func applyTheme() {
        let session = loadedContextID.flatMap { store.session(for: $0) }
        resolveStyle(for: session?.colorTag ?? .none)
        applyEditorBaseFormatting()
        refreshPreview()
        applyHeaderColors(for: session)
    }

    /// 文字の色も変わるため，メモを表示し直す前に呼ぶ．
    private func resolveStyle(for colorTag: MemoColorTag) {
        style = MemoStyle(
            theme: AppPreferences.shared.theme, colorTag: colorTag, isDark: NSApp.effectiveAppearance.isDark
        )
        panel.appearance = style.appearance
    }

    private func applyHeaderColors(for session: MemoSession?) {
        titleLabel.textColor = style.secondaryInk
        sentStateBar.apply(style)
        for button in [sendButton, finishButton, privacyButton, copyButton, clearButton, shortcutsButton, moreButton] {
            button.contentTintColor = style.secondaryInk
        }
        secretButton.contentTintColor = style.warning
        addPageButton.contentTintColor = style.faintInk
        updateSelectionStatus(text: textView.string)
        updateLabelColors()
        if let session {
            updateHeaderLines(isCollapsed: session.isCollapsed)
            updateViewModeButton(isViewMode: session.isViewMode)
            updatePinAppearance(isPinned: session.isPinnedOnTop)
            updateCollapseAppearance(isCollapsed: session.isCollapsed)
            rebuildPagePills(for: session)
        }
    }

    private func updateHeaderLines(isCollapsed: Bool) {
        // テーマの紙では，上部のボタンの部分も同じ紙でつなげる．
        separator.isHidden = isCollapsed || style.paper != nil
        // 見出しの下の線でラベルを表すテーマでは，その線が見えないときだけ上端に線を出す．
        let isLabelShownElsewhere = !style.showsLabelStrip || (style.headerLine != nil && !isCollapsed)
        accentStrip.isHidden = style.label == nil || isLabelShownElsewhere
    }

    // MARK: - Session Management

    func openSession(
        contextID: String,
        label: String?,
        terminalHandle: String? = nil,
        terminalWindowFrame: NSRect?,
        text: String? = nil,
        replace: Bool = false,
        pin: Bool? = nil,
        pageIndexOneBased: Int? = nil,
        colorTag: MemoColorTag? = nil,
        cursorOffset: Int? = nil,
        focus: Bool = true
    ) {
        saveCurrentSessionUIState()
        store.activeContextID = contextID

        var session = store.ensureSession(contextID: contextID, label: label)
        session.isOpen = true
        session.isCollapsed = false
        if let terminalHandle, !terminalHandle.isEmpty {
            session.terminalHandle = terminalHandle
        }
        if let pin {
            session.isPinnedOnTop = pin
        }
        if let pageIndexOneBased {
            session.selectPage(oneBased: pageIndexOneBased)
        }
        if let colorTag {
            session.colorTag = colorTag
        }
        if cursorOffset != nil {
            session.isViewMode = false
        }
        session.updatedAt = Date()
        store.updateSession(session)

        loadSessionIntoUI(
            session,
            terminalWindowFrame: terminalWindowFrame,
            moveCursorToEnd: true
        )

        if let text, !text.isEmpty {
            applyIncomingTextToLoadedSession(text, replace: replace)
        }

        presentPanel(focus: focus, moveCursorToEnd: true)
        if let text, let cursorOffset {
            // 文章は，メモの末尾に加えられている．
            let start = (textView.string as NSString).length - text.utf16.count
            moveCursor(to: start + cursorOffset)
        }
        onStateChanged?()
    }

    /// コマンドの内容をメモに加える．利用者が QuickMemo を使っている間と，コマンドを実行したタブを見ていないときは，
    /// 表示中のメモとカーソルを変えない．
    /// - Returns: 画面を変えずに加えたときは true．
    @discardableResult
    func openSessionFromCommand(
        contextID: String,
        label: String?,
        terminalHandle: String? = nil,
        terminalWindowFrame: NSRect?,
        text: String? = nil,
        replace: Bool = false,
        pin: Bool? = nil,
        pageIndexOneBased: Int? = nil,
        colorTag: MemoColorTag? = nil,
        cursorOffset: Int? = nil,
        focus: Bool = true,
        isTabViewed: Bool = true
    ) -> Bool {
        guard keepsScreen(isTabViewed: isTabViewed) else {
            openSession(
                contextID: contextID,
                label: label,
                terminalHandle: terminalHandle,
                terminalWindowFrame: terminalWindowFrame,
                text: text,
                replace: replace,
                pin: pin,
                pageIndexOneBased: pageIndexOneBased,
                colorTag: colorTag,
                cursorOffset: cursorOffset,
                focus: focus
            )
            return false
        }

        saveCurrentSessionUIState()
        let isShown = contextID == loadedContextID
        var session = store.ensureSession(contextID: contextID, label: label)
        session.isOpen = true
        if let terminalHandle, !terminalHandle.isEmpty { session.terminalHandle = terminalHandle }
        if let pin { session.isPinnedOnTop = pin }
        if let colorTag { session.colorTag = colorTag }
        let shownPageIndex = session.activePageIndex
        if let pageIndexOneBased { session.selectPage(oneBased: pageIndexOneBased) }
        let targetPageIndex = session.activePageIndex
        if isShown {
            session.activePageIndex = shownPageIndex
        } else {
            session.isCollapsed = false
        }

        let newText = text.flatMap { $0.isEmpty ? nil : CommandText(text: $0, replace: replace) }
        let isShownPage = isShown && session.pages[targetPageIndex].id == loadedPageID
        if let newText, !isShownPage {
            session.pages[targetPageIndex].text = Self.applying([newText], to: session.pages[targetPageIndex].text)
            if replace { undoManagers[session.pages[targetPageIndex].id]?.removeAllActions() }
        }
        session.updatedAt = Date()
        store.updateSession(session)

        if isShown {
            panel.level = session.isPinnedOnTop ? .floating : .normal
            if colorTag != nil { applyTheme() } else { applyHeaderColors(for: session) }
            updateHeader(for: session)
        }
        if let newText, isShownPage {
            pendingCommandTexts.append(newText)
            addPendingCommandTexts()
            saveCurrentSessionUIState()
        }
        onStateChanged?()
        return true
    }

    private static func applying(_ additions: [CommandText], to text: String) -> String {
        additions.reduce(into: MemoBuffer(text: text)) { $0.applyText($1.text, replace: $1.replace) }.text
    }

    /// 編集中のページの文章．変換の確定を待っている文章も含める．
    private var editedText: String {
        pendingCommandTexts.isEmpty ? textView.string : Self.applying(pendingCommandTexts, to: textView.string)
    }

    /// 待っていた文章を，カーソルの位置と表示している場所を変えずに加える．
    private func addPendingCommandTexts() {
        guard !pendingCommandTexts.isEmpty, !textView.hasMarkedText() else { return }
        let oldLength = (textView.string as NSString).length
        let newText = editedText
        let isAppending = !pendingCommandTexts.contains(where: \.replace)
        // 書き換えたときの保存で，同じ文章を二重に加えないように，先に空にする．
        pendingCommandTexts = []
        textView.breakUndoCoalescing()
        let end = NSRange(location: oldLength, length: 0)
        let addition = isAppending ? (newText as NSString).substring(from: oldLength) : nil
        if let addition, textView.shouldChangeText(in: end, replacementString: addition) {
            let selection = textView.selectedRange()
            let origin = scrollView.contentView.bounds.origin
            textView.replaceCharacters(in: end, with: addition)
            textView.didChangeText()
            textView.setSelectedRange(selection)
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        } else {
            textView.replaceFullTextUndoably(newText)
        }
        textView.breakUndoCoalescing()
    }

    func switchToTerminalContext(
        contextID: String,
        label: String,
        terminalHandle: String? = nil,
        terminalWindowFrame: NSRect?
    ) {
        saveCurrentSessionUIState()
        store.activeContextID = contextID

        guard var session = store.session(for: contextID) else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            onStateChanged?()
            return
        }

        var modified = false
        if !label.isEmpty && session.label != label {
            session.label = label
            modified = true
        }
        if let terminalHandle, !terminalHandle.isEmpty && session.terminalHandle != terminalHandle {
            session.terminalHandle = terminalHandle
            modified = true
        }
        if modified {
            store.updateSession(session)
        }

        if session.isOpen && isPrivacyModeOn {
            // 表示しない間は，追従のたびに画面を作り直さない．
        } else if session.isOpen {
            let needsReload = loadedContextID != contextID || loadedPageID != session.currentPage.id || !panel.isVisible
            if needsReload {
                loadSessionIntoUI(
                    session,
                    terminalWindowFrame: terminalWindowFrame,
                    moveCursorToEnd: false
                )
                presentPanel(focus: false, moveCursorToEnd: false)
            } else {
                updateHeader(for: session)
            }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
        onStateChanged?()
    }

    func updateLabel(_ label: String, for contextID: String) {
        store.updateLabel(label, for: contextID)
        if contextID == store.activeContextID, let session = store.session(for: contextID) {
            updateHeader(for: session)
        }
        onStateChanged?()
    }

    /// - Returns: 画面を変えずに加えたときは true．
    @discardableResult
    func toggleSession(
        contextID: String,
        label: String?,
        terminalHandle: String? = nil,
        terminalWindowFrame: NSRect?,
        text: String? = nil,
        replace: Bool = false,
        pin: Bool? = nil,
        pageIndexOneBased: Int? = nil,
        colorTag: MemoColorTag? = nil,
        cursorOffset: Int? = nil,
        focus: Bool = true,
        isTabViewed: Bool = true
    ) -> Bool {
        if contextID == store.activeContextID && panel.isVisible && (text?.isEmpty ?? true) {
            closeCurrentSession()
            return false
        } else {
            return openSessionFromCommand(
                contextID: contextID,
                label: label,
                terminalHandle: terminalHandle,
                terminalWindowFrame: terminalWindowFrame,
                text: text,
                replace: replace,
                pin: pin,
                pageIndexOneBased: pageIndexOneBased,
                colorTag: colorTag,
                cursorOffset: cursorOffset,
                focus: focus,
                isTabViewed: isTabViewed
            )
        }
    }

    func hideTemporarily() {
        palette.close()
        saveCurrentSessionUIState()
        if panel.isVisible {
            panel.orderOut(nil)
        }
        onStateChanged?()
    }

    func closeCurrentSession() {
        closeSession(store.activeContextID)
    }

    private func closeSession(_ contextID: String?) {
        palette.close()
        saveCurrentSessionUIState()
        if let contextID {
            store.setOpen(false, for: contextID)
        }
        if panel.isVisible {
            panel.orderOut(nil)
        }
        if NSApp.isActive {
            onReturnFocusToTerminal?()
        }
        onStateChanged?()
    }

    func hideSession(contextID: String) {
        // 別のタブへ移った後も，前のタブのメモは読み込んだままになっている．
        if contextID == loadedContextID && panel.isVisible {
            closeSession(contextID)
        } else {
            store.setOpen(false, for: contextID)
            onStateChanged?()
        }
    }

    /// - Returns: 続けてメモを開くときに，画面を変えなかった場合は true．
    @discardableResult
    func clearSession(
        contextID: String,
        pageIndexOneBased: Int? = nil,
        showWindow: Bool,
        focus: Bool,
        label: String?,
        terminalWindowFrame: NSRect?,
        isTabViewed: Bool = true
    ) -> Bool {
        saveCurrentSessionUIState()
        var isKeptInBackground = false
        if let pageIndexOneBased, var session = store.session(for: contextID) {
            let idx = pageIndexOneBased - 1
            if idx >= 0 && idx < session.pages.count {
                let pageID = session.pages[idx].id
                deletedMemos.record(session, pageIDs: [pageID])
                session.pages[idx].text = ""
                session.pages[idx].selectedLocation = 0
                session.pages[idx].selectedLength = 0
                session.resetSecretPermission()
                if idx == session.activePageIndex { session.isViewMode = false }
                session.updatedAt = Date()
                store.updateSession(session)
                if contextID == loadedContextID && pageID == loadedPageID {
                    emptyEditor()
                    showContent(for: session)
                } else {
                    undoManagers[pageID]?.removeAllActions()
                }
            }
        } else if contextID == loadedContextID {
            clearCurrentPage(of: contextID)
        } else {
            if let existing = store.session(for: contextID) {
                deletedMemos.record(existing, pageIDs: [existing.currentPage.id])
                undoManagers[existing.currentPage.id]?.removeAllActions()
            }
            store.clearSession(for: contextID)
        }
        if showWindow {
            isKeptInBackground = openSessionFromCommand(
                contextID: contextID,
                label: label,
                terminalWindowFrame: terminalWindowFrame,
                pageIndexOneBased: pageIndexOneBased,
                focus: focus,
                isTabViewed: isTabViewed
            )
        }
        onStateChanged?()
        return isKeptInBackground
    }

    /// `--page` で指定したページがないときの説明．ほかのページに作用しないように，先に確かめる．
    func missingPageMessage(_ pageNumber: Int?, for contextID: String) -> String? {
        guard let pageNumber, let count = store.session(for: contextID)?.pages.count, pageNumber > count else { return nil }
        return L10n.tr(
            ja: "ページ\(pageNumber)はありません（このメモは\(count)ページです）",
            en: "There is no page \(pageNumber) (this memo has \(count))"
        )
    }

    func clearAllSessions() {
        saveCurrentSessionUIState()
        // 使っていたタブのメモを，最初に戻せるようにする．
        let isOlder: (MemoSession, MemoSession) -> Bool = { [activeID = store.activeContextID] lhs, rhs in
            if lhs.contextID == activeID || rhs.contextID == activeID { return rhs.contextID == activeID }
            return lhs.updatedAt < rhs.updatedAt
        }
        for session in store.sessions.values.sorted(by: isOlder) {
            deletedMemos.record(session)
        }
        store.clearAllSessions()
        undoManagers.values.forEach { $0.removeAllActions() }
        if let activeID = loadedContextID, let session = store.session(for: activeID) {
            isApplyingProgrammaticState = true
            pendingCommandTexts = []
            textView.string = ""
            isApplyingProgrammaticState = false
            showContent(for: session)
            updateHeader(for: session)
        }
        onStateChanged?()
    }

    func reopenLastActiveOrDefault() {
        let targetID = store.activeContextID ?? "global"
        let existing = store.session(for: targetID)
        // コマンドで開いた直後にも呼ばれるため，表示中ならカーソルを動かさない．
        if panel.isVisible, loadedContextID == targetID, existing?.isCollapsed == false {
            presentPanel(focus: true, moveCursorToEnd: false)
            return
        }
        openSession(
            contextID: targetID,
            label: existing?.label ?? "Quick Memo",
            terminalHandle: existing?.terminalHandle,
            terminalWindowFrame: nil,
            focus: true
        )
    }

    func activateSessionFromMenu(contextID: String) {
        let existing = store.session(for: contextID)
        openSession(
            contextID: contextID,
            label: existing?.label,
            terminalHandle: existing?.terminalHandle,
            terminalWindowFrame: nil,
            focus: true
        )
    }

    func handleGlobalHotkey() {
        guard !isPrivacyModeOn else {
            NSSound.beep()
            return
        }
        if isMemoFocused {
            onReturnFocusToTerminal?()
            return
        }
        if let activeID = store.activeContextID, let existing = store.session(for: activeID) {
            openSession(
                contextID: activeID,
                label: existing.label,
                terminalHandle: existing.terminalHandle,
                terminalWindowFrame: nil,
                focus: true
            )
        } else {
            reopenLastActiveOrDefault()
        }
    }

    func setPinned(_ pinned: Bool, for contextID: String? = nil) {
        let targetID = contextID ?? store.activeContextID ?? "global"
        var session = store.ensureSession(contextID: targetID)
        session.isPinnedOnTop = pinned
        store.updateSession(session)

        if targetID == store.activeContextID {
            panel.level = pinned ? .floating : .normal
            updatePinAppearance(isPinned: pinned)
        }
        onStateChanged?()
    }

    func setColorTag(_ color: MemoColorTag, for contextID: String? = nil) {
        let targetID = contextID ?? store.activeContextID ?? "global"
        var session = store.ensureSession(contextID: targetID)
        session.colorTag = color
        store.updateSession(session)

        if targetID == store.activeContextID {
            applyTheme()
        }
        onStateChanged?()
    }

    func copySessionText(contextID: String? = nil, pageIndexOneBased: Int? = nil) -> String {
        saveCurrentSessionUIState()
        let targetID = contextID ?? store.activeContextID
        guard let targetID, let session = store.session(for: targetID) else { return "" }
        let content: String
        if let p = pageIndexOneBased {
            content = session.pages.indices.contains(p - 1) ? session.pages[p - 1].text : ""
        } else {
            content = session.currentPage.text
        }
        TerminalClipboard(pasteboard: pasteboard).copy(content)
        if targetID == store.activeContextID && panel.isVisible {
            showCopyFeedback()
        }
        return content
    }

    func applyOpacity(_ value: Double, persist: Bool = true) {
        let clamped = AppPreferences.clampedOpacity(value)
        if persist {
            AppPreferences.shared.opacity = clamped
        }
        panel.alphaValue = clamped
        onStateChanged?()
    }

    /// メモのあるすべてのタブを，1 つずつファイルに書き出す．既存のファイルは上書きしない．
    /// - Parameter folderPath: 書き出し先のフォルダ．なければ作る．
    /// - Returns: 書き出せたファイルと，失敗したときの理由．
    func exportAllSessions(to folderPath: String?) -> (files: [URL], error: Error?) {
        saveCurrentSessionUIState()
        let folder = folderPath.flatMap { $0.isEmpty ? nil : $0 }.map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true)
        } ?? AppPreferences.shared.quickExportDirectory
        var files: [URL] = []
        var failure: Error?
        for summary in store.summaries() {
            guard let session = store.session(for: summary.contextID), session.hasText, !session.isHiddenFromAI else { continue }
            let base = (defaultExportFilename(for: session) as NSString).deletingPathExtension
            let file = PrivateFile.unusedURL(in: folder, base: base)
            do {
                try PrivateFile.export(exportText(of: session), to: file)
                files.append(file)
            } catch {
                failure = error
            }
        }
        return (files, failure)
    }

    private func exportText(of session: MemoSession, pageNumber: Int? = nil) -> String {
        let markdown = session.markdownDocument(pageNumber: pageNumber)
        return markdown.isEmpty || markdown.hasSuffix("\n") ? markdown : markdown + "\n"
    }

    func exportSessionToPath(
        contextID: String? = nil, explicitPath: String? = nil, pageIndexOneBased: Int? = nil
    ) -> Result<URL, Error> {
        saveCurrentSessionUIState()
        let targetID = contextID ?? store.activeContextID ?? "global"
        let session = store.ensureSession(contextID: targetID)
        let markdown = exportText(of: session, pageNumber: pageIndexOneBased)

        let destinationURL: URL
        if let explicitPath, !explicitPath.isEmpty {
            let expanded = (explicitPath as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                destinationURL = URL(fileURLWithPath: expanded, isDirectory: true)
                    .appendingPathComponent(defaultExportFilename(for: session))
            } else {
                destinationURL = URL(fileURLWithPath: expanded)
            }
        } else {
            destinationURL = AppPreferences.shared.quickExportDirectory
                .appendingPathComponent(defaultExportFilename(for: session))
        }

        do {
            try PrivateFile.export(markdown, to: destinationURL)
            if targetID == store.activeContextID && panel.isVisible {
                showStatusToast(L10n.tr(ja: "保存しました", en: "Saved"))
            }
            return .success(destinationURL)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Actions

    @objc func togglePin() {
        setPinned(!isPinned)
    }

    @objc func cycleColorTag() {
        let targetID = store.activeContextID ?? loadedContextID ?? "global"
        let current = store.session(for: targetID)?.colorTag ?? .none
        setColorTag(current.next(), for: targetID)
    }

    @objc func selectColorTagFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let tag = MemoColorTag(rawValue: raw) else { return }
        setColorTag(tag)
    }

    @objc func copyAll() {
        _ = copySessionText()
    }

    @objc func clearMemo() {
        guard let activeID = store.activeContextID ?? loadedContextID else { return }
        clearCurrentPage(of: activeID)
    }

    private func clearCurrentPage(of contextID: String) {
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: contextID)
        let targetPageID = session.currentPage.id
        deletedMemos.record(session, pageIDs: [targetPageID])

        if contextID == loadedContextID && targetPageID == loadedPageID {
            emptyEditor()
        } else {
            undoManagers[targetPageID]?.removeAllActions()
        }

        session.currentPage.text = ""
        session.currentPage.selectedLocation = 0
        session.currentPage.selectedLength = 0
        session.resetSecretPermission()
        // 空のページにはすぐ書き込めるよう，編集モードに戻す．
        session.isViewMode = false
        session.updatedAt = Date()
        store.updateSession(session)

        if contextID == loadedContextID {
            showContent(for: session)
            updateHeader(for: session)
        }
        if panel.isVisible && isAppActive() {
            focusContent()
        }
        onStateChanged?()
    }

    private func emptyEditor() {
        pendingCommandTexts = []
        textView.replaceFullTextUndoably("")
    }

    @objc func handleSendButtonClick() {
        let submit = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
        sendToTerminal(submit: submit)
    }

    @objc func sendToTerminalPasteOnly() {
        sendToTerminal(submit: false)
    }

    @objc func sendToTerminalAndSubmit() {
        sendToTerminal(submit: true)
    }

    func sendToTerminal(submit: Bool) {
        saveCurrentSessionUIState()
        // 閲覧モードでは，隠れている編集画面の選択範囲を使わない．
        let selection = visibleSelection
        send(text: selection.isEmpty ? textView.string : selection, from: loadedContextID, submit: submit)
    }

    private func send(text: String, from sourceID: String?, submit: Bool) {
        let payload = OutgoingText(text)
        guard !payload.text.isEmpty else {
            showStatusToast(L10n.tr(ja: "空です", en: "Empty"))
            return
        }
        send(payload, from: sourceID, submit: submit) { [weak self] result, isSubmitted in
            self?.notifyTerminalSendCompleted(
                result, removedCount: payload.removedCount, hasPastedSecret: !isSubmitted && Self.hasSecret(payload)
            )
        }
    }

    private static func hasSecret(_ payload: OutgoingText) -> Bool {
        SecretDetector.find(in: payload.text) != nil
    }

    /// 貼り付けただけでは送られないため，確認の画面は出さず，実行する前に気付けるように知らせる．
    private static var pastedSecretMessage: String {
        L10n.tr(ja: "秘密の情報を貼り付けました", en: "Pasted a secret")
    }

    /// 危険な操作を確かめてから送る．
    /// - Parameters:
    ///   - sourceID: 文章があったメモ．表示中のメモとは限らない．
    ///   - completion: 結果と，Enter まで送ったか．取りやめたときは呼ばない．
    /// - Returns: 取りやめたときは false．
    @discardableResult
    private func send(
        _ payload: OutgoingText,
        from sourceID: String?,
        submit: Bool,
        staysInMemo: Bool = false,
        completion: @escaping @MainActor (_ result: TerminalSendResult, _ isSubmitted: Bool) -> Void
    ) -> Bool {
        // 確認している間にタブが切り替わっても，最初に選んだ相手と文章を使う．
        let targetID = loadedContextID ?? store.activeContextID
        let target = targetID.flatMap { store.session(for: $0) }
        var submit = submit
        if submit, AppPreferences.shared.confirmsRiskySend,
           let warning = SendWarning(text: payload.text, tabLabels: [target?.label, target?.customName].compactMap { $0 })
        {
            switch confirmRiskySend(warning) {
            case .submit: break
            case .paste: submit = false
            case .cancel: return false
            }
        }
        let isSubmitted = submit
        let request = TerminalSendRequest(
            contextID: targetID,
            terminalHandle: target?.terminalHandle,
            text: payload,
            submit: isSubmitted,
            // 貼り付けだけのときは，続きをターミナルで操作する．
            staysInMemo: staysInMemo && isSubmitted
        )
        let sentState = captureSentState(for: targetID)
        // 送り終える前にメモが変わることがあるため，履歴に残してよいかは先に決める．
        let source = sourceID.flatMap { store.session(for: $0) }
        let record = SentText.isRecordable(payload.text, source: source, target: target)
            ? SentText(
                sentAt: Date(), contextID: sourceID ?? targetID ?? TerminalContextID.global,
                tabName: target?.displayName ?? "", text: payload.text
            )
            : nil
        onSendToTerminalRequested?(request) { [weak self] result in
            switch result {
            case .sent, .pastedOnly: self?.recordSentState(sentState, for: targetID)
            case .copiedToClipboardFallback, .failed: break
            }
            switch result {
            case .sent, .pastedOnly, .copiedToClipboardFallback:
                // 送っている間に「保存しない」に変えたときも残さない．
                if let self, let record, !self.isExcludedFromSaving([source, target]) { self.onTextSent?(record) }
            case .failed:
                break
            }
            completion(result, isSubmitted)
        }
        return true
    }

    // MARK: - 複数のタブへの一斉送信

    func setAgentState(_ state: AgentActivity.State, for contextID: String) {
        store.setAgentState(state, for: contextID)
        onStateChanged?()
    }

    /// 選択範囲か，表示中のページを，選んだ複数のタブへ送る．
    @objc func broadcastToTabs() {
        guard !isBroadcasting, !textView.hasMarkedText() else { return }
        saveCurrentSessionUIState()
        let selection = visibleSelection
        let payload = OutgoingText(selection.isEmpty ? textView.string : selection)
        guard !payload.text.isEmpty else {
            showStatusToast(L10n.tr(ja: "空です", en: "Empty"))
            return
        }
        let source = loadedContextID.flatMap { store.session(for: $0) }
        let candidates = broadcastCandidates
        guard !candidates.isEmpty else {
            showStatusToast(L10n.tr(ja: "直接送れるタブがありません", en: "No tab to send to"))
            return
        }
        let choice = chooseBroadcastTabs(BroadcastPrompt(text: payload.text, tabs: candidates.map {
            BroadcastPrompt.Tab(
                contextID: $0.contextID, name: $0.displayName, isCurrent: $0.contextID == loadedContextID,
                progress: PromptProgress(session: $0)
            )
        }))
        switch choice {
        case .paste(let ids):
            broadcast(payload, from: source, to: candidates.filter { ids.contains($0.contextID) }, submit: false)
        case .submit(let ids):
            broadcast(payload, from: source, to: candidates.filter { ids.contains($0.contextID) }, submit: true)
        case .cancel:
            break
        }
    }

    /// メモを開いたことのあるタブのうち，直接送れるもの．表示中のメモのタブを先頭にする．
    private var broadcastCandidates: [MemoSession] {
        store.sessions.values
            .filter { canSendDirectly?($0.contextID, $0.terminalHandle) == true }
            .sorted { $0.isListed(before: $1, activeContextID: loadedContextID) }
    }

    private func broadcast(_ payload: OutgoingText, from source: MemoSession?, to targets: [MemoSession], submit: Bool) {
        guard !targets.isEmpty else { return }
        var submit = submit
        if submit, AppPreferences.shared.confirmsRiskySend,
           let warning = SendWarning(
               text: payload.text, tabLabels: targets.flatMap { [$0.label, $0.customName].compactMap { $0 } }
           )
        {
            switch confirmRiskySend(warning) {
            case .submit: break
            case .paste: submit = false
            case .cancel: return
            }
        }
        // 送り終える前にメモが変わることがあるため，履歴に残してよいかは先に決める．
        let isRecordable = targets.allSatisfy { SentText.isRecordable(payload.text, source: source, target: $0) }
        let sentStates = targets.map { ($0.contextID, captureSentState(for: $0.contextID)) }
        isBroadcasting = true
        onBroadcastRequested?(
            payload.text, targets.map { BroadcastTarget(contextID: $0.contextID, terminalHandle: $0.terminalHandle) }, submit
        ) { [weak self] outcome in
            guard let self else { return }
            self.isBroadcasting = false
            for (contextID, state) in sentStates where outcome.reached.contains(contextID) {
                self.recordSentState(state, for: contextID)
            }
            let reached = targets.filter { outcome.reached.contains($0.contextID) }
            if let first = reached.first, isRecordable, !self.isExcludedFromSaving([source] + reached) {
                self.onTextSent?(SentText(
                    sentAt: Date(), contextID: source?.contextID ?? first.contextID,
                    tabName: reached.map(\.displayName).joined(separator: " / "), text: payload.text
                ))
            }
            self.notifyBroadcastCompleted(
                targets: targets, outcome: outcome, removedCount: payload.removedCount,
                hasPastedSecret: !submit && Self.hasSecret(payload)
            )
        }
    }

    private func notifyBroadcastCompleted(
        targets: [MemoSession], outcome: BroadcastOutcome, removedCount: Int, hasPastedSecret: Bool
    ) {
        let sent = outcome.sent
        if !sent.isEmpty, hasPastedSecret {
            finishFirstSteps()
            showStatusToast(Self.pastedSecretMessage + removalNote(removedCount), color: style.warning)
        } else if !sent.isEmpty {
            finishFirstSteps()
            showStatusToast(
                L10n.tr(ja: "\(sent.count)個のタブへ送信", en: sent.count == 1 ? "Sent to 1 tab" : "Sent to \(sent.count) tabs")
                    + removalNote(removedCount)
            )
        }
        let failed = targets.filter { !sent.contains($0.contextID) }
        if !failed.isEmpty {
            reportBroadcastFailure(BroadcastFailure(
                tabs: failed.map { .init(name: $0.displayName, isPasted: outcome.pastedOnly.contains($0.contextID)) },
                sentCount: sent.count
            ))
        }
    }

    // MARK: - 送ったときの Git の状態

    /// - Returns: 設定がオフのときと，送り先がタブではないときは nil．
    private func captureSentState(for contextID: String?) -> SentStateTracker.Capture? {
        guard let contextID, AppPreferences.shared.showsSentState, store.session(for: contextID) != nil else { return nil }
        return sentStateTracker.capture(in: onWorkingFolderRequested?(contextID))
    }

    private func recordSentState(_ capture: SentStateTracker.Capture?, for contextID: String?) {
        guard let capture, let contextID else { return }
        sentStateTracker.record(capture, for: contextID) { [weak self] state in
            guard AppPreferences.shared.showsSentState else { return }
            self?.setSentState(state, for: contextID)
        }
    }

    private func setSentState(_ state: GitState?, for contextID: String) {
        store.setSentState(state, for: contextID)
        if loadedContextID == contextID {
            sentStateBar.text = nil
        }
        onStateChanged?()
    }

    /// メモを表示したときと，操作し始めたときに，送ったときからの変化を調べ直す．
    private func refreshSentState() {
        guard AppPreferences.shared.showsSentState, let contextID = loadedContextID,
              let sent = store.session(for: contextID)?.sentState, let folder = onWorkingFolderRequested?(contextID)
        else {
            sentStateBar.text = nil
            return
        }
        sentStateTracker.readCurrentState(in: folder, for: contextID) { [weak self] current in
            // 調べている間に，タブを切り替えたり，もう一度送ったりしていることがある．
            guard let self, self.loadedContextID == contextID, self.store.session(for: contextID)?.sentState == sent,
                  AppPreferences.shared.showsSentState
            else { return }
            self.sentStateBar.text = current?.changes(since: sent)
        }
    }

    /// オフにしたら，記録も消す．
    func setShowsSentState(_ isOn: Bool) {
        AppPreferences.shared.showsSentState = isOn
        guard !isOn else { return }
        store.removeSentStates()
        sentStateBar.text = nil
        onStateChanged?()
    }

    /// どれかのメモが，今「保存しない」になっているか．
    private func isExcludedFromSaving(_ sessions: [MemoSession?]) -> Bool {
        sessions.contains { session in
            session.flatMap { store.session(for: $0.contextID) }?.isExcludedFromSaving == true
        }
    }

    // MARK: - ターミナルの出力の取り込み

    /// ターミナルで選んでいる文字か，画面の最後の数十行を，コードブロックとしてカーソルの位置に加える．
    @objc func importTerminalOutput() {
        guard !isReadingTerminal, !textView.hasMarkedText(), let contextID = loadedContextID, let loadedPageID,
              let onTerminalReadRequested
        else { return }
        isReadingTerminal = true
        onTerminalReadRequested(contextID, store.session(for: contextID)?.terminalHandle) { [weak self] result in
            guard let self else { return }
            self.isReadingTerminal = false
            switch result {
            case .read(let output):
                // 読み取る間に表示が変わったときは，別のメモに書き込まない．
                let isUnchanged = self.loadedContextID == contextID && self.loadedPageID == loadedPageID
                    && self.panel.isVisible && !self.textView.hasMarkedText()
                self.finishImport(isUnchanged ? output : nil)
            case .unsupported:
                self.showStatusToast(L10n.tr(ja: "このターミナルは非対応です", en: "Not supported here"))
            case .clipboardUnavailable:
                self.showStatusToast(L10n.tr(ja: "コピー内容を残せないため中止", en: "Can't keep clipboard"))
            case .failed:
                self.showStatusToast(L10n.tr(ja: "取り込めませんでした", en: "Import failed"))
            }
        }
    }

    /// - Parameter output: 取り込むのをやめたときは nil．
    private func finishImport(_ output: TerminalOutput?) {
        let message: String
        if let output, let block = output.codeBlock {
            insertBlock(block)
            message = output.isSelection
                ? L10n.tr(ja: "選択範囲を取り込みました", en: "Selection imported")
                : L10n.tr(ja: "出力を取り込みました", en: "Output imported")
        } else {
            message = output == nil
                ? L10n.tr(ja: "取り込みを中止しました", en: "Import canceled")
                : L10n.tr(ja: "取り込む文字がありません", en: "Nothing to import")
        }
        showStatusToast(message)
    }

    /// 前後の行とつながらないように，独立した行として挿入する．
    private func insertBlock(_ block: String) {
        let text = textView.string as NSString
        let selection = textView.selectedRange()
        let isAtLineStart = selection.location == 0 || text.character(at: selection.location - 1) == Self.newline
        let end = NSMaxRange(selection)
        let isAtLineEnd = end < text.length && text.character(at: end) == Self.newline
        textView.breakUndoCoalescing()
        insertAtCursor((isAtLineStart ? "" : "\n") + block + (isAtLineEnd ? "" : "\n"))
    }

    // MARK: - 次の指示

    private struct SentInstruction {
        var pageID: UUID
        var instruction: QueuedInstruction
    }

    /// 表示中のページで，最初の未完了のチェック項目を送って実行する．送れたら完了の印を付ける．
    @objc func sendNextInstruction() {
        // 結果が返る前に，同じ項目をもう一度送らないようにする．
        guard !isSendingInstruction, !textView.hasMarkedText(), let loadedPageID else { return }
        markSentInstructions()
        saveCurrentSessionUIState()
        guard let instruction = SendQueue.pending(in: textView.string).first else {
            showStatusToast(L10n.tr(ja: "未完了の項目がありません", en: "No unfinished items"))
            return
        }
        let payload = OutgoingText(instruction.text)
        guard !payload.text.isEmpty else {
            showStatusToast(L10n.tr(ja: "空です", en: "Empty"))
            return
        }
        isSendingInstruction = true
        let isStarted = send(payload, from: loadedContextID, submit: true, staysInMemo: true) { [weak self] result, isSubmitted in
            guard let self else { return }
            self.isSendingInstruction = false
            guard case .sent = result, isSubmitted else {
                self.notifyTerminalSendCompleted(result, removedCount: payload.removedCount)
                return
            }
            self.unmarkedInstructions.append(SentInstruction(pageID: loadedPageID, instruction: instruction))
            self.markSentInstructions()
            self.notifyInstructionSent(from: loadedPageID, removedCount: payload.removedCount)
        }
        if !isStarted {
            isSendingInstruction = false
        }
    }

    /// 送り終えた項目に，完了の印を付ける．変換中の文字を壊さないよう，変換中は後に回す．
    private func markSentInstructions() {
        let instructions = unmarkedInstructions
        unmarkedInstructions = []
        for sent in instructions {
            if sent.pageID == loadedPageID {
                if textView.hasMarkedText() {
                    unmarkedInstructions.append(sent)
                } else if let offset = SendQueue.boxOffset(of: sent.instruction, in: textView.string) {
                    toggleCheckbox(at: offset)
                }
            } else {
                markInBackground(sent)
            }
        }
    }

    /// 送っている間にタブやページを切り替えたときは，表示していないメモに印を付ける．
    private func markInBackground(_ sent: SentInstruction) {
        for var session in store.sessions.values {
            guard let index = session.pages.firstIndex(where: { $0.id == sent.pageID }) else { continue }
            let text = session.pages[index].text
            guard let offset = SendQueue.boxOffset(of: sent.instruction, in: text),
                  let toggle = MarkdownParser.checkboxToggle(at: offset, in: text)
            else { return }
            session.pages[index].text = (text as NSString).replacingCharacters(in: toggle.range, with: toggle.replacement)
            session.updatedAt = Date()
            store.updateSession(session)
            onStateChanged?()
            return
        }
    }

    private func notifyInstructionSent(from pageID: UUID, removedCount: Int) {
        guard pageID == loadedPageID else {
            notifyTerminalSendCompleted(.sent, removedCount: removedCount)
            return
        }
        let count = SendQueue.pending(in: textView.string).count
        let message = count == 0
            ? L10n.tr(ja: "すべて送信しました", en: "All sent")
            : L10n.tr(ja: "送信しました（残り\(count)件）", en: "Sent (\(count) left)")
        showStatusToast(message + removalNote(removedCount))
    }

    /// 見えている画面で選択中の文字．
    private var visibleSelection: String {
        isViewMode
            ? preview.textView.selectedText
            : (textView.string as NSString).substring(with: textView.selectedRange())
    }

    /// 選択中は，送信されるのが選択範囲だけだと分かるようにする．
    private func updateSelectionStatus(text: String) {
        let selection = visibleSelection
        let hasSelection = !selection.isEmpty
        sendButton.contentTintColor = hasSelection ? style.accent : style.secondaryInk
        sendButton.toolTip = hasSelection
            ? L10n.tr(ja: "選択範囲をターミナルへ貼付 (⌘↩) / Enter送信 (⇧⌘↩)", en: "Paste Selection to Terminal (⌘↩) / Submit (⇧⌘↩)")
            : L10n.tr(ja: "ターミナルへ貼付 (⌘↩) / Enter送信 (⇧⌘↩)", en: "Paste to Terminal (⌘↩) / Submit (⇧⌘↩)")
        guard statusToastWorkItem == nil else { return }
        if hasSelection {
            let count = L10n.charCount(selection.count)
            countLabel.stringValue = L10n.tr(ja: "選択 \(count)", en: "\(count) selected")
        } else {
            countLabel.stringValue = isShownInHeader(.charCount) ? L10n.charCount(text.count) : ""
        }
        countLabel.textColor = hasSelection ? style.accent : style.secondaryInk
        updateCountVisibility()
        updateHeaderVisibility(animated: false)
    }

    /// - Parameters:
    ///   - removedCount: 送る前に取り除いた，見えない文字の数．
    ///   - hasPastedSecret: 秘密の情報を，実行せずに貼り付けたか．
    func notifyTerminalSendCompleted(_ result: TerminalSendResult, removedCount: Int = 0, hasPastedSecret: Bool = false) {
        let removal = removalNote(removedCount)
        switch result {
        case .sent where hasPastedSecret:
            finishFirstSteps()
            showStatusToast(Self.pastedSecretMessage + removal, color: style.warning)
        case .sent:
            finishFirstSteps()
            showStatusToast(L10n.tr(ja: "送信しました", en: "Sent") + removal)
        case .pastedOnly:
            showStatusToast(
                L10n.tr(ja: "貼り付けのみ（実行は失敗）", en: "Pasted, not submitted") + removal, color: style.warning
            )
        case .copiedToClipboardFallback(let isTemporary):
            let seconds = Int(TerminalClipboard.secretLifetime)
            let copied = isTemporary
                ? L10n.tr(ja: "クリップボードへ（\(seconds)秒で消去）", en: "Copied for \(seconds)s")
                : L10n.tr(ja: "クリップボードへ", en: "Copied")
            showStatusToast(copied + removal)
        case .failed(let msg):
            showStatusToast(msg)
        }
    }

    func notifySendDenied() {
        showStatusToast(L10n.tr(ja: "許可がないためコピーしました", en: "Not allowed. Copied"), color: .systemOrange)
    }

    private func finishFirstSteps() {
        guard !AppPreferences.shared.hasSentText else { return }
        AppPreferences.shared.hasSentText = true
        textView.placeholderText = MemoTextView.usualPlaceholder
    }

    private func removalNote(_ removedCount: Int) -> String {
        removedCount == 0
            ? ""
            : L10n.tr(ja: "（見えない\(removedCount)文字を除去）", en: " (removed \(removedCount) hidden)")
    }

    @objc func toggleCollapse() {
        guard let activeID = loadedContextID ?? store.activeContextID else { return }
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: activeID)
        session.isCollapsed.toggle()
        store.updateSession(session)
        applyCollapseState(for: &session, animated: true)
        store.updateSession(session)
        onStateChanged?()
    }

    @objc func toggleChecklistLine() {
        guard !isViewMode else {
            preview.textView.toggleFocusedCheckbox()
            return
        }
        guard !textView.hasMarkedText() else { return }
        let res = EditorTextHelpers.toggleChecklist(in: textView.string, selectedRange: textView.selectedRange())
        textView.replaceFullTextUndoably(res.newText, newSelection: res.newRange)
    }

    @objc func moveCompletedItemsToEnd() {
        tidyChecklist(ChecklistTidy.movingCompletedToEnd) { count in
            L10n.tr(ja: "\(count)件を末尾へ移動しました", en: "Moved \(count) to the end")
        }
    }

    @objc func removeCompletedItems() {
        tidyChecklist(ChecklistTidy.removingCompleted) { count in
            L10n.tr(ja: "\(count)件を削除しました（⌘Zで戻せます）", en: "Deleted \(count) (⌘Z to undo)")
        }
    }

    /// 編集画面を通して 1 回で書き換え，どちらのモードでも ⌘Z で戻せるようにする．
    private func tidyChecklist(
        _ tidy: (_ text: String, _ selection: NSRange) -> ChecklistTidy.Result?,
        message: (_ count: Int) -> String
    ) {
        guard !textView.hasMarkedText() else { return }
        guard let result = tidy(textView.string, textView.selectedRange()) else {
            showStatusToast(L10n.tr(ja: "整理する項目はありません", en: "Nothing to tidy"))
            return
        }
        textView.breakUndoCoalescing()
        textView.replaceFullTextUndoably(result.text, newSelection: result.selection)
        showStatusToast(message(result.count))
    }

    @objc func applyMarkdownMark(_ sender: NSMenuItem) {
        // 検索バーに入力しているときは，メモを書き換えない．
        guard let mark = sender.representedObject as? MarkdownMark, !isViewMode, panel.firstResponder === textView else {
            return
        }
        textView.toggle(mark)
    }

    @objc func addSubPage() {
        guard let activeID = loadedContextID ?? store.activeContextID else { return }
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: activeID)
        guard session.addPage() else {
            showStatusToast(L10n.tr(ja: "最大\(MemoSession.maxPages)ページ", en: "Max \(MemoSession.maxPages) pages"))
            return
        }
        session.isViewMode = false
        store.updateSession(session)
        loadSessionIntoUI(session, terminalWindowFrame: nil, moveCursorToEnd: true)
        if panel.isVisible && NSApp.isActive {
            focusContent()
        }
        onStateChanged?()
    }

    // MARK: - ページの移動と結合

    /// 変換中の文字と，送っている間に完了の印を付ける項目を失わないよう，その間はページを動かさない．
    private var canMovePages: Bool {
        !textView.hasMarkedText() && !isSendingInstruction && unmarkedInstructions.isEmpty
    }

    /// 閲覧モードの選択範囲は元の文章と対応しないため，編集モードだけで使える．
    private var canExtractSelection: Bool {
        guard !isViewMode, let session = loadedContextID.flatMap({ store.session(for: $0) }) else { return false }
        return session.pages.count < MemoSession.maxPages && !visibleSelection.allSatisfy(\.isWhitespace)
    }

    @objc func extractSelectionToNewPage() {
        guard canMovePages, canExtractSelection, let loadedContextID else { return }
        let selection = visibleSelection
        // 元のページでは，⌘Z で戻せるようにする．
        textView.breakUndoCoalescing()
        textView.insertText("", replacementRange: textView.selectedRange())
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: loadedContextID)
        guard session.addPage(text: selection.trimmingCharacters(in: .newlines)) else { return }
        showChangedPages(of: session)
        showStatusToast(L10n.tr(
            ja: "ページ\(session.activePageIndex + 1)に移しました", en: "Moved to page \(session.activePageIndex + 1)"
        ))
    }

    private var shownPageIndex: Int {
        loadedContextID.flatMap { store.session(for: $0) }?.activePageIndex ?? 0
    }

    private var shownPageCount: Int {
        loadedContextID.flatMap { store.session(for: $0) }?.pages.count ?? 0
    }

    @objc func movePageLeft() {
        moveCurrentPage(by: -1)
    }

    @objc func movePageRight() {
        moveCurrentPage(by: 1)
    }

    private func moveCurrentPage(by offset: Int) {
        guard canMovePages, let loadedContextID else { return }
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: loadedContextID)
        guard session.moveCurrentPage(by: offset) else { return }
        showChangedPages(of: session)
    }

    @objc func mergePageIntoPrevious() {
        guard canMovePages, let loadedContextID else { return }
        saveCurrentSessionUIState()
        let original = store.ensureSession(contextID: loadedContextID)
        var session = original
        guard let removed = session.mergeCurrentPageIntoPrevious() else { return }
        // 結合した後に ⌘Z で文章を消しても，⇧⌘T でページを戻せるようにする．
        deletedMemos.record(original, pageIDs: [removed.id])
        undoManagers[removed.id] = nil

        // 前のページを表示してから編集画面を通して書き換え，⌘Z で戻せるようにする．
        let merged = session.currentPage.text
        let before = original.pages[session.activePageIndex].text
        session.currentPage.text = before
        showChangedPages(of: session)
        if merged != before {
            textView.breakUndoCoalescing()
            textView.replaceFullTextUndoably(merged, newSelection: NSRange(location: (merged as NSString).length, length: 0))
        }
        showStatusToast(L10n.tr(ja: "前のページに結合しました", en: "Merged into the previous page"))
    }

    @objc private func movePage(_ sender: NSMenuItem) {
        guard let targetID = sender.representedObject as? String else { return }
        moveCurrentPage(to: targetID)
    }

    /// 表示中のページを別のタブのメモへ移す．送信先が変わらないよう，今のタブのメモを表示し続ける．
    func moveCurrentPage(to targetID: String) {
        guard canMovePages, let loadedContextID, let loadedPageID else { return }
        saveCurrentSessionUIState()
        guard let previous = store.session(for: targetID) else { return }
        let result = store.movePage(loadedPageID, from: loadedContextID, to: targetID)
        guard result != .notFound, let session = store.session(for: loadedContextID) else { return }
        clearUndoOfChangedPages(since: previous)
        showChangedPages(of: session)

        let name = previous.displayName.count > Self.toastLabelLimit
            ? previous.displayName.prefix(Self.toastLabelLimit) + "…" : previous.displayName
        showStatusToast(
            result == .merged
                ? L10n.tr(ja: "\(name) の最後のページに追記", en: "Appended to \(name)")
                : L10n.tr(ja: "\(name) へ移しました", en: "Moved to \(name)")
        )
    }

    private func showChangedPages(of session: MemoSession) {
        store.updateSession(session)
        loadSessionIntoUI(session, terminalWindowFrame: nil, moveCursorToEnd: false)
        if panel.isVisible && NSApp.isActive {
            focusContent()
        }
        onStateChanged?()
    }

    @objc func selectPreviousSubPage() {
        guard let activeID = loadedContextID ?? store.activeContextID else { return }
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: activeID)
        guard session.pages.count > 1 else { return }
        let nextIdx = (session.activePageIndex - 1 + session.pages.count) % session.pages.count
        session.activePageIndex = nextIdx
        store.updateSession(session)
        loadSessionIntoUI(session, terminalWindowFrame: nil, moveCursorToEnd: false)
        onStateChanged?()
    }

    @objc func selectNextSubPage() {
        guard let activeID = loadedContextID ?? store.activeContextID else { return }
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: activeID)
        guard session.pages.count > 1 else { return }
        let nextIdx = (session.activePageIndex + 1) % session.pages.count
        session.activePageIndex = nextIdx
        store.updateSession(session)
        loadSessionIntoUI(session, terminalWindowFrame: nil, moveCursorToEnd: false)
        onStateChanged?()
    }

    @objc func removeCurrentSubPage() {
        guard let activeID = loadedContextID ?? store.activeContextID else { return }
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: activeID)
        let original = session
        guard let removedID = session.removeCurrentPage() else {
            clearMemo()
            return
        }
        deletedMemos.record(original, pageIDs: [removedID])
        undoManagers.removeValue(forKey: removedID)
        store.updateSession(session)
        loadSessionIntoUI(session, terminalWindowFrame: nil, moveCursorToEnd: false)
        onStateChanged?()
    }

    @objc private func handlePagePillClick(_ sender: NSButton) {
        guard let activeID = loadedContextID ?? store.activeContextID else { return }
        let targetIdx = sender.tag
        saveCurrentSessionUIState()
        var session = store.ensureSession(contextID: activeID)
        guard targetIdx >= 0 && targetIdx < session.pages.count else { return }
        session.activePageIndex = targetIdx
        store.updateSession(session)
        loadSessionIntoUI(session, terminalWindowFrame: nil, moveCursorToEnd: false)
        if panel.isVisible && NSApp.isActive {
            focusContent()
        }
        onStateChanged?()
    }

    @objc func exportSaveAs() {
        saveCurrentSessionUIState()
        let activeID = loadedContextID ?? store.activeContextID ?? "global"
        let session = store.ensureSession(contextID: activeID)

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.plainText]
        savePanel.nameFieldStringValue = defaultExportFilename(for: session)
        savePanel.canCreateDirectories = true

        activateCurrentApp()
        savePanel.begin { [weak self] response in
            guard response == .OK, let url = savePanel.url else { return }
            _ = self?.exportSessionToPath(contextID: activeID, explicitPath: url.path)
        }
    }

    @objc func quickExportCurrent() {
        _ = exportSessionToPath()
    }

    @objc func decreaseOpacity() {
        applyOpacity(AppPreferences.shared.opacity - 0.08)
    }

    @objc func increaseOpacity() {
        applyOpacity(AppPreferences.shared.opacity + 0.08)
    }

    @objc func resetOpacity() {
        applyOpacity(1.0)
    }

    @objc func increaseFontSize() {
        setFontSize(fontSize + Self.fontSizeStep)
    }

    @objc func decreaseFontSize() {
        setFontSize(fontSize - Self.fontSizeStep)
    }

    @objc func resetFontSize() {
        setFontSize(SettingDefaults.fontSize)
    }

    private static let fontSizeStep: CGFloat = 1.5

    private func setFontSize(_ size: CGFloat) {
        AppPreferences.shared.fontSize = size
        fontSize = AppPreferences.shared.fontSize
        applyEditorBaseFormatting()
        refreshPreview()
    }

    // MARK: - View Mode

    /// 表示中のメモが閲覧モードか．
    var isViewMode: Bool {
        loadedContextID.flatMap { store.session(for: $0) }?.isViewMode ?? false
    }

    @objc func toggleViewMode() {
        setViewMode(!isViewMode)
    }

    func setViewMode(_ isOn: Bool) {
        // 日本語の変換中に切り替えると，確定前の文字が失われる．
        guard isOn != isViewMode, !textView.hasMarkedText(), let loadedContextID else { return }
        saveCurrentSessionUIState()
        let editorMaxScroll = max(0, textView.frame.height - scrollView.contentView.bounds.height)
        let progress = editorMaxScroll > 0 ? scrollView.contentView.bounds.origin.y / editorMaxScroll : 0

        var session = store.ensureSession(contextID: loadedContextID)
        session.isViewMode = isOn
        store.updateSession(session)
        showContent(for: session)
        if isOn {
            // 読んでいた付近から表示する．
            preview.scrollY = .greatestFiniteMagnitude
            preview.scrollY = progress * preview.maxScrollY
        }
        onStateChanged?()
    }

    /// 折りたたみとモードに合わせて，編集画面と閲覧画面のどちらを出すかを決める唯一の場所．
    private func showContent(for session: MemoSession) {
        let wasEditorHidden = scrollView.isHidden
        let wasPreviewHidden = preview.isHidden
        updateHeaderLines(isCollapsed: session.isCollapsed)
        sentStateBar.isCollapsed = session.isCollapsed
        scrollView.isHidden = session.isCollapsed || session.isViewMode
        preview.isHidden = session.isCollapsed || !session.isViewMode
        refreshPreview()
        updateViewModeButton(isViewMode: session.isViewMode)
        if scrollView.isHidden != wasEditorHidden || preview.isHidden != wasPreviewHidden {
            focusContent()
        }
    }

    /// 見えている方にキー入力を渡す．隠れた編集画面に文字が入るのを防ぐ．
    private func focusContent() {
        if !scrollView.isHidden {
            panel.makeFirstResponder(textView)
        } else if !preview.isHidden {
            panel.makeFirstResponder(preview.textView)
        }
    }

    /// 元の文章が変わったときに，閲覧画面を作り直す．スクロール位置は保つ．
    private func refreshPreview() {
        // 罫線の位置は，表示しているモードと文章によって変わる．
        paper.needsDisplay = true
        guard isViewMode else {
            preview.clear()
            return
        }
        let scrollY = preview.scrollY
        preview.render(textView.string, style: style, fontSize: fontSize)
        preview.scrollY = scrollY
    }

    /// 編集画面を通して書き換え，取り消しと保存を編集時と同じように働かせる．
    private func toggleCheckbox(at offset: Int) {
        guard let toggle = MarkdownParser.checkboxToggle(at: offset, in: textView.string),
              textView.shouldChangeText(in: toggle.range, replacementString: toggle.replacement)
        else { return }
        textView.replaceCharacters(in: toggle.range, with: toggle.replacement)
        textView.didChangeText()
    }

    private func updateViewModeButton(isViewMode: Bool) {
        let toolTip = isViewMode
            ? L10n.tr(ja: "編集モードに切り替え (⌘E)", en: "Switch to Edit Mode (⌘E)")
            : L10n.tr(ja: "閲覧モードに切り替え (⌘E)", en: "Switch to View Mode (⌘E)")
        viewModeButton.image = NSImage(
            systemSymbolName: isViewMode ? "pencil" : "book", accessibilityDescription: toolTip
        )
        viewModeButton.toolTip = toolTip
        viewModeButton.contentTintColor = isViewMode ? style.accent : style.secondaryInk
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(showSettings) {
            return true
        }
        // ほかのウインドウで ⌘K などを押したときに，裏のメモを変更しないようにする．
        guard !isOtherWindowKey else { return false }
        switch menuItem.action {
        case #selector(toggleViewMode):
            menuItem.state = isViewMode ? .on : .off
            return loadedContextID != nil
        case #selector(togglePin):
            menuItem.state = isPinned ? .on : .off
            return true
        case #selector(toggleCollapse):
            menuItem.state = isCollapsed ? .on : .off
            return true
        case #selector(toggleChecklistLine):
            return !isViewMode || preview.textView.hasCheckbox
        case #selector(applyMarkdownMark(_:)):
            return !isViewMode
        case #selector(restoreLastDeletedMemo):
            return !deletedMemos.items.isEmpty
        case #selector(renameTab), #selector(importTerminalOutput), #selector(broadcastToTabs), #selector(recordDecisions),
             #selector(showDecisions):
            return loadedContextID != nil
        case #selector(openNote):
            return AppPreferences.shared.noteFolder != nil
        case #selector(movePageLeft), #selector(mergePageIntoPrevious):
            return shownPageIndex > 0
        case #selector(movePageRight):
            return shownPageIndex < shownPageCount - 1
        case #selector(extractSelectionToNewPage):
            return canExtractSelection
        default:
            return true
        }
    }

    // MARK: - Internal UI Synchronization

    private func saveCurrentSessionUIState() {
        guard let currentID = loadedContextID else { return }
        var session = store.ensureSession(contextID: currentID)
        if let loadedPageID,
           let idx = session.pages.firstIndex(where: { $0.id == loadedPageID })
        {
            session.pages[idx].text = editedText
            let sel = textView.selectedRange()
            session.pages[idx].selectedLocation = sel.location
            session.pages[idx].selectedLength = sel.length
            let origin = scrollView.contentView.bounds.origin
            session.pages[idx].scrollX = origin.x
            session.pages[idx].scrollY = origin.y
            if session.isViewMode {
                session.pages[idx].viewScrollY = preview.scrollY
            }
        }
        if panel.isVisible {
            let f = panel.frame
            if session.isCollapsed {
                let preservedHeight = session.expandedHeight ?? 320
                let expandedY = f.maxY - preservedHeight
                session.frame = SessionRect(x: f.origin.x, y: expandedY, width: f.size.width, height: preservedHeight)
            } else {
                session.frame = SessionRect(x: f.origin.x, y: f.origin.y, width: f.size.width, height: f.size.height)
                session.expandedHeight = f.size.height
            }
        }
        store.updateSession(session)
    }

    private func loadSessionIntoUI(
        _ sessionInput: MemoSession,
        terminalWindowFrame: NSRect?,
        moveCursorToEnd: Bool
    ) {
        var session = sessionInput
        isApplyingProgrammaticState = true
        defer { isApplyingProgrammaticState = false }

        if loadedContextID != session.contextID {
            sentStateBar.text = nil
        }
        loadedContextID = session.contextID
        loadedPageID = session.currentPage.id
        // 待っていた文章は，すでに元のメモへ保存してある．
        pendingCommandTexts = []
        preview.textView.clearCheckboxFocus()
        textView.string = session.currentPage.text
        resolveStyle(for: session.colorTag)
        applyEditorBaseFormatting()

        let baseFrame: NSRect
        if let saved = session.frame {
            baseFrame = clampedFrame(
                NSRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height),
                allowCollapsedHeight: session.isCollapsed
            )
        } else {
            let computed = initialFrame(relativeTo: terminalWindowFrame, size: AppPreferences.shared.memoSize)
            session.frame = SessionRect(
                x: computed.origin.x,
                y: computed.origin.y,
                width: computed.size.width,
                height: computed.size.height
            )
            session.expandedHeight = computed.size.height
            store.updateSession(session)
            baseFrame = computed
        }

        if session.isCollapsed {
            panel.minSize = Self.collapsedMinSize
            let collapsedOriginY = baseFrame.maxY - Self.headerHeight
            let collapsedRect = NSRect(
                x: baseFrame.origin.x,
                y: collapsedOriginY,
                width: baseFrame.width,
                height: Self.headerHeight
            )
            panel.setFrame(collapsedRect, display: true)
        } else {
            panel.minSize = Self.expandedMinSize
            panel.setFrame(baseFrame, display: true)
        }
        showContent(for: session)
        preview.scrollY = session.currentPage.viewScrollY

        panel.level = session.isPinnedOnTop ? .floating : .normal
        updateHeader(for: session)
        applyHeaderColors(for: session)

        let len = (textView.string as NSString).length
        if moveCursorToEnd {
            let range = NSRange(location: len, length: 0)
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        } else {
            let page = session.currentPage
            let loc = min(max(0, page.selectedLocation), len)
            let selLen = min(max(0, page.selectedLength), len - loc)
            textView.setSelectedRange(NSRange(location: loc, length: selLen))
            scrollView.contentView.scroll(to: NSPoint(x: page.scrollX, y: page.scrollY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private func applyCollapseState(for session: inout MemoSession, animated: Bool) {
        isApplyingProgrammaticState = true
        defer { isApplyingProgrammaticState = false }

        let currentFrame = panel.frame
        if session.isCollapsed {
            session.expandedHeight = max(Self.expandedMinSize.height, currentFrame.height)
            panel.minSize = Self.collapsedMinSize
            showContent(for: session)
            let collapsedFrame = NSRect(
                x: currentFrame.origin.x,
                y: currentFrame.maxY - Self.headerHeight,
                width: currentFrame.width,
                height: Self.headerHeight
            )
            panel.setFrame(collapsedFrame, display: true, animate: animated)
        } else {
            panel.minSize = Self.expandedMinSize
            let targetHeight = max(Self.expandedMinSize.height, session.expandedHeight ?? 320)
            let targetOriginY = currentFrame.maxY - targetHeight
            let expandedFrame = clampedFrame(
                NSRect(x: currentFrame.origin.x, y: targetOriginY, width: currentFrame.width, height: targetHeight),
                allowCollapsedHeight: false
            )
            panel.setFrame(expandedFrame, display: true, animate: animated)
            showContent(for: session)
            session.frame = SessionRect(
                x: expandedFrame.origin.x,
                y: expandedFrame.origin.y,
                width: expandedFrame.size.width,
                height: expandedFrame.size.height
            )
        }
        // 大きさが変わってマウスが外れても，外れたことが通知されないことがある．
        isMouseInside = panel.frame.contains(NSEvent.mouseLocation)
        updateCollapseAppearance(isCollapsed: session.isCollapsed)
    }

    /// メモを画面に出す唯一の経路．プライバシーモードはここで止める．
    private func presentPanel(focus: Bool, moveCursorToEnd: Bool) {
        guard !isPrivacyModeOn else {
            if focus && NSApp.isActive {
                onReturnFocusToTerminal?()
            }
            return
        }
        // 表示した時点でマウスが乗っていると，入ったことは通知されない．
        isMouseInside = panel.frame.contains(NSEvent.mouseLocation)
        updateHeaderVisibility(animated: false)
        if focus {
            NSApp.unhide(nil)
            activateCurrentApp()
            panel.makeKeyAndOrderFront(nil)
            focusContent()
            if !scrollView.isHidden {
                if moveCursorToEnd {
                    let end = (textView.string as NSString).length
                    let range = NSRange(location: end, length: 0)
                    textView.setSelectedRange(range)
                    textView.scrollRangeToVisible(range)
                }
            }
        } else {
            panel.orderFrontRegardless()
        }
        refreshSentState()
    }

    private func applyIncomingTextToLoadedSession(_ incoming: String, replace: Bool) {
        guard let activeID = store.activeContextID else { return }
        var session = store.ensureSession(contextID: activeID)
        var buf = MemoBuffer(text: textView.string, isPinned: session.isPinnedOnTop)
        buf.applyText(incoming, replace: replace)
        session.currentPage.text = buf.text
        session.updatedAt = Date()
        store.updateSession(session)

        isApplyingProgrammaticState = true
        textView.replaceFullTextUndoably(buf.text)
        isApplyingProgrammaticState = false
        highlighter.update()
        refreshPreview()
        // 追記した文章が見えるようにする．
        preview.scrollY = replace ? 0 : .greatestFiniteMagnitude
        updateHeader(for: session)
    }

    private func updateHeader(for session: MemoSession) {
        if let customName = session.customName {
            titleLabel.stringValue = customName
        } else if session.label.isEmpty || session.label == "Quick Memo" {
            titleLabel.stringValue = "Quick Memo"
        } else {
            titleLabel.stringValue = "Memo · \(session.label)"
        }
        let tabID = L10n.tr(ja: "タブ識別: \(session.contextID)", en: "Tab ID: \(session.contextID)")
        titleLabel.toolTip = session.customName == nil ? tabID : "\(session.label)\n\(tabID)"
        updateSelectionStatus(text: session.currentPage.text)
        updateSecretWarning()
    }

    private func configureAddPageButton() {
        addPageButton.bezelStyle = .accessoryBarAction
        addPageButton.isBordered = false
        addPageButton.imagePosition = .imageOnly
        addPageButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: L10n.tr(ja: "サブページを追加", en: "Add Sub-Page"))
        addPageButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        addPageButton.toolTip = L10n.tr(ja: "このタブにサブページを追加 (⌘T)", en: "Add Sub-Page (⌘T)")
        addPageButton.target = self
        addPageButton.action = #selector(addSubPage)
        addPageButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            addPageButton.widthAnchor.constraint(equalToConstant: 18),
            addPageButton.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    private func rebuildPagePills(for session: MemoSession) {
        pagesStack.arrangedSubviews.forEach { view in
            pagesStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        if session.pages.count > 1 {
            for idx in session.pages.indices {
                let btn = NSButton(title: "\(idx + 1)", target: self, action: #selector(handlePagePillClick(_:)))
                btn.tag = idx
                btn.isBordered = false
                btn.wantsLayer = true
                btn.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: idx == session.activePageIndex ? .bold : .regular)
                btn.layer?.cornerRadius = 4
                if idx == session.activePageIndex {
                    btn.layer?.backgroundColor = layerColor(style.accent.withAlphaComponent(0.22))
                    btn.contentTintColor = style.accent
                } else {
                    btn.layer?.backgroundColor = layerColor(style.pillBackground)
                    btn.contentTintColor = style.secondaryInk
                }
                // 入力するたびに題名が変わるため，表示するときに調べる．
                btn.addToolTip(NSRect(origin: .zero, size: Self.pagePillSize), owner: self, userData: nil)
                btn.setAccessibilityLabel(L10n.tr(ja: "ページ \(idx + 1)", en: "Page \(idx + 1)"))
                btn.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    btn.widthAnchor.constraint(equalToConstant: Self.pagePillSize.width),
                    btn.heightAnchor.constraint(equalToConstant: Self.pagePillSize.height),
                ])
                pagesStack.addArrangedSubview(btn)
            }
        }

        if isShownInHeader(.addPage) && session.pages.count < MemoSession.maxPages {
            pagesStack.addArrangedSubview(addPageButton)
        }
        updateHeaderFit()
    }

    /// ページの番号にマウスを乗せたときに表示する，題名と行数．
    func pageToolTip(at index: Int) -> String {
        let shortcut = L10n.tr(ja: "ページ \(index + 1) (⌘⇧[ / ⌘⇧])", en: "Page \(index + 1) (⌘⇧[ / ⌘⇧])")
        guard let session = loadedContextID.flatMap({ store.session(for: $0) }), session.pages.indices.contains(index)
        else { return shortcut }
        let page = session.pages[index]
        guard let title = page.title else {
            return L10n.tr(ja: "空のページ", en: "Empty page") + "\n" + shortcut
        }
        let details = "\(L10n.lineCount(page.lineCount)) · \(shortcut)"
        // ツールチップは別のウインドウに出るため，画面共有や録画に映る．
        return AppPreferences.shared.isExcludedFromCapture ? details : "\(title)\n\(details)"
    }

    private func updatePinAppearance(isPinned: Bool) {
        if isPinned {
            pinButton.image = NSImage(
                systemSymbolName: "pin.fill", accessibilityDescription: L10n.tr(ja: "最前面の固定を解除", en: "Unpin from Top")
            )
            pinButton.contentTintColor = style.accent
        } else {
            pinButton.image = NSImage(
                systemSymbolName: "pin", accessibilityDescription: L10n.tr(ja: "最前面に固定", en: "Pin on Top")
            )
            pinButton.contentTintColor = style.secondaryInk
        }
    }

    private func updateCollapseAppearance(isCollapsed: Bool) {
        collapseButton.image = NSImage(
            systemSymbolName: isCollapsed ? "chevron.down" : "chevron.up",
            accessibilityDescription: isCollapsed
                ? L10n.tr(ja: "メモを広げる", en: "Expand") : L10n.tr(ja: "メモを折りたたむ", en: "Collapse")
        )
        collapseButton.contentTintColor = isCollapsed ? style.accent : style.secondaryInk
        updateHeaderFit()
        updateHeaderVisibility(animated: false)
    }

    private func updateLabelColors() {
        let colorTag = loadedContextID.flatMap { store.session(for: $0) }?.colorTag ?? .none
        colorButton.setAccessibilityValue(colorTag.displayName)
        if let label = style.label {
            accentStrip.layer?.backgroundColor = layerColor(label)
            colorButton.layer?.backgroundColor = layerColor(label)
            colorButton.layer?.borderWidth = 0
        } else {
            colorButton.layer?.backgroundColor = NSColor.clear.cgColor
            colorButton.layer?.borderWidth = 1.2
            colorButton.layer?.borderColor = layerColor(style.faintInk)
        }
    }

    /// CALayer の色は外観に追従しないため，メモの外観での色に決める．
    private func layerColor(_ color: NSColor) -> CGColor {
        var resolved = color.cgColor
        panel.effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = color.cgColor
        }
        return resolved
    }

    private func showCopyFeedback() {
        copyButton.image = NSImage(
            systemSymbolName: "checkmark", accessibilityDescription: L10n.tr(ja: "コピーしました", en: "Copied")
        )
        copyButton.contentTintColor = style.done
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.copyButton.image = NSImage(
                systemSymbolName: "doc.on.doc", accessibilityDescription: L10n.tr(ja: "全文をコピー", en: "Copy All")
            )
            self?.copyButton.contentTintColor = self?.style.secondaryInk
        }
        showStatusToast(L10n.tr(ja: "コピー済", en: "Copied"))
    }

    private func showStatusToast(_ message: String, color: NSColor? = nil) {
        statusToastWorkItem?.cancel()
        countLabel.stringValue = message
        countLabel.textColor = color ?? style.done
        updateCountVisibility()

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.statusToastWorkItem = nil
            self.updateSelectionStatus(text: self.textView.string)
        }
        statusToastWorkItem = item
        updateHeaderVisibility(animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: item)
    }

    private func defaultExportFilename(for session: MemoSession) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let ts = formatter.string(from: Date())
        let base = EditorTextHelpers.sanitizeExportFilename(session.displayName)
        return "\(base)-\(ts).md"
    }

    private func initialFrame(relativeTo terminalFrame: NSRect?, size: NSSize) -> NSRect {
        let targetScreen: NSScreen?
        if let tf = terminalFrame {
            let center = NSPoint(x: tf.midX, y: tf.midY)
            targetScreen = NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? NSScreen.screens.first(where: { $0.frame.intersects(tf) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
        } else {
            targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
        }

        guard let screen = targetScreen else {
            return NSRect(x: 200, y: 200, width: size.width, height: size.height)
        }
        let visible = screen.visibleFrame
        let w = max(Self.expandedMinSize.width, min(size.width, visible.width - 32))
        let h = max(Self.expandedMinSize.height, min(size.height, visible.height - 32))

        var x = visible.maxX - w - 24
        var y = visible.maxY - h - 48

        if let tf = terminalFrame {
            if tf.maxX + 12 + w <= visible.maxX {
                x = tf.maxX + 12
                y = min(tf.maxY - h, visible.maxY - h - 12)
            } else if tf.minX - 12 - w >= visible.minX {
                x = tf.minX - 12 - w
                y = min(tf.maxY - h, visible.maxY - h - 12)
            } else {
                x = tf.maxX - w - 20
                y = tf.maxY - h - 54
            }
        }

        return clampedFrame(NSRect(x: x, y: y, width: w, height: h), on: screen, allowCollapsedHeight: false)
    }

    /// 2 つの画面にまたがるメモは，広く見えていたほうの画面に出す．
    static func indexOfLargestOverlap(with rect: NSRect, among frames: [NSRect]) -> Int? {
        let areas = frames.map { frame -> CGFloat in
            let overlap = frame.intersection(rect)
            return overlap.width * overlap.height
        }
        guard let largest = areas.max(), largest > 0 else { return nil }
        return areas.firstIndex(of: largest)
    }

    private func clampedFrame(
        _ rect: NSRect,
        on preferredScreen: NSScreen? = nil,
        allowCollapsedHeight: Bool
    ) -> NSRect {
        let screen = preferredScreen
            ?? Self.indexOfLargestOverlap(with: rect, among: NSScreen.screens.map(\.visibleFrame)).map { NSScreen.screens[$0] }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return rect }

        let minH = allowCollapsedHeight ? Self.headerHeight : Self.expandedMinSize.height
        let w = min(max(rect.width, Self.expandedMinSize.width), visible.width)
        let h = min(max(rect.height, minH), visible.height)
        let x = min(max(rect.origin.x, visible.minX), visible.maxX - w)
        let y = min(max(rect.origin.y, visible.minY), visible.maxY - h)
        return NSRect(x: x, y: y, width: w, height: h)
    }

    private func undoManagerForPage(_ pageID: UUID) -> UndoManager {
        if let existing = undoManagers[pageID] {
            return existing
        }
        let created = UndoManager()
        undoManagers[pageID] = created
        return created
    }

    private func handleEditorDidChange() {
        if let activeID = loadedContextID ?? store.activeContextID {
            var session = store.ensureSession(contextID: activeID)
            if let loadedPageID,
               let idx = session.pages.firstIndex(where: { $0.id == loadedPageID })
            {
                session.pages[idx].text = editedText
            } else {
                session.currentPage.text = editedText
            }
            session.updatedAt = Date()
            store.updateSession(session)
            updateSelectionStatus(text: session.currentPage.text)
            updateSecretWarning()
        }
        highlighter.update()
        textView.needsDisplay = true
        refreshPreview()
        onStateChanged?()
    }

    // MARK: - NSWindowDelegate

    /// 閲覧モードの ⌘Z も，編集画面と同じ取り消し履歴に届ける．
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        textView.undoManager
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        closeCurrentSession()
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshSentState()
    }

    func windowDidResignKey(_ notification: Notification) {
        addPendingCommandTexts()
    }

    /// 利用者が変えた大きさを，次に開くメモと，次の起動でも使う．
    func windowDidEndLiveResize(_ notification: Notification) {
        guard let loadedContextID, store.session(for: loadedContextID)?.isCollapsed == false else { return }
        AppPreferences.shared.memoSize = panel.frame.size
    }

    func windowDidMove(_ notification: Notification) {
        guard !isApplyingProgrammaticState, panel.isVisible, let activeID = loadedContextID else { return }
        let f = panel.frame
        var session = store.ensureSession(contextID: activeID)
        if session.isCollapsed {
            let preservedHeight = session.expandedHeight ?? 320
            session.frame = SessionRect(
                x: f.origin.x,
                y: f.maxY - preservedHeight,
                width: f.size.width,
                height: preservedHeight
            )
        } else {
            session.frame = SessionRect(x: f.origin.x, y: f.origin.y, width: f.size.width, height: f.size.height)
        }
        store.updateSession(session)
    }

    func windowDidResize(_ notification: Notification) {
        updateHeaderFit()
        guard !isApplyingProgrammaticState, panel.isVisible, let activeID = loadedContextID else { return }
        let f = panel.frame
        var session = store.ensureSession(contextID: activeID)
        if !session.isCollapsed {
            session.frame = SessionRect(x: f.origin.x, y: f.origin.y, width: f.size.width, height: f.size.height)
            session.expandedHeight = f.size.height
            store.updateSession(session)
        }
    }

    // MARK: - NSTextViewDelegate

    func textViewDidChangeSelection(_ notification: Notification) {
        updateSelectionStatus(text: textView.string)
    }

    /// 右クリックのメニューからも，選択範囲を送れるようにする．
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        guard view.selectedRange().length > 0 else { return menu }
        let items = [
            NSMenuItem(
                title: L10n.tr(ja: "選択範囲をターミナルへ貼り付け (⌘↩)", en: "Paste Selection to Terminal (⌘↩)"),
                action: #selector(sendToTerminalPasteOnly), keyEquivalent: ""
            ),
            NSMenuItem(
                title: L10n.tr(ja: "選択範囲を送信して実行 (⇧⌘↩)", en: "Send & Submit Selection (⇧⌘↩)"),
                action: #selector(sendToTerminalAndSubmit), keyEquivalent: ""
            ),
        ]
        items.forEach { $0.target = self }
        let extractItems = canExtractSelection ? [makeExtractSelectionItem()] : []
        menu.items = items + extractItems + [.separator()] + menu.items
        return menu
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        if let loadedPageID {
            return undoManagerForPage(loadedPageID)
        }
        if let activeID = store.activeContextID, let s = store.session(for: activeID) {
            return undoManagerForPage(s.currentPage.id)
        }
        return nil
    }

    func textDidChange(_ notification: Notification) {
        guard !isApplyingProgrammaticState else { return }
        handleEditorDidChange()
        if !unmarkedInstructions.isEmpty, !textView.hasMarkedText() {
            // 変換を確定する処理が終わってから書き換える．
            DispatchQueue.main.async { [weak self] in
                self?.markSentInstructions()
            }
        }
        if !pendingCommandTexts.isEmpty, !textView.hasMarkedText() {
            DispatchQueue.main.async { [weak self] in
                self?.addPendingCommandTexts()
            }
        }
    }
}

extension MemoWindowController: NSViewToolTipOwner {
    func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?
    ) -> String {
        pageToolTip(at: view.tag)
    }
}
