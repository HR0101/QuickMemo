import AppKit

/// パレットから実行する操作．メニューの項目をそのまま使い，名前とショートカットがずれないようにする．
@MainActor
struct PaletteCommand {
    /// 「ターミナルへ貼り付け (⌘↩)」のように，名前に含まれるショートカット．
    private static let shortcutInTitle = try? NSRegularExpression(pattern: #"^(.+?) \(([⌃⌥⇧⌘]+[^)]*)\)$"#)

    let title: String
    let shortcut: String
    private let item: NSMenuItem

    init?(_ item: NSMenuItem) {
        guard item.action != nil else { return nil }
        self.item = item
        let whole = item.title as NSString
        let match = Self.shortcutInTitle?.firstMatch(in: item.title, range: NSRange(location: 0, length: whole.length))
        title = match.map { whole.substring(with: $0.range(at: 1)) } ?? item.title
        shortcut = match.map { whole.substring(with: $0.range(at: 2)) } ?? Self.shortcut(of: item)
    }

    var isOn: Bool {
        item.state == .on
    }

    func perform() {
        guard let action = item.action else { return }
        NSApp.sendAction(action, to: item.target, from: item)
    }

    /// メニューの中で，今使えるメモの操作を集める．
    static func available(in menu: NSMenu, target: MemoWindowController) -> [PaletteCommand] {
        menu.items.flatMap { item -> [PaletteCommand] in
            if let submenu = item.submenu { return available(in: submenu, target: target) }
            guard item.target === target, target.isAvailableInPalette(item) else { return [] }
            return PaletteCommand(item).map { [$0] } ?? []
        }
    }

    private static func shortcut(of item: NSMenuItem) -> String {
        /// ⇧ を押して入力する記号は，⇧ を押さないときのキーで表す．
        let shiftedKeys = ["{": "[", "}": "]"]
        let key = item.keyEquivalent
        guard !key.isEmpty else { return "" }
        var flags = item.keyEquivalentModifierMask
        if key != key.lowercased() || shiftedKeys[key] != nil { flags.insert(.shift) }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + (shiftedKeys[key] ?? key).uppercased()
    }
}

/// パレットで探せるもの．
@MainActor
struct PaletteContent {
    var pages = PageSearch([], shownPageID: nil)
    var commands: [PaletteCommand] = []
    var history = SendHistory()
    /// 送信履歴だけを探すか．
    var isHistoryOnly = false
    /// 保存がオフで，履歴を残していないか．
    var isHistoryOff = false
}

/// パレットに並べる 1 件．
@MainActor
enum PaletteItem {
    case page(PageSearchResult)
    case command(PaletteCommand)
    case sent(SentText)

    /// 先頭に付けると，操作だけを探す．
    private static let commandPrefix = ">"

    static func items(for query: String, in content: PaletteContent) -> [PaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !content.isHistoryOnly else { return content.history.search(trimmed).map(PaletteItem.sent) }
        let isCommandOnly = trimmed.hasPrefix(commandPrefix) || trimmed.hasPrefix("＞")
        let terms = MemoSearch.terms(in: isCommandOnly ? String(trimmed.dropFirst()) : trimmed)
        let matches = content.commands.filter { command in terms.allSatisfy { MemoSearch.contains(command.title, $0) } }
        guard !isCommandOnly else { return matches.map(PaletteItem.command) }

        // 操作の名前を最初から入力したときは，その操作をすぐに実行できるようにする．
        let isNamed: (PaletteCommand) -> Bool = { command in
            terms.first.map { MemoSearch.hasPrefix(command.title, $0) } ?? false
        }
        return matches.filter(isNamed).map(PaletteItem.command)
            + content.pages.results(for: trimmed).map(PaletteItem.page)
            + matches.filter { !isNamed($0) }.map(PaletteItem.command)
            // 開いたときの一覧を短くするため，語を入力するまでは履歴を出さない．
            + (terms.isEmpty ? [] : content.history.search(trimmed).map(PaletteItem.sent))
    }
}

private final class PalettePanel: NSPanel {
    var onKeyEquivalent: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKeyEquivalent?(event) == true || super.performKeyEquivalent(with: event)
    }
}

