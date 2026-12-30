import Foundation

/// 閲覧モードで表示する Markdown の 1 ブロック．
public indirect enum MarkdownBlock: Sendable, Equatable {
    case heading(level: Int, text: String)
    /// メモの改行をそのまま残した段落．
    case paragraph(lines: [String])
    case listItem(depth: Int, marker: MarkdownListMarker, lines: [String])
    case quote([MarkdownBlock])
    /// language は，開始行の記号の後ろに書いた言語名．
    case code(language: String?, lines: [String])
    case table(MarkdownTable)
    case rule
}

public enum MarkdownListMarker: Sendable, Equatable {
    case bullet
    case number(String)
    /// offset は，元の文章での `[` の位置（UTF-16 単位）．
    case checkbox(isChecked: Bool, offset: Int)
}

public struct MarkdownTable: Sendable, Equatable {
    public enum Alignment: Sendable, Equatable {
        case left
        case center
        case right
    }

    public var alignments: [Alignment]
    /// 先頭が見出し行．どの行も alignments と同じ数のセルを持つ．
    public var rows: [[String]]
}

/// 装飾付きの文字列．
public struct MarkdownRun: Sendable, Equatable {
    public struct Style: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let bold = Style(rawValue: 1 << 0)
        public static let italic = Style(rawValue: 1 << 1)
        public static let strikethrough = Style(rawValue: 1 << 2)
        public static let code = Style(rawValue: 1 << 3)
    }

    public var text: String
    public var style: Style
    public var url: URL?

    public init(_ text: String, _ style: Style = [], url: URL? = nil) {
        self.text = text
        self.style = style
        self.url = url
    }
}

/// 元の文章で装飾が付く範囲（UTF-16 単位）．記号を残したまま表示する編集画面で使う．
struct MarkdownSpan: Equatable {
    /// 記号を含む範囲．
    var range: NSRange
    /// 記号を含まない範囲．
    var content: NSRange
    var style: MarkdownRun.Style = []
    var isLink = false

    fileprivate func shifted(by offset: Int) -> MarkdownSpan {
        var result = self
        result.range.location += offset
        result.content.location += offset
        return result
    }
}

// MARK: - ブロックの解析

/// メモ向けの Markdown 解析．解釈できない記法は，消さずに元の文字のまま残す．
public enum MarkdownParser {
    private struct Line {
        var text: String
        /// 元の文章での行頭の位置（UTF-16 単位）．
        var offset: Int

        var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

        func dropping(_ utf16Count: Int) -> Line {
            Line(text: (text as NSString).substring(from: utf16Count), offset: offset + utf16Count)
        }
    }

    private struct ListLine {
        var indent: Int
        var marker: MarkdownListMarker
        var text: String
    }

    private static let tabWidth = 4
    /// `[ ]` の長さ．
    private static let checkboxLength = 3
    /// 親の項目からこの幅以上字下げされていれば，子の項目とみなす．
    private static let nestedIndent = 2
    /// 引用の入れ子がこれより深いときは，残りの `>` を文字として扱う．
    private static let maxQuoteDepth = 8

