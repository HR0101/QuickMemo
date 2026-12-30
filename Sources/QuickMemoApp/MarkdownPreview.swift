import AppKit
import Foundation

private extension NSAttributedString.Key {
    /// 元の文章での，チェックボックスの位置．
    static let checkboxOffset = NSAttributedString.Key("QuickMemo.checkboxOffset")
    /// リストの記号と本文をそろえるためのタブ．メモの内容には含まれない．
    static let layoutTab = NSAttributedString.Key("QuickMemo.layoutTab")
    /// 言語名とコピーボタンを重ねるコード．値は RenderedCodeBlock．
    static let codeBlock = NSAttributedString.Key("QuickMemo.codeBlock")
}

/// 閲覧モードの表示．元の文章は持たず，編集が必要な操作は呼び出し元に任せる．
@MainActor
final class MarkdownPreview: NSScrollView {
    let textView: MarkdownPreviewTextView

    init() {
        // 表と引用の枠は TextKit 1 で描く．
        textView = MarkdownPreviewTextView(usingTextLayoutManager: false)
        super.init(frame: .zero)

        borderType = .noBorder
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        drawsBackground = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 14, height: 12)
        textView.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        textView.setAccessibilityLabel(L10n.tr(ja: "メモ（閲覧モード）", en: "Memo (view mode)"))
        documentView = textView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var scrollY: CGFloat {
        get { contentView.bounds.origin.y }
        set {
            // 表示位置を決める前に，全体の高さを確定させる．
            if let layoutManager = textView.layoutManager, let container = textView.textContainer {
                layoutManager.ensureLayout(for: container)
            }
            contentView.scroll(to: NSPoint(x: 0, y: min(max(0, newValue), maxScrollY)))
            reflectScrolledClipView(contentView)
        }
    }

    var maxScrollY: CGFloat {
        max(0, textView.frame.height - contentView.bounds.height)
    }

    func render(_ markdown: String, style: MemoStyle, fontSize: CGFloat) {
        let rendered = MarkdownRenderer(style: style, fontSize: fontSize).render(MarkdownParser.blocks(in: markdown))
        textView.placeholderAttributes = style.placeholderAttributes(fontSize: fontSize)
        textView.textStorage?.setAttributedString(rendered)
        textView.rebuildCodeHeaders(style: style, fontSize: fontSize)
        textView.needsDisplay = true
    }

    /// 編集モードの間は，隠れた表示にメモの内容を残さない．
    func clear() {
        textView.removeCodeHeaders()
        textView.clearCheckboxFocus()
        guard textView.textStorage?.length != 0 else { return }
        textView.string = ""
    }
}

@MainActor
final class MarkdownPreviewTextView: NSTextView {
    var onEscapePressed: (() -> Void)?
    var onCheckboxClicked: ((_ offset: Int) -> Void)?
    var onLinkClicked: ((URL) -> Void)?
    var undoManagerProvider: (() -> UndoManager?)?
    var placeholderAttributes: [NSAttributedString.Key: Any] = [:]
    /// コードのコピー先．
    var pasteboard = NSPasteboard.general

    private static let escapeKeyCode: UInt16 = 53
    private static let tabKeyCode: UInt16 = 48
    private static let spaceKeyCode: UInt16 = 49
    private static let focusRingWidth: CGFloat = 2
    private static let focusRingRadius: CGFloat = 4
    /// キーボードで選んでいるチェックボックス．元の文章での位置で覚え，表示を作り直しても保つ．
    private var focusedCheckbox: Int? {
        didSet {
            if focusedCheckbox != oldValue { needsDisplay = true }
        }
    }
    private var codeHeaders: [(header: CodeBlockHeader, range: NSRange)] = []

    // allowsUndo がオフだと delegate に問い合わせないため，編集画面の取り消し履歴を直接返す．
    override var undoManager: UndoManager? { undoManagerProvider?() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            drawPlaceholder(
                L10n.tr(ja: "空のページです  (⌘E で編集)", en: "This page is empty  (⌘E to edit)"),
                attributes: placeholderAttributes
            )
        }
        drawCheckboxFocus()
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch event.keyCode {
        case Self.tabKeyCode where modifiers.isSubset(of: .shift) && moveCheckboxFocus(forward: modifiers.isEmpty):
            return
        case Self.spaceKeyCode where modifiers.isEmpty && focusedCheckbox != nil:
            toggleFocusedCheckbox()
            return
        case Self.escapeKeyCode:
            break
        default:
            super.keyDown(with: event)
            return
        }
        // 検索中の Esc は，メモではなく検索バーを閉じる．
        if let scrollView = enclosingScrollView, scrollView.isFindBarVisible {
            scrollView.isFindBarVisible = false
        } else {
            onEscapePressed?()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1, let offset = checkboxOffset(at: convert(event.locationInWindow, from: nil)) {
            onCheckboxClicked?(offset)
            return
        }
        super.mouseDown(with: event)
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        // 解析時に許可した URL だけがリンクになっている．
        guard let url = link as? URL else { return }
        onLinkClicked?(url)
    }