/// メモと操作を，キーボードだけで探して選ぶ画面．
@MainActor
final class CommandPaletteController: NSObject {
    private static let width: CGFloat = 480
    private static let margin: CGFloat = 12
    private static let fieldHeight: CGFloat = 44
    private static let footerHeight: CGFloat = 26
    private static let maxListHeight: CGFloat = 330
    private static let pageRowHeight: CGFloat = 40
    private static let commandRowHeight: CGFloat = 28
    private static let cornerRadius: CGFloat = 10
    /// メモの上端から，パレットの上端までの距離．
    private static let topOffset: CGFloat = 36
    private static let returnKeyCodes: Set<UInt16> = [36, 76]

    var onOpenPage: ((PageSearchResult) -> Void)?
    var onSendPage: ((_ page: PageSearchResult, _ submit: Bool) -> Void)?
    var onInsertSent: ((SentText) -> Void)?
    var onResend: ((_ item: SentText, _ submit: Bool) -> Void)?

    private let panel: PalettePanel
    private let field = NSTextField()
    private let table = NSTableView()
    private let scrollView = NSScrollView()
    private let footer = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: "")
    private var content = PaletteContent()
    private(set) var items: [PaletteItem] = []
    /// 結果の数に合わせて高さを変えても，動かさない上端．
    private var topLeft = NSPoint.zero

    override init() {
        panel = PalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.fieldHeight),
            styleMask: [.borderless], backing: .buffered, defer: true
        )
        super.init()
        configurePanel()
        configureContent()
    }

    var isShown: Bool {
        panel.isVisible
    }

    func show(over parent: NSWindow, content: PaletteContent) {
        self.content = content
        field.stringValue = ""
        let placeholder = content.isHistoryOnly
            ? L10n.tr(ja: "送信履歴を検索", en: "Search send history")
            : L10n.tr(ja: "メモと操作を検索（> で操作だけ）", en: "Search memos and commands (> for commands)")
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        place(over: parent)
        search()
        panel.level = parent.level
        // メモを画面共有に映さないときは，パレットも映さない．
        panel.sharingType = parent.sharingType
        parent.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    /// - Parameter returnsFocus: メモの操作に戻るか．ほかのウインドウを操作し始めたときは戻らない．
    func close(returnsFocus: Bool = false) {
        guard panel.isVisible else { return }
        let parent = panel.parent
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        // メモの文章を，次に開くまで残さない．
        content = PaletteContent()
        items = []
        table.reloadData()
        if returnsFocus {
            parent?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - 検索と選択

    func search(_ query: String) {
        field.stringValue = query
        search()
    }

    private func search() {
        items = PaletteItem.items(for: field.stringValue, in: content)
        table.reloadData()
        select(0)
        emptyLabel.stringValue = emptyMessage
        emptyLabel.isHidden = !items.isEmpty
        updateHeight()
    }

    private var emptyMessage: String {
        guard content.isHistoryOnly, content.history.items.isEmpty else {
            return L10n.tr(ja: "見つかりません", en: "No Results")
        }
        return content.isHistoryOff
            ? L10n.tr(ja: "メモの保存がオフのため，履歴を残していません", en: "No history is kept while saving memos is off")
            : L10n.tr(ja: "送信履歴はありません", en: "Nothing Sent Yet")
    }

    private func select(_ row: Int) {
        if items.indices.contains(row) {
            table.selectRowIndexes([row], byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        updateFooter()
    }

    private func moveSelection(by offset: Int) {
        guard !items.isEmpty else { return }
        select((table.selectedRow + offset + items.count) % items.count)
    }

    private var selectedItem: PaletteItem? {
        items.indices.contains(table.selectedRow) ? items[table.selectedRow] : nil
    }

    func performSelected() {
        guard let item = selectedItem else { return }
        close(returnsFocus: true)
        switch item {
        case .page(let page): onOpenPage?(page)
        case .command(let command): command.perform()
        case .sent(let sent): onInsertSent?(sent)
        }
    }

    func sendSelected(submit: Bool) {
        switch selectedItem {
        case .page(let page):
            close(returnsFocus: true)
            onSendPage?(page, submit)
        case .sent(let sent):
            close(returnsFocus: true)
            onResend?(sent, submit)
        case .command, nil:
            NSSound.beep()
        }
    }

    @objc private func rowClicked() {
        guard items.indices.contains(table.clickedRow) else { return }
        performSelected()
    }

    private func updateFooter() {
        let sending = L10n.tr(
            ja: "　⌘↩ ターミナルへ貼り付け　⇧⌘↩ 送信して実行", en: "   ⌘↩ Paste to Terminal   ⇧⌘↩ Send & Submit"
        )
        switch selectedItem {
        case .page(let page):
            let open = MemoArchiver.isDetached(page.contextID)
                ? L10n.tr(ja: "↩ 現在のタブへ移して開く", en: "↩ Move to This Tab") : L10n.tr(ja: "↩ 開く", en: "↩ Open")
            footer.stringValue = open + sending
        case .sent:
            footer.stringValue = L10n.tr(ja: "↩ メモに挿入", en: "↩ Insert into Memo") + sending
        case .command:
            footer.stringValue = L10n.tr(ja: "↩ 実行", en: "↩ Run")
        case nil:
            footer.stringValue = L10n.tr(ja: "esc 閉じる", en: "esc Close")
        }
    }

    /// メモの操作に使うキーは，表示していない間のメモを変えないよう，パレットでは使わない．
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if Self.returnKeyCodes.contains(event.keyCode), flags == .command || flags == [.command, .shift] {
            let isComposing = (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
            if !isComposing {
                sendSelected(submit: flags.contains(.shift))
            }
            return true
        }
        switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("w", .command), ("p", [.command, .shift]):
            close(returnsFocus: true)
            return true
        default:
            return false
        }
    }

    // MARK: - 表示

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onKeyEquivalent = { [weak self] event in
            self?.handleKeyEquivalent(event) == true
        }
        panel.setAccessibilityLabel(L10n.tr(ja: "メモと操作を検索", en: "Search Memos and Commands"))
    }

    private func configureContent() {
        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.masksToBounds = true
        panel.contentView = background

        field.font = .systemFont(ofSize: 16)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self

        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .inset
        table.intercellSpacing = .zero
        table.refusesFirstResponder = true
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.automaticallyAdjustsContentInsets = false

        footer.font = .systemFont(ofSize: 10.5)
        footer.textColor = .secondaryLabelColor
        footer.lineBreakMode = .byTruncatingTail
        footer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        emptyLabel.textColor = .secondaryLabelColor

        let separator = NSBox()
        separator.boxType = .separator
        for view in [field, separator, scrollView, footer, emptyLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: Self.margin + 4),
            field.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -Self.margin),
            field.centerYAnchor.constraint(equalTo: background.topAnchor, constant: Self.fieldHeight / 2),
            separator.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            separator.topAnchor.constraint(equalTo: background.topAnchor, constant: Self.fieldHeight),
            scrollView.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -Self.footerHeight),
            footer.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: Self.margin + 4),
            footer.trailingAnchor.constraint(lessThanOrEqualTo: background.trailingAnchor, constant: -Self.margin),
            footer.centerYAnchor.constraint(equalTo: background.bottomAnchor, constant: -Self.footerHeight / 2),
            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])
    }

    /// 結果が最も多いときでも画面に収まる位置に置く．
    private func place(over parent: NSWindow) {
        let maxHeight = Self.fieldHeight + Self.maxListHeight + Self.footerHeight
        var origin = NSPoint(x: parent.frame.midX - Self.width / 2, y: parent.frame.maxY - Self.topOffset)
        if let visible = (parent.screen ?? NSScreen.main)?.visibleFrame {
            origin.x = max(visible.minX + Self.margin, min(origin.x, visible.maxX - Self.width - Self.margin))
            origin.y = min(visible.maxY - Self.margin, max(origin.y, visible.minY + Self.margin + maxHeight))
        }
        topLeft = origin
    }

    private func updateHeight() {
        let rows = items.indices.reduce(0) { $0 + rowHeight($1) }
        // 行の上下にある，表の余白を含める．
        let listHeight = min(Self.maxListHeight, max(Self.pageRowHeight, rows) + Self.margin * 2)
        let height = Self.fieldHeight + listHeight + Self.footerHeight
        panel.setFrame(NSRect(x: topLeft.x, y: topLeft.y - height, width: Self.width, height: height), display: true)
    }

    private func rowHeight(_ row: Int) -> CGFloat {
        switch items[row] {
        case .page, .sent: return Self.pageRowHeight
        case .command: return Self.commandRowHeight
        }
    }
}