    private static let headingRegex = regex(#"^ {0,3}(#{1,6})[ \t]+(.*?)(?:[ \t]+#+)?[ \t]*$"#)
    private static let ruleRegex = regex(#"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    private static let quoteRegex = regex(#"^ {0,3}> ?"#)
    private static let bulletRegex = regex(#"^([ \t]*)[-*+][ \t]+(.*)$"#)
    private static let numberRegex = regex(#"^([ \t]*)(\d{1,9}[.)])[ \t]+(.*)$"#)
    private static let checkboxRegex = regex(#"^\[([ xX])\](?:[ \t]+|$)"#)
    private static let fenceRegex = regex(#"^([ \t]*)(`{3,}(?=[^`]*$)|~{3,})"#)
    private static let tableDividerRegex = regex(#"^[ \t]*\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$"#)

    public static func blocks(in text: String) -> [MarkdownBlock] {
        blocks(from: lines(of: text), quoteDepth: 0)
    }

    /// 指定した位置のチェックボックスを切り替える置き換え．そこにチェックボックスがなければ nil．
    public static func checkboxToggle(at offset: Int, in text: String) -> (range: NSRange, replacement: String)? {
        let source = text as NSString
        let range = NSRange(location: offset, length: checkboxLength)
        guard offset >= 0, NSMaxRange(range) <= source.length else { return nil }
        switch source.substring(with: range) {
        case "[ ]": return (range, "[x]")
        case "[x]", "[X]": return (range, "[ ]")
        default: return nil
        }
    }

    private static func lines(of text: String) -> [Line] {
        let source = text as NSString
        var result: [Line] = []
        var location = 0
        while location < source.length {
            var end = 0
            var contentsEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            let range = NSRange(location: location, length: contentsEnd - location)
            result.append(Line(text: source.substring(with: range), offset: location))
            location = end
        }
        return result
    }

    private static func blocks(from lines: [Line], quoteDepth: Int) -> [MarkdownBlock] {
        var result: [MarkdownBlock] = []
        var paragraph: [String] = []
        var listIndents: [Int] = []
        var index = 0

        func endParagraph() {
            guard !paragraph.isEmpty else { return }
            result.append(.paragraph(lines: paragraph))
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            if line.isBlank {
                endParagraph()
                index += 1
                continue
            }
            if let fence = codeFence(at: index, in: lines) {
                endParagraph()
                listIndents = []
                result.append(.code(language: fence.language, lines: fence.lines))
                index = fence.nextIndex
                continue
            }
            if let table = table(at: index, in: lines) {
                endParagraph()
                listIndents = []
                result.append(.table(table.table))
                index = table.nextIndex
                continue
            }
            if match(ruleRegex, line.text) != nil {
                endParagraph()
                listIndents = []
                result.append(.rule)
                index += 1
                continue
            }
            if let heading = match(headingRegex, line.text), !heading[2].isEmpty {
                endParagraph()
                listIndents = []
                result.append(.heading(level: heading[1].count, text: heading[2]))
                index += 1
                continue
            }
            if quoteDepth < maxQuoteDepth, match(quoteRegex, line.text) != nil {
                endParagraph()
                listIndents = []
                var inner: [Line] = []
                while index < lines.count, let prefix = match(quoteRegex, lines[index].text) {
                    inner.append(lines[index].dropping(prefix[0].utf16.count))
                    index += 1
                }
                result.append(.quote(blocks(from: inner, quoteDepth: quoteDepth + 1)))
                continue
            }
            if let item = listLine(line) {
                endParagraph()
                while let last = listIndents.last, item.indent < last { listIndents.removeLast() }
                if listIndents.last.map({ item.indent >= $0 + nestedIndent }) ?? true {
                    listIndents.append(item.indent)
                }
                result.append(.listItem(depth: listIndents.count - 1, marker: item.marker, lines: [item.text]))
                index += 1
                continue
            }
            // 字下げした行は，直前の項目の続きとみなす．
            if paragraph.isEmpty, let itemIndent = listIndents.last, indentWidth(of: line.text) > itemIndent,
               case .listItem(let depth, let marker, let itemLines)? = result.last
            {
                let text = line.text.trimmingCharacters(in: .whitespaces)
                result[result.count - 1] = .listItem(depth: depth, marker: marker, lines: itemLines + [text])
                index += 1
                continue
            }
            listIndents = []
            paragraph.append(line.text)
            index += 1
        }
        endParagraph()
        return result
    }

    private static func listLine(_ line: Line) -> ListLine? {
        if let item = match(bulletRegex, line.text) {
            let indent = indentWidth(of: item[1])
            guard let box = match(checkboxRegex, item[2]) else {
                return ListLine(indent: indent, marker: .bullet, text: item[2])
            }
            let offset = line.offset + line.text.utf16.count - item[2].utf16.count
            return ListLine(
                indent: indent,
                marker: .checkbox(isChecked: box[1] != " ", offset: offset),
                text: String(item[2].dropFirst(box[0].count))
            )
        }
        if let item = match(numberRegex, line.text) {
            return ListLine(indent: indentWidth(of: item[1]), marker: .number(item[2]), text: item[3])
        }
        return nil
    }

    /// 閉じられていないコードブロックは，末尾まで続くとみなす．
    private static func codeFence(
        at start: Int, in lines: [Line]
    ) -> (language: String?, lines: [String], nextIndex: Int)? {
        guard let opening = match(fenceRegex, lines[start].text), let character = opening[2].first else { return nil }
        // 言語名の後ろには，ファイル名などが続くことがある．
        let language = lines[start].text.dropFirst(opening[0].count).split(whereSeparator: \.isWhitespace).first
        var code: [String] = []
        var index = start + 1
        while index < lines.count {
            let text = lines[index].text
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            index += 1
            if trimmed.count >= opening[2].count, trimmed.allSatisfy({ $0 == character }) {
                break
            }
            // 開始行と同じ分だけ字下げを取り除く．
            let shared = zip(text, opening[1]).prefix { $0 == $1 }.count
            code.append(String(text.dropFirst(shared)))
        }
        return (language.map(String.init), code, index)
    }

    private static func table(at start: Int, in lines: [Line]) -> (table: MarkdownTable, nextIndex: Int)? {
        guard start + 1 < lines.count,
              lines[start].text.contains("|"),
              lines[start + 1].text.contains("|"),
              match(tableDividerRegex, lines[start + 1].text) != nil
        else { return nil }
        let header = tableCells(in: lines[start].text)
        let divider = tableCells(in: lines[start + 1].text)
        guard header.count == divider.count else { return nil }

        var rows = [header]
        var index = start + 2
        while index < lines.count, !lines[index].isBlank, lines[index].text.contains("|") {
            rows.append(tableCells(in: lines[index].text))
            index += 1
        }
        // 見出しより多いセルも捨てずに表示する．
        let columnCount = rows.map(\.count).max() ?? header.count
        var alignments = divider.map { cell -> MarkdownTable.Alignment in
            guard cell.hasSuffix(":") else { return .left }
            return cell.hasPrefix(":") ? .center : .right
        }
        alignments += Array(repeating: .left, count: columnCount - alignments.count)
        rows = rows.map { $0 + Array(repeating: "", count: columnCount - $0.count) }
        return (MarkdownTable(alignments: alignments, rows: rows), index)
    }

    private static func tableCells(in line: String) -> [String] {
        var cells: [String] = []
        var cell = ""
        var isEscaped = false
        var body = Substring(line.trimmingCharacters(in: .whitespaces))
        if body.hasPrefix("|") { body = body.dropFirst() }
        for character in body {
            if character == "|" && !isEscaped {
                cells.append(cell)
                cell = ""
            } else if character == "|" {
                cell.removeLast()
                cell.append(character)
            } else {
                cell.append(character)
            }
            isEscaped = character == "\\" && !isEscaped
        }
        // 行末の `|` の後ろには，セルがない．
        if !cell.isEmpty || cells.isEmpty {
            cells.append(cell)
        }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func indentWidth(of text: String) -> Int {
        var width = 0
        for character in text {
            switch character {
            case " ": width += 1
            case "\t": width += tabWidth - width % tabWidth
            default: return width
            }
        }
        return width
    }

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern)
    }

    /// 一致した全体と各グループの文字列．一致しなかったグループは空文字列になる．
    private static func match(_ regex: NSRegularExpression?, _ text: String) -> [String]? {
        let source = text as NSString
        guard let result = regex?.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }
        return (0..<result.numberOfRanges).map { group in
            let range = result.range(at: group)
            return range.location == NSNotFound ? "" : source.substring(with: range)
        }
    }
}

// MARK: - 行ごとの役割

extension MarkdownParser {
    /// 元の文章の 1 行と，リストの中での役割．行を並べ替えたり取り出したりする処理で使う．
    struct OutlineLine {
        enum Role {
            case blank
            case item(marker: MarkdownListMarker, text: String)
            /// 項目ではない行．コードの中の `- [ ]` も含む．
            case other
        }

        var text: String
        /// 元の文章での行頭の位置（UTF-16 単位）．
        var offset: Int
        /// 字下げの幅．コードの中の行は，開始行の幅にそろえる．
        var indent: Int
        var role: Role
        /// コードブロックの行か．開始と終了の行も含む．
        var isCode = false
        var isTable = false
        /// 閉じられていないコードブロックの開始行か．後ろの行は，すべてコードになっている．
        var opensUnclosedCode = false
    }

    /// 親の項目からこの幅以上字下げされていれば，子の項目とみなす．
    static var childIndent: Int { nestedIndent }

    /// 閲覧モードと同じ規則で，各行の役割を調べる．引用の中のリストは項目とみなさない．
    static func outline(of text: String) -> [OutlineLine] {
        let lines = lines(of: text)
        var result: [OutlineLine] = []

        func append(_ range: Range<Int>, indent: Int, isCode: Bool = false) {
            result += lines[range].map {
                OutlineLine(text: $0.text, offset: $0.offset, indent: indent, role: .other, isCode: isCode)
            }
        }

        while result.count < lines.count {
            let index = result.count
            let line = lines[index]
            let indent = indentWidth(of: line.text)
            if line.isBlank {
                result.append(OutlineLine(text: line.text, offset: line.offset, indent: indent, role: .blank))
            } else if let fence = codeFence(at: index, in: lines) {
                append(index..<fence.nextIndex, indent: indent, isCode: true)
                // 閉じる行があれば，コードの行数は開始行と終了行の分だけ少ない．
                result[index].opensUnclosedCode = fence.lines.count == fence.nextIndex - index - 1
            } else if let table = table(at: index, in: lines) {
                append(index..<table.nextIndex, indent: indent)
                for row in index..<table.nextIndex { result[row].isTable = true }
            } else if match(ruleRegex, line.text) == nil, let item = listLine(line) {
                let role = OutlineLine.Role.item(marker: item.marker, text: item.text)
                result.append(OutlineLine(text: line.text, offset: line.offset, indent: item.indent, role: role))
            } else {
                append(index..<(index + 1), indent: indent)
            }
        }
        return result
    }
}

// MARK: - 編集画面での見た目

extension MarkdownParser {
    /// 1 行の中で，見た目を変える範囲（行頭からの UTF-16 単位）．
    struct LineMarkup: Equatable {
        enum Kind: Equatable {
            case plain
            /// marks は `#` の範囲．
            case heading(level: Int, marks: NSRange)
            case quote
            case item(marker: NSRange)
            /// box は `[ ]` の範囲．
            case checkbox(marker: NSRange, box: NSRange, isChecked: Bool)
        }

        var kind = Kind.plain
        /// 行頭の記号を除いた範囲．
        var content: NSRange
        /// 外側の装飾が先に並ぶ．
        var spans: [MarkdownSpan] = []
    }

    /// 閲覧モードと同じ規則で，コードブロック以外の行の見た目を調べる．
    static func markup(of line: OutlineLine) -> LineMarkup {
        let source = line.text as NSString
        var markup = LineMarkup(content: NSRange(location: 0, length: source.length))
        switch line.role {
        case .blank:
            return markup
        case .item(let marker, let text):
            markup.content = NSRange(location: source.length - text.utf16.count, length: text.utf16.count)
            markup.kind = itemKind(marker, in: line)
        case .other where !line.isTable:
            let whole = markup.content
            if let heading = headingRegex?.firstMatch(in: line.text, range: whole), heading.range(at: 2).length > 0 {
                markup.kind = .heading(level: heading.range(at: 1).length, marks: heading.range(at: 1))
                markup.content = heading.range(at: 2)
            } else if let quote = quoteRegex?.firstMatch(in: line.text, range: whole) {
                markup.kind = .quote
                markup.content = NSRange(location: quote.range.length, length: source.length - quote.range.length)
            }
        case .other:
            break
        }
        markup.spans = spans(in: source.substring(with: markup.content)).map { $0.shifted(by: markup.content.location) }
        if line.isTable {
            // セルの区切りをまたぐ装飾は，閲覧モードでは付かない．
            markup.spans.removeAll { source.range(of: "|", range: $0.range).location != NSNotFound }
        }
        return markup
    }

    private static func itemKind(_ marker: MarkdownListMarker, in line: OutlineLine) -> LineMarkup.Kind {
        let start = line.text.utf16.prefix { $0 == 0x20 || $0 == 0x09 }.count
        switch marker {
        case .bullet:
            return .item(marker: NSRange(location: start, length: 1))
        case .number(let number):
            return .item(marker: NSRange(location: start, length: number.utf16.count))
        case .checkbox(let isChecked, let offset):
            return .checkbox(
                marker: NSRange(location: start, length: 1),
                box: NSRange(location: offset - line.offset, length: checkboxLength),
                isChecked: isChecked
            )
        }
    }
}

// MARK: - 行内の装飾の解析

extension MarkdownParser {
    /// 1 行の中の装飾を解析する．CommonMark では太字にならない `**「重要」**です` のような日本語も太字にする．
    public static func runs(in line: String) -> [MarkdownRun] {
        var scanner = InlineScanner(Array(line), style: [], url: nil)
        return scanner.scan()
    }

    /// 1 行の中で，装飾が付く範囲．`runs(in:)` と同じ規則で調べる．
    static func spans(in line: String) -> [MarkdownSpan] {
        let characters = Array(line)
        var scanner = InlineScanner(characters, style: [], url: nil)
        _ = scanner.scan()
        guard !scanner.spans.isEmpty else { return [] }
        // 文字の番号を，UTF-16 単位の位置に直す．
        var offsets = [0]
        for character in characters {
            offsets.append(offsets[offsets.count - 1] + character.utf16.count)
        }
        func range(_ indexes: Range<Int>) -> NSRange {
            NSRange(location: offsets[indexes.lowerBound], length: offsets[indexes.upperBound] - offsets[indexes.lowerBound])
        }
        return scanner.spans.map {
            MarkdownSpan(range: range($0.range), content: range($0.content), style: $0.style, isLink: $0.isLink)
        }
    }

    /// 開いてよいリンク先．貼り付けた文章から，ファイルや他のアプリを開かせない．
    static func safeURL(_ raw: String) -> URL? {
        let allowed = CharacterSet.urlFragmentAllowed.union(CharacterSet(charactersIn: "#%"))
        guard let encoded = raw.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: encoded),
              let scheme = url.scheme?.lowercased()
        else { return nil }
        switch scheme {
        case "http", "https": return url.host?.isEmpty == false ? url : nil
        case "mailto": return url
        default: return nil
        }
    }
}

private struct InlineScanner {
    /// 閉じる `]` や `)` を探す範囲．壊れた記法が並ぶ長い行でも，時間がかからないようにする．
    private static let maxLinkLength = 2_000

    private struct Delimiter: Hashable {
        var character: Character
        var length: Int
    }

    /// 装飾が付く範囲．位置は，行頭からの文字の番号で表す．
    struct Span {
        var range: Range<Int>
        var content: Range<Int>
        var style: MarkdownRun.Style = []
        var isLink = false
    }

    private let characters: [Character]
    private let style: MarkdownRun.Style
    private let url: URL?
    /// 行の中での，characters の先頭の位置．
    private let origin: Int
    private(set) var spans: [Span] = []
    private var index = 0
    private var runs: [MarkdownRun] = []
    /// 閉じる記号が見つからなかった記号．より後ろにもないため，探し直さない．
    private var unclosed: Set<Delimiter> = []

    init(_ characters: [Character], style: MarkdownRun.Style, url: URL?, origin: Int = 0) {
        self.origin = origin
        self.characters = characters
        self.style = style
        self.url = url
    }

    mutating func scan() -> [MarkdownRun] {
        while index < characters.count {
            let character = characters[index]
            let isHandled: Bool
            switch character {
            case "\\": isHandled = scanEscape()
            case "`": isHandled = scanCode()
            case "*", "_", "~": isHandled = scanEmphasis(character)
            case "[", "!": isHandled = scanLink()
            case "<": isHandled = scanAngleLink()
            case "h", "H": isHandled = scanBareURL()
            default: isHandled = false
            }
            if !isHandled {
                append(String(character))
                index += 1
            }
        }
        return runs
    }

    private mutating func append(_ text: String, style extra: MarkdownRun.Style = [], url newURL: URL? = nil) {
        guard !text.isEmpty else { return }
        append(MarkdownRun(text, style.union(extra), url: newURL ?? url))
    }

    private mutating func append(_ run: MarkdownRun) {
        if let last = runs.last, last.style == run.style, last.url == run.url {
            runs[runs.count - 1].text += run.text
        } else {
            runs.append(run)
        }
    }

    private mutating func appendNested(_ range: Range<Int>, style extra: MarkdownRun.Style = [], url newURL: URL? = nil) {
        var nested = InlineScanner(
            Array(characters[range]), style: style.union(extra), url: newURL ?? url, origin: origin + range.lowerBound
        )
        nested.scan().forEach { append($0) }
        spans += nested.spans
    }

    private mutating func addSpan(
        to end: Int, content: Range<Int>, style: MarkdownRun.Style = [], isLink: Bool = false
    ) {
        spans.append(Span(
            range: (origin + index)..<(origin + end),
            content: (origin + content.lowerBound)..<(origin + content.upperBound),
            style: style, isLink: isLink
        ))
    }

    private func runLength(at start: Int) -> Int {
        var end = start
        while end < characters.count, characters[end] == characters[start] { end += 1 }
        return end - start
    }

    private mutating func scanEscape() -> Bool {
        guard index + 1 < characters.count, Self.isPunctuation(characters[index + 1]) else { return false }
        append(String(characters[index + 1]))
        index += 2
        return true
    }

    // MARK: コード

    private mutating func scanCode() -> Bool {
        let length = runLength(at: index)
        guard let end = codeEnd(from: index, length: length) else {
            append(String(repeating: "`", count: length))
            index += length
            return true
        }
        var code = characters[(index + length)..<end]
        if code.count > 2, code.first == " ", code.last == " ", !code.allSatisfy({ $0 == " " }) {
            code = code.dropFirst().dropLast()
        }
        append(String(code), style: .code)
        addSpan(to: end + length, content: (index + length)..<end, style: .code)
        index = end + length
        return true
    }

    /// 同じ数の `` ` `` で閉じる位置．
    private mutating func codeEnd(from start: Int, length: Int) -> Int? {
        let delimiter = Delimiter(character: "`", length: length)
        guard !unclosed.contains(delimiter) else { return nil }
        var position = start + length
        while position < characters.count {
            guard characters[position] == "`" else {
                position += 1
                continue
            }
            let found = runLength(at: position)
            if found == length { return position }
            position += found
        }
        unclosed.insert(delimiter)
        return nil
    }

    // MARK: 太字，斜体，取り消し線

    private mutating func scanEmphasis(_ character: Character) -> Bool {
        let length = runLength(at: index)
        let end = index + length
        let extra: MarkdownRun.Style
        switch (character, length) {
        case ("~", 2): extra = .strikethrough
        case ("*", 1), ("_", 1): extra = .italic
        case ("*", 2), ("_", 2): extra = .bold
        case ("*", 3), ("_", 3): extra = [.bold, .italic]
        default: extra = []
        }
        guard !extra.isEmpty, style.isDisjoint(with: extra), canOpen(character, length: length),
              let closing = emphasisEnd(character, length: length, from: end), closing > end
        else {
            append(String(repeating: character, count: length))
            index = end
            return true
        }
        addSpan(to: closing + length, content: end..<closing, style: extra)
        appendNested(end..<closing, style: extra)
        index = closing + length
        return true
    }

    private func canOpen(_ character: Character, length: Int) -> Bool {
        let end = index + length
        guard end < characters.count, !characters[end].isWhitespace else { return false }
        guard index > 0 else { return true }
        let previous = characters[index - 1]
        switch character {
        case "_": return !Self.isWordCharacter(previous)
        // 「2*3*4」のような式は，斜体にしない．
        case "*" where length == 1: return !(Self.isASCIIWord(previous) && Self.isASCIIWord(characters[end]))
        default: return true
        }
    }

    private mutating func emphasisEnd(_ character: Character, length: Int, from start: Int) -> Int? {
        let delimiter = Delimiter(character: character, length: length)
        guard !unclosed.contains(delimiter) else { return nil }
        var position = start
        while position < characters.count {
            if characters[position] == "\\" {
                position += 2
                continue
            }
            if characters[position] == "`" {
                let codeLength = runLength(at: position)
                position = (codeEnd(from: position, length: codeLength) ?? position) + codeLength
                continue
            }
            guard characters[position] == character else {
                position += 1
                continue
            }
            let found = runLength(at: position)
            let end = position + found
            // `**太字の *斜体***` のように，内側の記号と続いているときは後ろ側で閉じる．
            let matches = found == length || (found == 3 && character != "~")
            let isBeforeWord = character == "_" && end < characters.count && Self.isWordCharacter(characters[end])
            if matches, position > start, !characters[position - 1].isWhitespace, !isBeforeWord {
                return end - length
            }
            position = end
        }
        unclosed.insert(delimiter)
        return nil
    }

    // MARK: リンク

    /// `[文字](URL)` と `![説明](URL)`．画像は読み込まず，説明だけを表示する．
    private mutating func scanLink() -> Bool {
        guard url == nil else { return false }
        let isImage = characters[index] == "!"
        let open = isImage ? index + 1 : index
        guard open < characters.count, characters[open] == "[",
              let close = closingBracket("[", "]", from: open),
              close + 1 < characters.count, characters[close + 1] == "(",
              let end = closingBracket("(", ")", from: close + 1)
        else { return false }

        var target = String(characters[(close + 2)..<end]).trimmingCharacters(in: .whitespaces)
        // `(URL "題名")` の題名は表示しない．
        if let titleStart = target.firstIndex(where: \.isWhitespace), let last = target.last, "\"'".contains(last) {
            target = String(target[..<titleStart])
        }
        if target.hasPrefix("<"), target.hasSuffix(">") {
            target = String(target.dropFirst().dropLast())
        }
        guard let destination = MarkdownParser.safeURL(target) else { return false }
        if close == open + 1 {
            append(target, url: destination)
            addSpan(to: end + 1, content: (close + 2)..<end, isLink: true)
        } else {
            addSpan(to: end + 1, content: (open + 1)..<close, isLink: true)
            appendNested((open + 1)..<close, url: destination)
        }
        index = end + 1
        return true
    }

    private func closingBracket(_ open: Character, _ close: Character, from start: Int) -> Int? {
        var depth = 0
        var position = start
        let limit = min(characters.count, start + Self.maxLinkLength)
        while position < limit {
            switch characters[position] {
            case "\\": position += 1
            case open: depth += 1
            case close:
                depth -= 1
                if depth == 0 { return position }
            default: break
            }
            position += 1
        }
        return nil
    }

    private mutating func scanAngleLink() -> Bool {
        let limit = min(characters.count, index + Self.maxLinkLength)
        guard url == nil, let end = characters[index..<limit].firstIndex(of: ">") else { return false }
        let target = String(characters[(index + 1)..<end])
        guard !target.contains(where: \.isWhitespace), let destination = MarkdownParser.safeURL(target) else {
            return false
        }
        append(target, url: destination)
        addSpan(to: end + 1, content: (index + 1)..<end, isLink: true)
        index = end + 1
        return true
    }

    /// `https://…` をそのままリンクにする．「URLを参照」のように続く日本語は含めない．
    private mutating func scanBareURL() -> Bool {
        guard url == nil, index == 0 || !Self.isASCIIWord(characters[index - 1]) else { return false }
        let head = String(characters[index..<min(characters.count, index + 8)]).lowercased()
        guard head.hasPrefix("http://") || head.hasPrefix("https://") else { return false }

        var end = index
        while end < characters.count, characters[end].isASCII, !characters[end].isWhitespace,
              !"<>\"`|\\^{}".contains(characters[end])
        {
            end += 1
        }
        // 文末の句読点や，URL を囲む括弧は含めない．
        while end > index {
            let last = characters[end - 1]
            let candidate = characters[index..<end]
            let isUnpairedBracket = (last == ")" && !candidate.contains("(")) || (last == "]" && !candidate.contains("["))
            guard ".,;:!?'*_~".contains(last) || isUnpairedBracket else { break }
            end -= 1
        }
        let target = String(characters[index..<end])
        guard let destination = MarkdownParser.safeURL(target) else { return false }
        append(target, url: destination)
        addSpan(to: end, content: index..<end, isLink: true)
        index = end
        return true
    }

    // MARK: 文字の種類

    private static func isPunctuation(_ character: Character) -> Bool {
        character.isASCII && (character.isPunctuation || character.isSymbol)
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    private static func isASCIIWord(_ character: Character) -> Bool {
        character.isASCII && isWordCharacter(character)
    }
}
