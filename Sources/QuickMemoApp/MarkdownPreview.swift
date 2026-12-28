import AppKit
import Foundation

private extension NSAttributedString.Key {
    /// 元の文章での，チェックボックスの位置．
    static let checkboxOffset = NSAttributedString.Key("QuickMemo.checkboxOffset")
    /// リストの記号と本文をそろえるためのタブ．メモの内容には含まれない．
    static let layoutTab = NSAttributedString.Key("QuickMemo.layoutTab")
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

    func render(_ markdown: String, fontSize: CGFloat) {
        let rendered = MarkdownRenderer(fontSize: fontSize).render(MarkdownParser.blocks(in: markdown))
        textView.placeholderFont = NSFont.systemFont(ofSize: fontSize)
        textView.textStorage?.setAttributedString(rendered)
        textView.needsDisplay = true
    }

    /// 編集モードの間は，隠れた表示にメモの内容を残さない．
    func clear() {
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
    var placeholderFont = NSFont.systemFont(ofSize: 14)

    private static let escapeKeyCode: UInt16 = 53

    // allowsUndo がオフだと delegate に問い合わせないため，編集画面の取り消し履歴を直接返す．
    override var undoManager: UndoManager? { undoManagerProvider?() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            drawPlaceholder(
                L10n.tr(ja: "空のページです  (⌘E で編集)", en: "This page is empty  (⌘E to edit)"),
                font: placeholderFont
            )
        }
    }

    override func keyDown(with event: NSEvent) {
        guard event.keyCode == Self.escapeKeyCode else {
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
    func drawPlaceholder(_ text: String, font: NSFont) {
        let inset = textContainerInset
        let linePadding = textContainer?.lineFragmentPadding ?? 5
        let rect = NSRect(
            x: inset.width + linePadding,
            y: inset.height,
            width: max(0, bounds.width - (inset.width + linePadding) * 2),
            height: max(0, bounds.height - inset.height * 2)
        )
        (text as NSString).draw(in: rect, withAttributes: [
            .font: font,
            .foregroundColor: NSColor.placeholderTextColor,
        ])
    }
}

/// 解析したブロックを，表示用の文字列に変換する．
@MainActor
private struct MarkdownRenderer {
    private static let headingScales: [CGFloat] = [1.5, 1.3, 1.15, 1.05, 1, 1]
    private static let lineSpacing: CGFloat = 4
    private static let blockSpacing: CGFloat = 8
    private static let listSpacing: CGFloat = 2
    private static let bullets = ["•", "◦", "▪"]

    let fontSize: CGFloat

    /// 表示中に外観が切り替わっても追従する色．
    private let codeBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.13)
            : NSColor.black.withAlphaComponent(0.06)
    }

