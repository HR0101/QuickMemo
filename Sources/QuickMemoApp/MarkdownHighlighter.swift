import AppKit

/// 編集画面の文章に，Markdown の見た目を付ける．記号は残し，閲覧モードと同じ規則で調べる．
///
/// 見た目を付け直すと，その範囲の表示を計算し直す．長いメモでも入力が遅れないように，変わった行だけを付け直す．
@MainActor
final class MarkdownHighlighter: NSObject {
    /// 行の文字だけでは決まらず，前の行によって変わる状態．
    private struct LineState: Equatable {
        var isCode: Bool
        /// 次の行も同じコードブロックか．行の間も塗る．
        var continuesCode: Bool
        var isTable: Bool
    }

    private static let headingBonuses: [CGFloat] = [3, 1.5]
    private static let smallHeadingBonus: CGFloat = 0.5
    private static let resetKeys: [NSAttributedString.Key] = [
        .strikethroughStyle, .backgroundColor, .strokeWidth, .obliqueness, .underlineStyle,
    ]

    private weak var textView: NSTextView?
    private var style: MemoStyle?
    private var fontSize: CGFloat = 0
    /// 最後に見た目を付けた後に，文字が変わった範囲．変換中に変わった分もためておく．
    private var editedRange: NSRange?
    private var lineStates: [LineState] = []
    private var needsAllLines = true

    init(textView: NSTextView) {
        self.textView = textView
        super.init()
        textView.textStorage?.delegate = self
    }

    /// テーマか文字の大きさを変え，すべての行に付け直す．
    func setLook(style: MemoStyle, fontSize: CGFloat) {
        self.style = style
        self.fontSize = fontSize
        needsAllLines = true
        update()
    }

    /// 変わった行に見た目を付ける．変換中は，確定してからまとめて付ける．
    func update() {
        guard let textView, !textView.hasMarkedText(), let storage = textView.textStorage, let style else { return }
        let lines = MarkdownParser.outline(of: storage.string)
        let states = lines.indices.map { index in
            LineState(
                isCode: lines[index].isCode,
                continuesCode: lines[index].isCode && index + 1 < lines.count && lines[index + 1].isCode,
                isTable: lines[index].isTable
            )
        }
        let changed = needsAllLines ? Array(lines.indices) : changedLines(in: lines, states: states)
        lineStates = states
        editedRange = nil
        needsAllLines = false
        guard !changed.isEmpty else { return }

        storage.beginEditing()
        defer { storage.endEditing() }
        let painter = LinePainter(storage: storage, style: style, fontSize: fontSize)
        for index in changed {
            let end = index + 1 < lines.count ? lines[index + 1].offset : storage.length
            let range = NSRange(location: lines[index].offset, length: end - lines[index].offset)
            painter.paint(lines[index], range: range, continuesCode: states[index].continuesCode)
        }
    }

    /// 文字が変わった行と，コードブロックや表への出入りで見た目が変わる行．
    private func changedLines(in lines: [MarkdownParser.OutlineLine], states: [LineState]) -> [Int] {
        guard let editedRange else { return [] }
        // 改行を消したときなど，境目だけが変わることもあるため，接している行も含める．
        let first = max(0, (lines.firstIndex { $0.offset >= editedRange.location } ?? lines.count) - 1)
        let last = max(first, (lines.firstIndex { $0.offset > NSMaxRange(editedRange) } ?? lines.count) - 1)
        return lines.indices.filter { index in
            if (first...last).contains(index) { return true }
            // 編集した場所より前の行は先頭から，後ろの行は末尾から数えて，前回の状態と比べる．
            let previous = index < first ? index : lineStates.count - (states.count - index)
            return !lineStates.indices.contains(previous) || lineStates[previous] != states[index]
        }
    }

    // MARK: - 1 行の見た目

    @MainActor
    private struct LinePainter {
        let storage: NSTextStorage
        let style: MemoStyle
        let fontSize: CGFloat

        private let base: [NSAttributedString.Key: Any]
        private let codeFont: NSFont

