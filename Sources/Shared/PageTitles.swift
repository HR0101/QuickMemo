import Foundation

extension MemoPage {
    /// 題名を探す行数．長いメモでも，先頭だけを調べる．
    private static let titleSearchLimit = 20
    private static let titleLimit = 200

    /// 最初の文字のある行．見出しやリスト，太字などの記号は除く．空のページは nil．
    public var title: String? {
        let lines = text.split(maxSplits: Self.titleSearchLimit, whereSeparator: \.isNewline)
            .prefix(Self.titleSearchLimit)
            .filter { !$0.allSatisfy(\.isWhitespace) }
        guard let first = lines.first else { return nil }
        let blocks = MarkdownParser.blocks(in: lines.joined(separator: "\n"))
        let title = blocks.lazy.compactMap(Self.title(of:)).first ?? first.trimmingCharacters(in: .whitespaces)
        return title.count > Self.titleLimit ? title.prefix(Self.titleLimit) + "…" : title
    }

    /// 末尾の改行は数えない．
    public var lineCount: Int {
        guard !text.isEmpty else { return 0 }
        let count = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
        return text.last?.isNewline == true ? count - 1 : count
    }

    private static func title(of block: MarkdownBlock) -> String? {
        switch block {
        case .heading(_, let text): return plainText(text)
        case .paragraph(let lines), .listItem(_, _, let lines): return lines.lazy.compactMap(plainText).first
        case .quote(let blocks): return blocks.lazy.compactMap(title(of:)).first
        case .code(_, let lines): return lines.lazy.compactMap(nonBlank).first
        case .table(let table): return table.rows.first.flatMap { plainText($0.joined(separator: " ")) }
        case .rule: return nil
        }
    }

    private static func plainText(_ line: String) -> String? {
        nonBlank(MarkdownParser.runs(in: line).map(\.text).joined())
    }

    private static func nonBlank(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}
