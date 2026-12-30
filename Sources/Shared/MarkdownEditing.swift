import Foundation

/// 編集画面での書き換え．元の文章の range を replacement に置き換え，selection を選ぶ．
public struct TextEdit: Sendable, Equatable {
    public var range: NSRange
    public var replacement: String
    public var selection: NSRange

    public func applied(to text: String) -> String {
        (text as NSString).replacingCharacters(in: range, with: replacement)
    }
}

/// 文字を囲む記号．
public enum MarkdownMark: Sendable, CaseIterable {
    case bold
    case italic
    case strikethrough
    case code

    fileprivate var symbol: String {
        switch self {
        case .bold: return "**"
        case .italic: return "*"
        case .strikethrough: return "~~"
        case .code: return "`"
        }
    }

    fileprivate var style: MarkdownRun.Style {
        switch self {
        case .bold: return .bold
        case .italic: return .italic
        case .strikethrough: return .strikethrough
        case .code: return .code
        }
    }
}

public enum MarkdownEditing {
    // MARK: - 装飾

    /// 位置を調べるための目印．通常の文章には現れない文字を使う．
    private static let placeholder = "\u{F8FF}\u{E000}\u{F8FF}"

    /// 装飾を付け外しする範囲．
    private struct Span {
        /// 記号を含む範囲．
        var outer: NSRange
        /// 記号を含まない範囲．装飾が付いていなければ outer と同じ．
        var inner: NSRange
        var isMarked: Bool
    }

    /// 選択範囲に装飾を付ける．すでに付いていれば外す．何も選んでいなければ，記号の間にカーソルを置く．
    /// - Returns: 空白だけを選んでいるときと，付け外しすると記号の組が崩れるときは nil．
    public static func toggle(_ mark: MarkdownMark, in text: String, selection: NSRange) -> TextEdit? {
        let source = text as NSString
        guard selection.length > 0 else { return toggleEmpty(mark, in: source, at: selection.location) }

        // 装飾は行をまたげないため，行ごとに付ける．
        let segments = contentRanges(in: source, selection: selection)
        let spans = segments.map { span(of: mark, in: source, at: $0) }
        if let part = segments.first, segments.count == 1, spans[0].outer == part, !spans[0].isMarked,
           isPart(part, of: mark, in: source)
        {
            return removingMark(mark, fromPart: part, in: source)
        }
        // 一部の行だけに付いているときは，全体に付ける．
        let isRemoving = spans.allSatisfy(\.isMarked)
        guard let start = spans.first?.outer.location, let end = spans.last.map({ NSMaxRange($0.outer) }) else {
            return nil
        }

        var result = ""
        var next = start
        var selectionStart = 0
        var selectionEnd = 0
        // 複数行のときは，もう一度押すとすべての行から外せるよう，記号も含めて選ぶ．
        let selectsMarks = spans.count > 1
        for (index, span) in spans.enumerated() {
            let text = source.substring(with: span.inner)
            let content = isRemoving ? text : removingInnerMarks(mark, from: text)
            let (open, close) = isRemoving ? ("", "") : symbols(of: mark, around: content)
            result += source.substring(with: NSRange(location: next, length: span.outer.location - next))
            if index == 0 { selectionStart = result.utf16.count + (selectsMarks ? 0 : open.utf16.count) }
            result += open + content + close
            selectionEnd = result.utf16.count - (selectsMarks ? 0 : close.utf16.count)
            next = NSMaxRange(span.outer)
        }
        return TextEdit(
            range: NSRange(location: start, length: end - start),
            replacement: result,
            selection: NSRange(location: start + selectionStart, length: selectionEnd - selectionStart)
        )
    }

    private static func toggleEmpty(_ mark: MarkdownMark, in source: NSString, at location: Int) -> TextEdit {
        let symbol = mark.symbol
        let length = symbol.utf16.count
        let run = min(
            runLength(of: symbol, in: source, endingAt: location),
            runLength(of: symbol, in: source, startingAt: location)
        )
        // 記号だけを入れた直後にもう一度押したら，取り除く．
        if hasMark(mark, runLength: run) {
            return TextEdit(
                range: NSRange(location: location - length, length: length * 2),
                replacement: "",
                selection: NSRange(location: location - length, length: 0)
            )
        }
        return TextEdit(
            range: NSRange(location: location, length: 0),
            replacement: symbol + symbol,
            selection: NSRange(location: location + length, length: 0)
        )
    }

