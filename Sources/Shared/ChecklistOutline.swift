import Foundation

/// リストの 1 項目．続きの行と，字下げした子の項目を含む．
public struct ChecklistItem: Sendable, Equatable {
    /// 元の文章での `[` の位置（UTF-16 単位）．チェックボックスのない項目では nil．
    public var boxOffset: Int?
    public var isChecked: Bool
    /// 記号とチェックボックスを除いた，最初の行の文章．
    public var text: String
    /// 字下げの幅．
    public var indent: Int
    /// この項目に属する行．末尾の空行は含まない．
    public var lines: Range<Int>
    /// 子の項目．途中に項目ではない行が入ると，そこで分ける．
    public var children: [[ChecklistItem]]

    /// 自分と子孫を，文章に現れる順に並べたもの．
    public var flattened: [ChecklistItem] {
        [self] + children.joined().flatMap(\.flattened)
    }
}

/// メモの中のリストを，親子の関係が分かる形にしたもの．
public struct ChecklistOutline: Sendable {
    public struct Line: Sendable, Equatable {
        public var text: String
        /// 元の文章での行頭の位置（UTF-16 単位）．
        public var offset: Int
        public var isBlank: Bool
    }

    public let lines: [Line]
    /// 項目ではない行で区切った，最も外側のリスト．
    public let lists: [[ChecklistItem]]
    /// 閉じられていないコードブロックの開始行．
    public let unclosedCodeLine: Int?

    public var allItems: [ChecklistItem] {
        lists.joined().flatMap(\.flattened)
    }

    public init(_ text: String) {
        let outline = MarkdownParser.outline(of: text)
        lines = outline.map { line in
            var isBlank = false
            if case .blank = line.role { isBlank = true }
            return Line(text: line.text, offset: line.offset, isBlank: isBlank)
        }
        unclosedCodeLine = outline.firstIndex(where: \.opensUnclosedCode)
        var builder = Builder(outline)
        lists = builder.groups(depth: 0).filter { !$0.isEmpty }
    }
}

private struct Builder {
    private enum Event {
        case item(line: Int, depth: Int, indent: Int, marker: MarkdownListMarker, text: String)
        /// 項目ではない行．depth - 1 の深さの項目に属する．0 なら，どの項目にも属さない．
        case other(line: Int, depth: Int)
    }

    private var events: [Event] = []
    private var position = 0
    /// 最後に読んだ，空行ではない行．
    private var lastLine = 0

    init(_ lines: [MarkdownParser.OutlineLine]) {
        var indents: [Int] = []
        for (index, line) in lines.enumerated() {
            switch line.role {
            case .blank:
                continue
            case .item(let marker, let text):
                while let last = indents.last, line.indent < last { indents.removeLast() }
                if indents.last.map({ line.indent >= $0 + MarkdownParser.childIndent }) ?? true {
                    indents.append(line.indent)
                }
                events.append(.item(
                    line: index, depth: indents.count - 1, indent: line.indent, marker: marker, text: text
                ))
            case .other:
                // 項目より深く字下げした行は，その項目の続きとみなす．
                while let last = indents.last, line.indent <= last { indents.removeLast() }
                events.append(.other(line: index, depth: indents.count))
            }
        }
    }

    /// 指定した深さの項目を，途切れずに続くまとまりごとに集める．
    mutating func groups(depth: Int) -> [[ChecklistItem]] {
        var groups: [[ChecklistItem]] = [[]]
        while position < events.count {
            switch events[position] {
            case .other(let line, let otherDepth):
                guard otherDepth >= depth else { return groups.filter { !$0.isEmpty } }
                position += 1
                lastLine = line
                if otherDepth == depth { groups.append([]) }
            case .item(let line, let itemDepth, let indent, let marker, let text):
                guard itemDepth >= depth else { return groups.filter { !$0.isEmpty } }
                position += 1
                lastLine = line
                var item = ChecklistItem(
                    boxOffset: nil, isChecked: false, text: text, indent: indent, lines: line..<line, children: []
                )
                if case .checkbox(let isChecked, let offset) = marker {
                    item.boxOffset = offset
                    item.isChecked = isChecked
                }
                item.children = self.groups(depth: depth + 1)
                item.lines = line..<(lastLine + 1)
                groups[groups.count - 1].append(item)
            }
        }
        return groups.filter { !$0.isEmpty }
    }
}