        init(storage: NSTextStorage, style: MemoStyle, fontSize: CGFloat) {
            self.storage = storage
            self.style = style
            self.fontSize = fontSize
            var base = style.textAttributes(size: fontSize)
            base[.foregroundColor] = style.ink
            base[.paragraphStyle] = style.paragraphStyle(fontSize: fontSize)
            self.base = base
            codeFont = style.codeFont(size: fontSize)
        }

        /// - Parameter range: 改行を含む，行全体の範囲．
        func paint(_ line: MarkdownParser.OutlineLine, range: NSRange, continuesCode: Bool) {
            MarkdownHighlighter.resetKeys.forEach { storage.removeAttribute($0, range: range) }
            storage.addAttributes(base, range: range)
            let text = NSRange(location: range.location, length: line.text.utf16.count)
            if line.isCode {
                addCode(continuesCode ? range : text)
                return
            }

            let markup = MarkdownParser.markup(of: line)
            func add(_ attributes: [NSAttributedString.Key: Any], _ range: NSRange) {
                storage.addAttributes(attributes, range: NSRange(location: line.offset + range.location, length: range.length))
            }
            var spanSize = fontSize
            var isBold = false
            switch markup.kind {
            case .plain:
                break
            case .heading(let level, let marks):
                let bonuses = MarkdownHighlighter.headingBonuses
                spanSize += level <= bonuses.count ? bonuses[level - 1] : MarkdownHighlighter.smallHeadingBonus
                isBold = true
                storage.addAttributes(style.textAttributes(size: spanSize, isBold: true), range: text)
                storage.addAttribute(.foregroundColor, value: style.heading, range: text)
                add([.foregroundColor: style.headingMark], marks)
            case .quote:
                storage.addAttribute(.foregroundColor, value: style.secondaryInk, range: text)
            case .item(let marker):
                add([.foregroundColor: style.secondaryInk], marker)
            case .checkbox(let marker, let box, let isChecked):
                add([.foregroundColor: style.secondaryInk], marker)
                add([.font: codeFont, .foregroundColor: isChecked ? style.done : style.accent], box)
                if isChecked {
                    add([
                        .foregroundColor: style.secondaryInk, .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    ], markup.content)
                }
            }
            for var span in markup.spans {
                span.range.location += line.offset
                span.content.location += line.offset
                addSpan(span, size: spanSize, isBold: isBold)
            }
        }

        private func addSpan(_ span: MarkdownSpan, size: CGFloat, isBold: Bool) {
            if span.isLink {
                storage.addAttribute(.foregroundColor, value: style.secondaryInk, range: span.range)
                storage.addAttributes([
                    .foregroundColor: style.link, .underlineStyle: NSUnderlineStyle.single.rawValue,
                ], range: span.content)
            }
            if span.style.contains(.bold), !isBold {
                storage.addAttributes(style.textAttributes(size: size, isBold: true), range: span.range)
            }
            if span.style.contains(.italic) {
                storage.addAttribute(.obliqueness, value: MemoStyle.italicSlant, range: span.content)
            }
            if span.style.contains(.strikethrough) {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: span.content)
            }
            if span.style.contains(.code) {
                addCode(span.range)
            }
        }

        /// 等幅の文字にする．見出しや太字の中でも，線は太くしない．
        private func addCode(_ range: NSRange) {
            storage.removeAttribute(.strokeWidth, range: range)
            storage.addAttributes([.font: codeFont, .backgroundColor: style.editorCodeBackground], range: range)
        }
    }
}

extension MarkdownHighlighter: @preconcurrency NSTextStorageDelegate {
    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
        range newRange: NSRange, changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        guard let earlier = editedRange else {
            editedRange = newRange
            return
        }
        // 前に変わった範囲を，今回の書き換えの後の位置に直してから合わせる．
        let oldEnd = NSMaxRange(newRange) - delta
        let earlierEnd = NSMaxRange(earlier)
        let start = min(earlier.location, newRange.location)
        let end = max(earlierEnd >= oldEnd ? earlierEnd + delta : 0, NSMaxRange(newRange))
        editedRange = NSRange(location: start, length: end - start)
    }
}