    func render(_ blocks: [MarkdownBlock]) -> NSAttributedString {
        let output = NSMutableAttributedString()
        append(blocks, to: output, containers: [], color: .labelColor)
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
                let style = paragraphStyle(containers, spacing: Self.blockSpacing)
                style.paragraphSpacingBefore = output.length == 0 ? 0 : Self.blockSpacing
                appendLine(inline(text, size: size, weight: .bold, color: color), style, to: output)

            case .paragraph(let lines):
                for (lineIndex, line) in lines.enumerated() {
                    let spacing = lineIndex == lines.count - 1 ? Self.blockSpacing : 0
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
                bar.setBorderColor(.tertiaryLabelColor)
                append(inner, to: output, containers: containers + [bar], color: .secondaryLabelColor)
                if !isLast { appendGap(to: output, containers: containers) }

            case .code(let lines):
                let box = NSTextBlock()
                box.setContentWidth(100, type: .percentageValueType)
                box.setWidth(8, type: .absoluteValueType, for: .padding)
                box.backgroundColor = codeBackground
                let style = paragraphStyle(containers + [box], spacing: 0)
                for line in lines.isEmpty ? [""] : lines {
                    let text = NSMutableAttributedString(string: line, attributes: [
                        .font: codeFont(fontSize), .foregroundColor: color,
                    ])
                    appendLine(text, style, to: output)
                }
                if !isLast { appendGap(to: output, containers: containers) }

            case .table(let table):
                append(table, to: output, containers: containers, color: color)
                if !isLast { appendGap(to: output, containers: containers) }

            case .rule:
                let line = NSTextBlock()
                line.setContentWidth(100, type: .percentageValueType)
                line.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
                line.setWidth(Self.blockSpacing, type: .absoluteValueType, for: .margin, edge: .minY)
                line.setBorderColor(.separatorColor)
                let style = paragraphStyle(containers + [line], spacing: 0)
                // 線だけを残し，空行の高さを取らない．
                style.lineSpacing = 0
                style.maximumLineHeight = Self.blockSpacing
                appendLine(NSMutableAttributedString(), style, to: output)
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
                attributes: [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.secondaryLabelColor]
            )
        case .number(let number):
            markerText = NSMutableAttributedString(string: number, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        case .checkbox(let isChecked, let offset):
            isDone = isChecked
            if isChecked { textColor = .secondaryLabelColor }
            markerText = NSMutableAttributedString(string: isChecked ? "☑" : "☐", attributes: [
                .font: NSFont.systemFont(ofSize: fontSize * 1.15),
                .foregroundColor: isChecked ? NSColor.systemGreen : NSColor.controlAccentColor,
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
            let style = paragraphStyle(
                containers, spacing: isLastLine ? (isLast ? Self.blockSpacing : Self.listSpacing) : 0
            )
            style.firstLineHeadIndent = index == 0 ? start : textStart
            style.headIndent = textStart
            style.tabStops = [NSTextTab(textAlignment: .left, location: textStart)]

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
            appendLine(text, style, to: output)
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
                cell.setBorderColor(.separatorColor)
                if isHeader { cell.backgroundColor = codeBackground }
                let style = paragraphStyle(containers + [cell], spacing: 0)
                switch table.alignments[column] {
                case .left: style.alignment = .left
                case .center: style.alignment = .center
                case .right: style.alignment = .right
                }
                appendLine(inline(text, weight: isHeader ? .semibold : .regular, color: color), style, to: output)
            }
        }
    }

    // MARK: - 部品

    /// 枠や表の直後に置く余白．枠の margin は，続く枠との間では効かないため使わない．
    private func appendGap(to output: NSMutableAttributedString, containers: [NSTextBlock]) {
        let style = paragraphStyle(containers, spacing: 0)
        style.lineSpacing = 0
        style.maximumLineHeight = Self.blockSpacing
        appendLine(NSMutableAttributedString(), style, to: output)
    }

    private func appendLine(
        _ text: NSMutableAttributedString,
        _ style: NSParagraphStyle,
        to output: NSMutableAttributedString
    ) {
        text.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: fontSize)]))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        output.append(text)
    }

    private func paragraphStyle(_ containers: [NSTextBlock], spacing: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = Self.lineSpacing
        style.paragraphSpacing = spacing
        style.textBlocks = containers
        return style
    }

    private func codeFont(_ size: CGFloat) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: max(10, size - 0.5), weight: .regular)
    }

    private func inline(
        _ line: String,
        size: CGFloat? = nil,
        weight: NSFont.Weight = .regular,
        color: NSColor
    ) -> NSMutableAttributedString {
        let size = size ?? fontSize
        let output = NSMutableAttributedString()
        for run in MarkdownParser.runs(in: line) {
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: color]
            if run.style.contains(.code) {
                attributes[.font] = codeFont(size)
                attributes[.backgroundColor] = codeBackground
            } else {
                let isBold = run.style.contains(.bold)
                attributes[.font] = NSFont.systemFont(ofSize: size, weight: isBold ? max(weight, .semibold) : weight)
            }
            if run.style.contains(.italic) {
                // 日本語には斜体の書体がないため，文字を傾けて表す．
                attributes[.obliqueness] = 0.18
            }
            if run.style.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if let url = run.url {
                attributes[.link] = url
                attributes[.toolTip] = url.absoluteString
                attributes[.foregroundColor] = NSColor.linkColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            output.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return output
    }
}

private func max(_ lhs: NSFont.Weight, _ rhs: NSFont.Weight) -> NSFont.Weight {
    lhs.rawValue >= rhs.rawValue ? lhs : rhs
}