    /// 選択範囲を行ごとに分け，リストや見出しの記号と，前後の空白を除いた範囲．
    private static func contentRanges(in source: NSString, selection: NSRange) -> [NSRange] {
        var ranges: [NSRange] = []
        var location = selection.location
        while location < NSMaxRange(selection) {
            var lineStart = 0
            var lineEnd = 0
            var contentsEnd = 0
            source.getLineStart(
                &lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0)
            )
            let line = source.substring(with: NSRange(location: lineStart, length: contentsEnd - lineStart))
            var start = max(location, lineStart + prefixLength(of: line))
            var end = min(contentsEnd, NSMaxRange(selection))
            while start < end, isSpace(source.character(at: start)) { start += 1 }
            while end > start, isSpace(source.character(at: end - 1)) { end -= 1 }
            if start < end {
                ranges.append(NSRange(location: start, length: end - start))
            }
            location = max(lineEnd, location + 1)
        }
        return ranges
    }

    private static let prefixRegex = try? NSRegularExpression(
        pattern: #"^(?:[ \t]*>[ \t]?)*[ \t]*(?:#{1,6}[ \t]+|(?:[-*+]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?)?"#
    )

    /// 引用，見出し，リスト，チェックボックスの記号の長さ．
    private static func prefixLength(of line: String) -> Int {
        guard let prefixRegex else { return 0 }
        return prefixRegex.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count))?.range.length ?? 0
    }

    /// 選択範囲を，付いている装飾に合わせて広げる．記号ごと選んでいても，中だけを選んでいてもよい．
    private static func span(of mark: MarkdownMark, in source: NSString, at range: NSRange) -> Span {
        if let inner = innerRange(of: mark, in: source, outer: range),
           isWhollyMarked(mark, source.substring(with: range))
        {
            return Span(outer: range, inner: inner, isMarked: true)
        }
        guard let outer = outerRange(of: mark, in: source, inner: range) else {
            return Span(outer: range, inner: range, isMarked: false)
        }
        // 「**a** と **b**」の a から b までのように，前後が別々の装飾のときは，全体に付け直す．
        let isMarked = isWhollyMarked(mark, source.substring(with: outer))
        return Span(outer: outer, inner: isMarked ? range : outer, isMarked: isMarked)
    }

    /// 「**とても重要な点**」の「重要」のように，装飾の一部だけを選んでいるか．
    private static func isPart(_ range: NSRange, of mark: MarkdownMark, in source: NSString) -> Bool {
        let text = source.substring(with: range)
        return visibleText(text) == text && run(at: range, in: source)?.style.contains(mark.style) == true
    }

    /// 装飾の一部から，選んでいるところだけ装飾を外す．
    private static func removingMark(_ mark: MarkdownMark, fromPart range: NSRange, in source: NSString) -> TextEdit? {
        let symbol = mark.symbol
        let text = source.substring(with: range)
        let lineRange = source.lineRange(for: range)
        let line = source.substring(with: lineRange)
        // 長い記号で囲まれたコードは，途中で区切れない．
        guard mark != .code || !line.contains("``") else { return nil }

        // 記号のすぐ内側を選んでいれば，その記号を取る．そうでなければ，手前の文字の装飾を閉じる．
        var start = range.location
        var prefix = ""
        if hasMark(mark, runLength: runLength(of: symbol, in: source, endingAt: start)) {
            start -= symbol.utf16.count
        } else {
            // 記号の内側に空白があると，装飾にならない．
            while start > lineRange.location, isSpace(source.character(at: start - 1)) { start -= 1 }
            prefix = symbol + source.substring(with: NSRange(location: start, length: range.location - start))
        }
        var end = NSMaxRange(range)
        var suffix = ""
        if hasMark(mark, runLength: runLength(of: symbol, in: source, startingAt: end)) {
            end += symbol.utf16.count
        } else {
            while end < NSMaxRange(lineRange), isSpace(source.character(at: end)) { end += 1 }
            suffix = source.substring(with: NSRange(location: NSMaxRange(range), length: end - NSMaxRange(range))) + symbol
        }

        let edit = TextEdit(
            range: NSRange(location: start, length: end - start),
            replacement: prefix + text + suffix,
            selection: NSRange(location: start + prefix.utf16.count, length: range.length)
        )
        let localRange = NSRange(location: start - lineRange.location, length: end - start)
        let result = (line as NSString).replacingCharacters(in: localRange, with: edit.replacement)
        return visibleText(result) == visibleText(line) ? edit : nil
    }

    /// 前後の記号が 1 つの組になっていて，すべての文字に装飾が付いているか．
    private static func isWhollyMarked(_ mark: MarkdownMark, _ text: String) -> Bool {
        let runs = MarkdownParser.runs(in: text)
        return !runs.isEmpty && runs.allSatisfy { $0.style.contains(mark.style) }
    }

    /// 範囲の両端にある記号の内側．
    private static func innerRange(of mark: MarkdownMark, in source: NSString, outer: NSRange) -> NSRange? {
        let leading = runLength(of: mark.symbol, in: source, startingAt: outer.location)
        let trailing = runLength(of: mark.symbol, in: source, endingAt: NSMaxRange(outer))
        guard let length = markLength(mark, before: leading, after: trailing), outer.length > length * 2 else { return nil }
        let inner = NSRange(location: outer.location + length, length: outer.length - length * 2)
        return mark == .code ? trimmingCodePadding(inner, in: source) : inner
    }

    /// 範囲のすぐ外側にある記号を含む範囲．
    private static func outerRange(of mark: MarkdownMark, in source: NSString, inner: NSRange) -> NSRange? {
        let before = runLength(of: mark.symbol, in: source, endingAt: inner.location)
        let after = runLength(of: mark.symbol, in: source, startingAt: NSMaxRange(inner))
        guard let length = markLength(mark, before: before, after: after) else { return nil }
        return NSRange(location: inner.location - length, length: inner.length + length * 2)
    }

    /// 前後に並んでいる記号のうち，この装飾の分の長さ．付いていなければ nil．
    private static func markLength(_ mark: MarkdownMark, before: Int, after: Int) -> Int? {
        // コードは，中の `` ` `` より長い記号で囲まれていることがある．
        if mark == .code { return before > 0 && before == after ? before : nil }
        return hasMark(mark, runLength: min(before, after)) ? mark.symbol.utf16.count : nil
    }

    /// 全体に付ける前に，一部の文字に付いている同じ装飾を外す．重ねると，記号の組が崩れる．
    private static func removingInnerMarks(_ mark: MarkdownMark, from text: String) -> String {
        guard let regex = innerMarkRegexes[mark] else { return text }
        let range = NSRange(location: 0, length: text.utf16.count)
        let result = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1$2$1")
        // コードの中の「*」など，記号ではない文字まで消えるときは，何もしない．
        return visibleText(result) == visibleText(text) ? result : text
    }

    private static func visibleText(_ text: String) -> String {
        MarkdownParser.runs(in: text).map(\.text).joined()
    }

    /// 1 つ目のグループは，重なっているほかの装飾の記号．2 つ目は中の文字．
    private static let innerMarkRegexes: [MarkdownMark: NSRegularExpression] = [
        .bold: #"(?<![\\*])(\*?)\*\*(?![\s*])(.+?)(?<![\s*\\])\*\*\1(?!\*)"#,
        .italic: #"(?<![\\*])((?:\*\*)?)\*(?![\s*])(.+?)(?<![\s*\\])\*\1(?!\*)"#,
        .strikethrough: #"(?<![\\~])()~~(?![\s~])(.+?)(?<![\s~\\])~~(?!~)"#,
        .code: #"(?<![\\`])()`(?!`)([^`]+)`(?!`)"#,
    ].compactMapValues { try? NSRegularExpression(pattern: $0) }

    /// `***` は太字と斜体の両方なので，記号の数で見分ける．
    private static func hasMark(_ mark: MarkdownMark, runLength: Int) -> Bool {
        switch mark {
        case .bold: return runLength == 2 || runLength == 3
        case .italic: return runLength == 1 || runLength == 3
        case .strikethrough: return runLength == 2
        case .code: return runLength == 1
        }
    }

    /// `` ` `` を含むコードのために入れた，内側の空白を取り除く．
    private static func trimmingCodePadding(_ range: NSRange, in source: NSString) -> NSRange {
        let content = source.substring(with: range)
        guard content.contains("`"), content.count > 2, content.hasPrefix(" "), content.hasSuffix(" ") else { return range }
        return NSRange(location: range.location + 1, length: range.length - 2)
    }

    private static func symbols(of mark: MarkdownMark, around content: String) -> (open: String, close: String) {
        guard mark == .code, content.contains("`") else { return (mark.symbol, mark.symbol) }
        // 中の `` ` `` より長い記号で囲む．
        let longest = content.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
        let ticks = String(repeating: "`", count: longest + 1)
        return (ticks + " ", " " + ticks)
    }

    /// 指定した位置から続く，同じ記号の数．
    private static func runLength(of symbol: String, in source: NSString, startingAt location: Int) -> Int {
        guard let unit = symbol.utf16.first else { return 0 }
        var end = location
        while end < source.length, source.character(at: end) == unit { end += 1 }
        return end - location
    }

    private static func runLength(of symbol: String, in source: NSString, endingAt location: Int) -> Int {
        guard let unit = symbol.utf16.first else { return 0 }
        var start = location
        while start > 0, source.character(at: start - 1) == unit { start -= 1 }
        return location - start
    }

    private static func isSpace(_ unit: unichar) -> Bool {
        Unicode.Scalar(unit).map(CharacterSet.whitespaces.contains) ?? false
    }

    // MARK: - 行の移動と複製

    /// 選択している行を，1 行上または下と入れ替える．端にあるときは nil．
    public static func moveLines(in text: String, selection: NSRange, up: Bool) -> TextEdit? {
        let source = text as NSString
        let block = lineBlock(in: source, selection: selection)
        let first: NSRange
        let second: NSRange
        if up {
            guard block.location > 0 else { return nil }
            first = source.lineRange(for: NSRange(location: block.location - 1, length: 0))
            second = block
        } else {
            // 最後の改行の後ろにある，空の行とも入れ替える．
            guard NSMaxRange(block) < source.length || !splitNewline(block, in: source).newline.isEmpty else { return nil }
            first = block
            second = source.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
        }

        // 改行は動かさず，最後の行に改行がなくても崩れないようにする．
        let (firstText, firstNewline) = splitNewline(first, in: source)
        let (secondText, secondNewline) = splitNewline(second, in: source)
        let offset = up ? -first.length : secondText.utf16.count + firstNewline.utf16.count
        let location = selection.location + offset
        return TextEdit(
            range: NSRange(location: first.location, length: first.length + second.length),
            replacement: secondText + firstNewline + firstText + secondNewline,
            selection: NSRange(location: location, length: min(selection.length, source.length - location))
        )
    }

    /// 選択している行を複製し，上または下にできた方を選ぶ．
    public static func duplicateLines(in text: String, selection: NSRange, up: Bool) -> TextEdit {
        let source = text as NSString
        let block = lineBlock(in: source, selection: selection)
        let (content, newline) = splitNewline(block, in: source)
        let copy = content + (newline.isEmpty ? "\n" : newline)
        // 元の行の上に入れるため，元の行の方が下になる．
        return TextEdit(
            range: NSRange(location: block.location, length: 0),
            replacement: copy,
            selection: NSRange(location: selection.location + (up ? 0 : copy.utf16.count), length: selection.length)
        )
    }

    /// 選択範囲を含む行．次の行の先頭までを選んでいるときは，その行を含めない．
    private static func lineBlock(in source: NSString, selection: NSRange) -> NSRange {
        var range = selection
        if range.length > 0, source.lineRange(for: NSRange(location: NSMaxRange(range), length: 0)).location == NSMaxRange(range) {
            range.length -= 1
        }
        return source.lineRange(for: range)
    }

    private static func splitNewline(_ range: NSRange, in source: NSString) -> (text: String, newline: String) {
        guard range.length > 0 else { return ("", "") }
        var contentsEnd = 0
        source.getLineStart(
            nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: NSMaxRange(range) - 1, length: 0)
        )
        let text = NSRange(location: range.location, length: contentsEnd - range.location)
        let newline = NSRange(location: contentsEnd, length: NSMaxRange(range) - contentsEnd)
        return (source.substring(with: text), source.substring(with: newline))
    }

    // MARK: - URL の貼り付け

    /// 選択している文字に URL を貼り付けたときの，`[文字](URL)` への置き換え．リンクにしないときは nil．
    public static func link(pasting pasted: String, in text: String, selection: NSRange) -> TextEdit? {
        let source = text as NSString
        let url = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = source.substring(with: selection)
        let label = selected.trimmingCharacters(in: .whitespaces)
        guard isWebURL(url), !label.isEmpty, !label.contains(where: \.isNewline), !isWebURL(label),
              MarkdownParser.runs(in: label).allSatisfy({ $0.url == nil || $0.text.hasPrefix("http") }),
              canContainLink(in: source, at: selection)
        else { return nil }

        let link = "[\(escapingBrackets(in: label))](\(encodingParentheses(in: url)))"
        // 閲覧モードでリンクにならない書き方になるときは，そのまま貼り付ける．
        guard MarkdownParser.runs(in: link).allSatisfy({ $0.url != nil }) else { return nil }
        let leading = String(selected.prefix { $0.isWhitespace })
        let trailing = String(selected.reversed().prefix { $0.isWhitespace }.reversed())
        return TextEdit(
            range: selection,
            replacement: leading + link + trailing,
            selection: NSRange(location: selection.location + (leading + link).utf16.count, length: 0)
        )
    }

    private static func isWebURL(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return (lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://"))
            && !text.contains(where: \.isWhitespace)
            && MarkdownParser.safeURL(text) != nil
    }

    /// 範囲が，コードブロックか行の中のコードにあるか．
    public static func isCode(in text: String, at range: NSRange) -> Bool {
        let source = text as NSString
        let marked = source.replacingCharacters(in: range, with: placeholder)
        return isInCodeBlock(MarkdownParser.blocks(in: marked)) || run(at: range, in: source)?.style.contains(.code) == true
    }

    /// コードの中と，すでにリンクになっている文字は，リンクにしない．
    private static func canContainLink(in source: NSString, at selection: NSRange) -> Bool {
        let marked = source.replacingCharacters(in: selection, with: placeholder)
        guard !isInCodeBlock(MarkdownParser.blocks(in: marked)), let run = run(at: selection, in: source) else {
            return false
        }
        return run.url == nil && !run.style.contains(.code)
    }

    /// 1 行の中の範囲に付いている，装飾とリンク．
    private static func run(at range: NSRange, in source: NSString) -> MarkdownRun? {
        let lineRange = source.lineRange(for: range)
        let localRange = NSRange(location: range.location - lineRange.location, length: range.length)
        let line = source.substring(with: lineRange) as NSString
        let marked = line.replacingCharacters(in: localRange, with: placeholder)
        return MarkdownParser.runs(in: marked).first { $0.text.contains(placeholder) }
    }

    private static func isInCodeBlock(_ blocks: [MarkdownBlock]) -> Bool {
        blocks.contains { block in
            switch block {
            case .code(_, let lines): return lines.contains { $0.contains(placeholder) }
            case .quote(let inner): return isInCodeBlock(inner)
            default: return false
            }
        }
    }

    /// 対になっていない括弧があると，リンクの終わりを読み違える．
    private static func escapingBrackets(in text: String) -> String {
        guard !isBalanced(text, "[", "]") else { return text }
        return text.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    }

    private static func encodingParentheses(in url: String) -> String {
        guard !isBalanced(url, "(", ")") else { return url }
        return url.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    private static func isBalanced(_ text: String, _ open: Character, _ close: Character) -> Bool {
        var depth = 0
        for character in text {
            if character == open { depth += 1 }
            if character == close { depth -= 1 }
            if depth < 0 { return false }
        }
        return depth == 0
    }
}