    // MARK: - キーボードでのチェックボックスの操作

    /// 表示の順に並べた，元の文章での位置と，表示での範囲．
    private var checkboxes: [(offset: Int, range: NSRange)] {
        guard let textStorage else { return [] }
        var result: [(offset: Int, range: NSRange)] = []
        textStorage.enumerateAttribute(.checkboxOffset, in: NSRange(location: 0, length: textStorage.length)) { value, range, _ in
            if let offset = value as? Int { result.append((offset, range)) }
        }
        return result
    }

    var hasCheckbox: Bool { !checkboxes.isEmpty }

    /// 選んでいるチェックボックスを切り替える．選んでいなければ，見えている最初のものを選ぶだけにする．
    func toggleFocusedCheckbox() {
        guard let focusedCheckbox, checkboxes.contains(where: { $0.offset == focusedCheckbox }) else {
            focusedCheckbox = nil
            _ = moveCheckboxFocus(forward: true)
            return
        }
        onCheckboxClicked?(focusedCheckbox)
        announceFocusedCheckbox()
    }

    func clearCheckboxFocus() {
        focusedCheckbox = nil
    }

    /// 端まで進んだら選択を外し，ほかのボタンへ移れるようにする．
    /// - Returns: 選ぶチェックボックスがなければ false．
    private func moveCheckboxFocus(forward: Bool) -> Bool {
        let boxes = checkboxes
        let next: Int?
        if let index = boxes.firstIndex(where: { $0.offset == focusedCheckbox }) {
            next = boxes.indices.contains(index + (forward ? 1 : -1)) ? index + (forward ? 1 : -1) : nil
        } else if forward {
            next = boxes.firstIndex { visibleRect.minY <= (checkboxRect($0.range)?.minY ?? 0) } ?? boxes.indices.first
        } else {
            next = boxes.lastIndex { visibleRect.maxY >= (checkboxRect($0.range)?.maxY ?? 0) } ?? boxes.indices.last
        }
        guard let next else {
            focusedCheckbox = nil
            return false
        }
        focusedCheckbox = boxes[next].offset
        scrollRangeToVisible(boxes[next].range)
        announceFocusedCheckbox()
        return true
    }

    private func checkboxRect(_ range: NSRange) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    private func drawCheckboxFocus() {
        guard let focusedCheckbox, let box = checkboxes.first(where: { $0.offset == focusedCheckbox }),
              let rect = checkboxRect(box.range)
        else { return }
        let ring = NSBezierPath(
            roundedRect: rect.insetBy(dx: -Self.focusRingWidth, dy: 0), xRadius: Self.focusRingRadius, yRadius: Self.focusRingRadius
        )
        ring.lineWidth = Self.focusRingWidth
        NSColor.keyboardFocusIndicatorColor.setStroke()
        ring.stroke()
    }

    /// 選んだ項目と状態を，VoiceOver に読ませる．
    private func announceFocusedCheckbox() {
        guard let box = checkboxes.first(where: { $0.offset == focusedCheckbox }) else { return }
        let source = string as NSString
        let line = source.substring(with: source.lineRange(for: box.range)).split(separator: "\t", maxSplits: 1).last ?? ""
        let state = source.substring(with: box.range) == MarkdownRenderer.checkedBox
            ? L10n.tr(ja: "完了", en: "completed")
            : L10n.tr(ja: "未完了", en: "not completed")
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: "\(line.trimmingCharacters(in: .whitespacesAndNewlines)), \(state)",
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    /// 幅が変わると，折り返しによってコードの位置も変わる．
    override func setFrameSize(_ newSize: NSSize) {
        let oldWidth = frame.width
        super.setFrameSize(newSize)
        if frame.width != oldWidth { layoutCodeHeaders() }
    }

    func rebuildCodeHeaders(style: MemoStyle, fontSize: CGFloat) {
        removeCodeHeaders()
        guard let textStorage else { return }
        let whole = NSRange(location: 0, length: textStorage.length)
        textStorage.enumerateAttribute(.codeBlock, in: whole) { value, range, _ in
            guard let block = value as? RenderedCodeBlock else { return }
            let header = CodeBlockHeader(block: block, style: style, fontSize: fontSize, pasteboard: pasteboard)
            header.frame.size.height = CodeBlockHeader.height(fontSize: fontSize)
            addSubview(header)
            codeHeaders.append((header, range))
        }
        layoutCodeHeaders()
    }

    func removeCodeHeaders() {
        codeHeaders.forEach { $0.header.removeFromSuperview() }
        codeHeaders = []
    }

    /// 文字の表示に重ねたボタンは，自動では VoiceOver に伝わらない．
    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + NSAccessibility.unignoredChildren(from: codeHeaders.map(\.header))
    }

