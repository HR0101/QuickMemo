import Foundation

/// チェックリストの未完了の項目を，上から 1 件ずつ送るための指示．
public struct QueuedInstruction: Sendable, Equatable {
    /// 送る文章．記号とチェックボックスは含まない．
    public var text: String
    /// 元の文章での `[` の位置（UTF-16 単位）．
    public var boxOffset: Int
    /// 項目の最初の行．送っている間に文章が変わっても，同じ項目を見つけるために使う．
    public var line: String
}

public enum SendQueue {
    /// 未完了の項目を，文章に現れる順に並べたもの．中身のない項目は含まない．
    public static func pending(in text: String) -> [QueuedInstruction] {
        let outline = ChecklistOutline(text)
        return outline.allItems.compactMap { item in
            guard let boxOffset = item.boxOffset, !item.isChecked else { return nil }
            let content = content(of: item, in: outline)
            guard !content.isEmpty else { return nil }
            return QueuedInstruction(text: content, boxOffset: boxOffset, line: outline.lines[item.lines.lowerBound].text)
        }
    }

    /// 送り終えた項目の，今の文章での `[` の位置．項目が消えたか，すでに完了していれば nil．
    public static func boxOffset(of instruction: QueuedInstruction, in text: String) -> Int? {
        let outline = ChecklistOutline(text)
        let candidates = outline.allItems.filter { item in
            item.boxOffset != nil && !item.isChecked && outline.lines[item.lines.lowerBound].text == instruction.line
        }
        // 同じ文章の項目が複数あるときは，元の位置に近いものを選ぶ．
        return candidates.compactMap(\.boxOffset).min {
            abs($0 - instruction.boxOffset) < abs($1 - instruction.boxOffset)
        }
    }

    /// 項目の文章と，字下げした補足．子のチェックボックスは，別の指示として送るため含めない．
    private static func content(of item: ChecklistItem, in outline: ChecklistOutline) -> String {
        let separate = item.children.joined().flatMap(\.flattened).filter { $0.boxOffset != nil }.map(\.lines)
        let details = item.lines.dropFirst()
            .filter { line in !separate.contains { $0.contains(line) } }
            .map { outline.lines[$0].isBlank ? "" : outline.lines[$0].text }
        let lines = [item.text] + removingSharedIndent(from: details)
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removingSharedIndent(from lines: [String]) -> [String] {
        let indents = lines.filter { !$0.isEmpty }.map { String($0.prefix { $0 == " " || $0 == "\t" }) }
        guard var shared = indents.first else { return lines }
        for indent in indents {
            shared = shared.commonPrefix(with: indent)
        }
        return lines.map { String($0.dropFirst(shared.count)) }
    }
}
