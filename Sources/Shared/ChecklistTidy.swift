import Foundation

/// 完了した項目の整理．どちらも，変えるものがなければ nil を返す．
public enum ChecklistTidy {
    public struct Result: Sendable, Equatable {
        public var text: String
        /// 元のカーソルと同じ行を指す位置．
        public var selection: NSRange
        /// 移動または削除した項目の数．
        public var count: Int
    }

    /// 完了した項目があるか．
    public static func hasCompleted(in text: String) -> Bool {
        let outline = ChecklistOutline(text)
        return outline.allItems.contains { isCompleted($0, in: outline) }
    }

    /// 完了した項目を，それぞれのリストの末尾へ移す．空行で分けたまとまりはまたがない．
    public static func movingCompletedToEnd(in text: String, selection: NSRange) -> Result? {
        let outline = ChecklistOutline(text)
        var count = 0

        /// 並べ替えた後の，この項目の行．
        func reordered(_ item: ChecklistItem) -> [Int] {
            replacing(item.lines, with: item.children)
        }
        func replacing(_ range: Range<Int>, with groups: [[ChecklistItem]]) -> [Int] {
            var result: [Int] = []
            var next = range.lowerBound
            for run in groups.flatMap({ runs(in: $0, of: outline) }) {
                guard let first = run.first, let last = run.last else { continue }
                result += next..<first.lines.lowerBound
                // 閉じられていないコードは後ろの行を巻き込むため，末尾から動かさない．
                let movable = run.filter { !hasUnclosedCode($0, in: outline) }
                let sorted = movable.filter { !isCompleted($0, in: outline) }
                    + movable.filter { isCompleted($0, in: outline) }
                    + run.dropFirst(movable.count)
                count += zip(run, sorted).filter { isCompleted($0, in: outline) && $0 != $1 }.count
                // 項目の間の空行は動かさず，項目だけを入れ替える．
                for (index, item) in sorted.enumerated() {
                    result += reordered(item)
                    if index + 1 < run.count {
                        result += run[index].lines.upperBound..<run[index + 1].lines.lowerBound
                    }
                }
                next = last.lines.upperBound
            }
            return result + Array(next..<range.upperBound)
        }

        let order = replacing(outline.lines.indices, with: outline.lists)
        guard order != Array(outline.lines.indices) else { return nil }
        return rebuild(text, outline, order: order, selection: selection, count: count)
    }

    /// 完了した項目を，補足と子の項目も含めて取り除く．
    public static func removingCompleted(in text: String, selection: NSRange) -> Result? {
        let outline = ChecklistOutline(text)
        var removed = IndexSet()
        var count = 0

        func remove(_ groups: [[ChecklistItem]]) {
            for item in groups.joined() {
                if isCompleted(item, in: outline) {
                    removed.insert(integersIn: item.lines)
                    count += 1
                } else {
                    remove(item.children)
                }
            }
        }
        remove(outline.lists)
        guard !removed.isEmpty else { return nil }

        // 取り除いた前後の空行が重なるときは，片方だけを残す．
        for range in removed.rangeView {
            let isAfterBlank = range.lowerBound == 0 || outline.lines[range.lowerBound - 1].isBlank
            var next = range.upperBound
            while isAfterBlank, next < outline.lines.count, outline.lines[next].isBlank {
                removed.insert(next)
                next += 1
            }
        }
        let order = outline.lines.indices.filter { !removed.contains($0) }
        return rebuild(text, outline, order: order, selection: selection, count: count)
    }

    /// 自分が完了していて，未完了の子孫がない項目．親だけを完了にしても，残りの作業は消さない．
    /// 閉じ忘れたコードを含む項目は，後ろの別の項目まで一緒に消さないよう，対象にしない．
    private static func isCompleted(_ item: ChecklistItem, in outline: ChecklistOutline) -> Bool {
        item.isChecked
            && item.flattened.allSatisfy { $0.boxOffset == nil || $0.isChecked }
            && !hasUnclosedCode(item, in: outline)
    }

    private static func hasUnclosedCode(_ item: ChecklistItem, in outline: ChecklistOutline) -> Bool {
        outline.unclosedCodeLine.map(item.lines.contains) ?? false
    }

    /// 並べ替えてよいまとまり．空行で分けるが，すべての項目の間が空いているリストは分けない．
    private static func runs(in group: [ChecklistItem], of outline: ChecklistOutline) -> [[ChecklistItem]] {
        let isSeparated = zip(group, group.dropFirst()).map { $0.lines.upperBound < $1.lines.lowerBound }
        let isLoose = !isSeparated.contains(false)
        var runs: [[ChecklistItem]] = []
        var indents: ClosedRange<Int>?
        for (index, item) in group.enumerated() {
            let widened = indents.map { min($0.lowerBound, item.indent)...max($0.upperBound, item.indent) }
            // 字下げの違う項目を入れ替えると，片方がもう片方の子になってしまう．
            if let widened, widened.count <= MarkdownParser.childIndent, isLoose || !isSeparated[index - 1] {
                runs[runs.count - 1].append(item)
                indents = widened
            } else {
                runs.append([item])
                indents = item.indent...item.indent
            }
        }
        return runs
    }

    private static func rebuild(
        _ text: String, _ outline: ChecklistOutline, order: [Int], selection: NSRange, count: Int
    ) -> Result {
        let source = text as NSString
        let lines = outline.lines
        /// 改行は行の中身と一緒に動かさず，位置ごとに元のものを使う．末尾の行に改行がなくても崩れない．
        let breaks = lines.indices.map { index -> String in
            let start = lines[index].offset + lines[index].text.utf16.count
            let end = index + 1 < lines.count ? lines[index + 1].offset : source.length
            return source.substring(with: NSRange(location: start, length: end - start))
        }
        let cursorLine = lines.lastIndex { $0.offset <= selection.location } ?? 0
        let keptLine = order.contains(cursorLine) ? cursorLine : (order.first { $0 > cursorLine } ?? order.last)

        var result = ""
        var location = 0
        for (position, index) in order.enumerated() {
            if index == keptLine {
                let column = keptLine == cursorLine ? selection.location - lines[index].offset : 0
                location = result.utf16.count + min(column, lines[index].text.utf16.count)
            }
            result += lines[index].text
            result += position == order.count - 1 ? (breaks.last ?? "") : breaks[position]
        }
        // 最後の改行の後ろは，行として数えていない．
        if selection.location >= source.length {
            location = result.utf16.count
        }
        return Result(text: result, selection: NSRange(location: location, length: 0), count: count)
    }
}