    private func layoutCodeHeaders() {
        guard !codeHeaders.isEmpty, let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        for (header, range) in codeHeaders {
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let box = layoutManager.boundsRect(for: header.block.box, glyphRange: glyphs)
            header.frame = NSRect(
                x: box.minX + textContainerOrigin.x, y: box.minY + textContainerOrigin.y,
                width: box.width, height: header.frame.height
            )
            header.needsLayout = true
        }
    }

    // ドラッグでウインドウを動かさず，文字を選択できるようにする．
    override var mouseDownCanMoveWindow: Bool { false }

    /// 選択範囲の文字．表示のためのタブは，シェルの補完が働かないよう空白に置き換える．
    var selectedText: String {
        guard let selection = textStorage?.attributedSubstring(from: selectedRange()) else { return "" }
        let text = NSMutableString(string: selection.string)
        selection.enumerateAttribute(.layoutTab, in: NSRange(location: 0, length: selection.length)) { value, range, _ in
            if value != nil { text.replaceCharacters(in: range, with: " ") }
        }
        return text as String
    }

    /// 表示用の色や大きさが貼り付け先に残らないよう，文字だけをコピーする．
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let plainText: Set<String> = [NSPasteboard.PasteboardType.string.rawValue, "NSStringPboardType"]
        return super.writablePasteboardTypes.filter { plainText.contains($0.rawValue) }
    }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        pasteboard.setString(selectedText, forType: type)
    }

    private func checkboxOffset(at point: NSPoint) -> Int? {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return nil }
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let index = layoutManager.characterIndex(
            for: containerPoint, in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil
        )
        guard index < textStorage.length else { return nil }
        var range = NSRange()
        guard let offset = textStorage.attribute(.checkboxOffset, at: index, effectiveRange: &range) as? Int else {
            return nil
        }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer).insetBy(dx: -4, dy: -3)
        return box.contains(containerPoint) ? offset : nil
    }
}

extension NSTextView {
    func drawPlaceholder(_ text: String, attributes: [NSAttributedString.Key: Any]) {
        let inset = textContainerInset
        let linePadding = textContainer?.lineFragmentPadding ?? 5
        let rect = NSRect(
            x: inset.width + linePadding,
            y: inset.height,
            width: max(0, bounds.width - (inset.width + linePadding) * 2),
            height: max(0, bounds.height - inset.height * 2)
        )
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}

/// 解析したブロックを，表示用の文字列に変換する．
@MainActor
private struct MarkdownRenderer {
    private static let headingScales: [CGFloat] = [1.5, 1.3, 1.15, 1.05, 1, 1]
    private static let gapHeight: CGFloat = 8
    private static let listSpacing: CGFloat = 2
    private static let bullets = ["•", "◦", "▪"]
    static let checkedBox = "☑"

    let style: MemoStyle
    let fontSize: CGFloat

    /// 段落の後の余白．罫線のあるテーマでは，1行空けて行の位置をそろえる．
    private var blockSpacing: CGFloat { style.pitch(fontSize: fontSize) ?? Self.gapHeight }
    private var listSpacing: CGFloat { style.isPitchFixed ? 0 : Self.listSpacing }
    private var headingSpacing: CGFloat { style.isPitchFixed ? 0 : Self.gapHeight }

    func render(_ blocks: [MarkdownBlock]) -> NSAttributedString {
        let output = NSMutableAttributedString()
        append(blocks, to: output, containers: [], color: style.ink)
        return output
    }

