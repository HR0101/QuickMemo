import Foundation

/// 見つかったページ．
public struct PageSearchResult: Sendable, Equatable {
    public let contextID: String
    public let pageID: UUID
    public let pageNumber: Int
    public let pageCount: Int
    public let tabName: String
    public let title: String
    public let updatedAt: Date
}

/// 開いているメモと復元したメモを，ページごとに探す．画面にだけ表示するため，保存しないメモも対象にする．
public struct PageSearch: Sendable {
    /// names と text は，大文字と小文字，全角と半角を区別せずに速く探せるよう，形をそろえたもの．
    private struct Entry: Sendable {
        let result: PageSearchResult
        let title: String
        let names: String
        let text: String
        let originalText: String
    }

    /// 一致した場所．先にあるものほど上に並べる．
    private enum Rank: Int {
        case title
        case tabName
        case text
    }

    private let entries: [Entry]
    private let shownPageID: UUID?

    /// - Parameter shownPageID: 今表示しているページ．語を入力するまでは一覧に出さない．
    public init(_ sessions: [MemoSession], shownPageID: UUID?) {
        self.shownPageID = shownPageID
        entries = sessions.sorted { $0.updatedAt > $1.updatedAt }.flatMap { session in
            session.pages.enumerated().compactMap { index, page in
                page.title.map { title in
                    Entry(
                        result: PageSearchResult(
                            contextID: session.contextID, pageID: page.id, pageNumber: index + 1,
                            pageCount: session.pages.count, tabName: session.displayName, title: title,
                            updatedAt: session.updatedAt
                        ),
                        title: MemoSearch.fold(title),
                        names: MemoSearch.fold("\(title)\n\(session.displayName)\n\(session.label)"),
                        text: MemoSearch.fold(page.text),
                        originalText: page.text
                    )
                }
            }
        }
    }

    /// 空白で区切ったすべての語を含むページを，題名，タブの名前，本文で一致した順に返す．同じ順位なら新しい順．
    public func results(for query: String) -> [PageSearchResult] {
        let terms = MemoSearch.terms(in: MemoSearch.fold(query))
        guard !terms.isEmpty else {
            return entries.map(\.result).filter { $0.pageID != shownPageID }
        }
        return entries.compactMap { entry in rank(of: entry, terms: terms).map { (rank: $0, result: entry.result) } }
            .enumerated()
            .sorted { ($0.element.rank.rawValue, $0.offset) < ($1.element.rank.rawValue, $1.offset) }
            .map(\.element.result)
    }

    /// 本文だけで一致したときの，その行．題名やタブの名前で一致したときは nil．
    public func snippet(for result: PageSearchResult, query: String) -> String? {
        guard let entry = entries.first(where: { $0.result.pageID == result.pageID }) else { return nil }
        let missing = MemoSearch.terms(in: query).filter { !MemoSearch.containsFolded(entry.names, MemoSearch.fold($0)) }
        return missing.isEmpty ? nil : MemoSearch.snippet(in: [entry.originalText], terms: missing)
    }

    private func rank(of entry: Entry, terms: [String]) -> Rank? {
        if terms.allSatisfy({ MemoSearch.containsFolded(entry.title, $0) }) { return .title }
        if terms.allSatisfy({ MemoSearch.containsFolded(entry.names, $0) }) { return .tabName }
        let isMatch = terms.allSatisfy { MemoSearch.containsFolded(entry.names, $0) || MemoSearch.containsFolded(entry.text, $0) }
        return isMatch ? .text : nil
    }
}