extension CommandPaletteController: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        search()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)): performSelected()
        case #selector(NSResponder.cancelOperation(_:)): close(returnsFocus: true)
        // 文字の入力欄しか操作しないため，Tab では移動しない．
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        return true
    }
}

extension CommandPaletteController: NSWindowDelegate {
    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

extension CommandPaletteController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        items.indices.contains(row) ? rowHeight(row) : Self.commandRowHeight
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        PaletteRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard items.indices.contains(row) else { return nil }
        let snippet: String?
        switch items[row] {
        case .page(let page): snippet = content.pages.snippet(for: page, query: field.stringValue)
        case .sent(let sent): snippet = sent.snippet(for: field.stringValue)
        case .command: snippet = nil
        }
        return PaletteCellView(items[row], snippet: snippet)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateFooter()
    }
}

/// 入力欄を操作している間も，選んでいる行を強調して表示する．
private final class PaletteRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

private final class PaletteCellView: NSTableCellView {
    private static let iconWidth: CGFloat = 18
    private static let spacing: CGFloat = 8

    private static let dateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        // 送った直後は「0 秒後」ではなく「今」と表示する．
        formatter.dateTimeStyle = .named
        formatter.locale = Locale(identifier: L10n.isJapanese ? "ja" : "en")
        return formatter
    }()

    /// 選んでいる行では，背景に合わせて白くする文字．
    private let secondaryLabels: [NSTextField]
    private let icon = NSImageView()

    /// - Parameter snippet: 本文で見つかった行．
    init(_ item: PaletteItem, snippet: String? = nil) {
        let title = NSTextField(labelWithString: "")
        let detail = NSTextField(labelWithString: "")
        let trailing = NSTextField(labelWithString: "")
        secondaryLabels = [detail, trailing]
        super.init(frame: .zero)

        let symbolName: String
        switch item {
        case .page(let page):
            let isDetached = MemoArchiver.isDetached(page.contextID)
            symbolName = isDetached ? "archivebox" : "note.text"
            title.stringValue = page.title
            detail.stringValue = [
                snippet,
                isDetached ? L10n.tr(ja: "復元したメモ", en: "Restored memo") : nil,
                page.tabName,
                page.pageCount > 1 ? L10n.tr(ja: "ページ \(page.pageNumber)", en: "Page \(page.pageNumber)") : nil,
            ].compactMap { $0 }.joined(separator: " · ")
        case .command(let command):
            symbolName = "command"
            title.stringValue = command.title
            trailing.stringValue = (command.isOn ? "✓ " : "") + command.shortcut
        case .sent(let sent):
            symbolName = "paperplane"
            title.stringValue = sent.title
            detail.stringValue = [snippet, sent.tabName].compactMap { $0 }.joined(separator: " · ")
            trailing.stringValue = Self.dateFormatter.localizedString(for: sent.sentAt, relativeTo: Date())
        }
        icon.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        textField = title
        imageView = icon
        layOut(title: title, detail: detail, trailing: trailing)
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateColors() }
    }

    private func updateColors() {
        let isSelected = backgroundStyle == .emphasized
        let secondary = isSelected ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.8) : .secondaryLabelColor
        textField?.textColor = isSelected ? .alternateSelectedControlTextColor : .labelColor
        secondaryLabels.forEach { $0.textColor = secondary }
        icon.contentTintColor = secondary
    }

    private func layOut(title: NSTextField, detail: NSTextField, trailing: NSTextField) {
        title.font = .systemFont(ofSize: 13)
        detail.font = .systemFont(ofSize: 11)
        trailing.font = .systemFont(ofSize: 11)
        for label in [title, detail] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let texts = NSStackView(views: detail.stringValue.isEmpty ? [title] : [title, detail])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 1
        for view in [icon, texts, trailing] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.widthAnchor.constraint(equalToConstant: Self.iconWidth),
            texts.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Self.spacing),
            texts.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -Self.spacing),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
    }
}