    private func append(
        _ blocks: [MarkdownBlock],
        to output: NSMutableAttributedString,
        containers: [NSTextBlock],
        color: NSColor
    ) {
        for (index, block) in blocks.enumerated() {
            let isLast = index == blocks.count - 1
            switch block {
            case .heading(let level, let text):
                let size = fontSize * Self.headingScales[min(level, Self.headingScales.count) - 1]
                let paragraph = paragraphStyle(containers, spacing: headingSpacing)
                paragraph.paragraphSpacingBefore = output.length == 0 ? 0 : headingSpacing
                // 引用の中では，引用の文字の色に合わせる．
                let headingColor = containers.isEmpty ? style.heading : color
                appendLine(inline(text, size: size, isBold: true, color: headingColor), paragraph, to: output)

            case .paragraph(let lines):
                for (lineIndex, line) in lines.enumerated() {
                    let spacing = lineIndex == lines.count - 1 ? blockSpacing : 0
                    appendLine(inline(line, color: color), paragraphStyle(containers, spacing: spacing), to: output)
                }

            case .listItem(let depth, let marker, let lines):
                var isLastItem = true
                if index + 1 < blocks.count, case .listItem = blocks[index + 1] { isLastItem = false }
                appendListItem(
                    depth: depth, marker: marker, lines: lines, isLast: isLastItem,
                    to: output, containers: containers, color: color
                )

            case .quote(let inner):
                let bar = NSTextBlock()
                bar.setContentWidth(100, type: .percentageValueType)
                bar.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
                bar.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
                bar.setBorderColor(style.faintInk)
                append(inner, to: output, containers: containers + [bar], color: style.secondaryInk)
                if !isLast { appendGap(to: output, containers: containers) }

            case .code(let language, let lines):
                let box = NSTextBlock()
                let codeBlock = RenderedCodeBlock(language: language, lines: lines, box: box)
                box.setContentWidth(100, type: .percentageValueType)
                box.setWidth(8, type: .absoluteValueType, for: .padding)
                if codeBlock.needsHeader {
                    let height = CodeBlockHeader.height(fontSize: fontSize)
                    box.setWidth(height, type: .absoluteValueType, for: .padding, edge: .minY)
                }
                box.backgroundColor = style.codeBackground
                let paragraph = freeParagraphStyle(containers + [box])
                let start = output.length
                for line in lines.isEmpty ? [""] : lines {
                    let text = NSMutableAttributedString(string: line, attributes: [
                        .font: style.codeFont(size: fontSize), .foregroundColor: color,
                    ])
                    appendLine(text, paragraph, to: output)
                }
                if codeBlock.needsHeader {
                    let range = NSRange(location: start, length: output.length - start)
                    output.addAttribute(.codeBlock, value: codeBlock, range: range)
                }
                if !isLast { appendGap(to: output, containers: containers) }

            case .table(let table):
                append(table, to: output, containers: containers, color: color)
                if !isLast { appendGap(to: output, containers: containers) }

            case .rule:
                let line = NSTextBlock()
                line.setContentWidth(100, type: .percentageValueType)
                line.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
                line.setWidth(Self.gapHeight, type: .absoluteValueType, for: .margin, edge: .minY)
                line.setBorderColor(style.border)
                // 線だけを残し，空行の高さを取らない．
                appendLine(NSMutableAttributedString(), gapStyle(containers + [line]), to: output)
            }
        }
    }

    private func appendListItem(
        depth: Int,
        marker: MarkdownListMarker,
        lines: [String],
        isLast: Bool,
        to output: NSMutableAttributedString,
        containers: [NSTextBlock],
        color: NSColor
    ) {
        let markerText: NSMutableAttributedString
        var textColor = color
        var isDone = false
        switch marker {
        case .bullet:
            markerText = NSMutableAttributedString(
                string: Self.bullets[depth % Self.bullets.count],
                attributes: [.font: style.typeface.font(size: fontSize), .foregroundColor: style.secondaryInk]
            )
        case .number(let number):
            markerText = NSMutableAttributedString(string: number, attributes: [
                .font: style.numberFont(size: fontSize),
                .foregroundColor: style.secondaryInk,
            ])
        case .checkbox(let isChecked, let offset):
            isDone = isChecked
            if isChecked { textColor = style.secondaryInk }
            markerText = NSMutableAttributedString(string: isChecked ? Self.checkedBox : "☐", attributes: [
                .font: NSFont.systemFont(ofSize: fontSize * 1.15),
                .foregroundColor: isChecked ? style.done : style.accent,
                .checkboxOffset: offset,
                .cursor: NSCursor.pointingHand,
            ])
        }

        let step = fontSize * 1.6
        let start = CGFloat(depth) * step
        // 桁の多い番号でも，本文と重ならないようにする．
        let textStart = start + max(step, markerText.size().width + fontSize * 0.5)
        for (index, line) in lines.enumerated() {
            let isLastLine = index == lines.count - 1
            let paragraph = paragraphStyle(
                containers, spacing: isLastLine ? (isLast ? blockSpacing : listSpacing) : 0
            )
            paragraph.firstLineHeadIndent = index == 0 ? start : textStart
            paragraph.headIndent = textStart
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: textStart)]

            let text = inline(line, color: textColor)
            if isDone {
                text.addAttribute(
                    .strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
                    range: NSRange(location: 0, length: text.length)
                )
            }
            if index == 0 {
                text.insert(NSAttributedString(string: "\t", attributes: [.layoutTab: true]), at: 0)
                text.insert(markerText, at: 0)
            }
            appendLine(text, paragraph, to: output)
        }
    }

    private func append(
        _ table: MarkdownTable,
        to output: NSMutableAttributedString,
        containers: [NSTextBlock],
        color: NSColor
    ) {
        let grid = NSTextTable()
        grid.numberOfColumns = table.alignments.count
        grid.collapsesBorders = true
        grid.setContentWidth(100, type: .percentageValueType)
        for (rowIndex, row) in table.rows.enumerated() {
            let isHeader = rowIndex == 0
            for (column, text) in row.enumerated() {
                let cell = NSTextTableBlock(
                    table: grid, startingRow: rowIndex, rowSpan: 1, startingColumn: column, columnSpan: 1
                )
                cell.setWidth(1, type: .absoluteValueType, for: .border)
                cell.setWidth(5, type: .absoluteValueType, for: .padding)
                cell.setBorderColor(style.border)
                if isHeader { cell.backgroundColor = style.codeBackground }
                let paragraph = freeParagraphStyle(containers + [cell])
                switch table.alignments[column] {
                case .left: paragraph.alignment = .left
                case .center: paragraph.alignment = .center
                case .right: paragraph.alignment = .right
                }
                appendLine(inline(text, isBold: isHeader, color: color), paragraph, to: output)
            }
        }
    }

    // MARK: - 部品

    /// 枠や表の直後に置く余白．枠の margin は，続く枠との間では効かないため使わない．
    private func appendGap(to output: NSMutableAttributedString, containers: [NSTextBlock]) {
        appendLine(NSMutableAttributedString(), gapStyle(containers), to: output)
    }

    private func appendLine(
        _ text: NSMutableAttributedString,
        _ paragraph: NSParagraphStyle,
        to output: NSMutableAttributedString
    ) {
        text.append(NSAttributedString(string: "\n", attributes: [.font: style.typeface.font(size: fontSize)]))
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        output.append(text)
    }

    private func paragraphStyle(_ containers: [NSTextBlock], spacing: CGFloat) -> NSMutableParagraphStyle {
        let paragraph = style.paragraphStyle(fontSize: fontSize)
        paragraph.paragraphSpacing = spacing
        paragraph.textBlocks = containers
        return paragraph
    }

    /// コードと表の段落．罫線のあるテーマでも，行の高さを固定しない．
    private func freeParagraphStyle(_ containers: [NSTextBlock]) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.freeLineSpacing
        paragraph.textBlocks = containers
        return paragraph
    }

    /// 文字のない，余白だけの段落．
    private func gapStyle(_ containers: [NSTextBlock]) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.maximumLineHeight = Self.gapHeight
        paragraph.textBlocks = containers
        return paragraph
    }

    private func inline(
        _ line: String,
        size: CGFloat? = nil,
        isBold: Bool = false,
        color: NSColor
    ) -> NSMutableAttributedString {
        let size = size ?? fontSize
        let output = NSMutableAttributedString()
        for run in MarkdownParser.runs(in: line) {
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: color]
            if run.style.contains(.code) {
                attributes[.font] = style.codeFont(size: size)
                attributes[.backgroundColor] = style.codeBackground
            } else {
                let textAttributes = style.textAttributes(size: size, isBold: isBold || run.style.contains(.bold))
                attributes.merge(textAttributes) { $1 }
            }
            if run.style.contains(.italic) {
                attributes[.obliqueness] = MemoStyle.italicSlant
            }
            if run.style.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if let url = run.url {
                attributes[.link] = url
                attributes[.toolTip] = url.absoluteString
                attributes[.foregroundColor] = style.link
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            output.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return output
    }
}
