import Foundation

public struct MemoSearchResult: Codable, Sendable, Equatable {
    public var contextID: String
    public var label: String
    public var updatedAt: Date
    /// 本文で最初に一致した行．タイトルだけが一致した場合は本文の最初の行．
    public var snippet: String

    public init(contextID: String, label: String, updatedAt: Date, snippet: String) {
        self.contextID = contextID
        self.label = label
        self.updatedAt = updatedAt
        self.snippet = snippet
    }
}

public enum MemoSearch {
    private static let snippetLimit = 80

    /// タイトルまたは本文に，空白で区切ったすべての語を含むメモを新しい順に返す．
    /// 大文字と小文字，全角と半角は区別しない．語が空なら更新日時だけで絞り込む．
    public static func search(
        _ sessions: [MemoSession],
        query: String,
        updatedSince: Date? = nil
    ) -> [MemoSearchResult] {
        let terms = terms(in: query)
        return sessions
            .filter { session in
                guard session.isSavable else { return false }
                if let updatedSince, session.updatedAt < updatedSince { return false }
                let haystack = ([session.label, session.customName ?? ""] + session.pages.map(\.text)).joined(separator: "\n")
                return terms.allSatisfy { contains(haystack, $0) }
            }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map {
                MemoSearchResult(
                    contextID: $0.contextID,
                    label: $0.displayName,
                    updatedAt: $0.updatedAt,
                    snippet: snippet(in: $0.pages.map(\.text), terms: terms)
                )
            }
    }

    static func terms(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func contains(_ text: String, _ term: String) -> Bool {
        text.range(of: term, options: [.caseInsensitive, .widthInsensitive]) != nil
    }

    /// 大文字と小文字，全角と半角の形をそろえる．長い文章を何度も探すときは，先にそろえておくと速い．
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }

    /// 形をそろえた文章から，形をそろえた語を探す．
    static func containsFolded(_ text: String, _ term: String) -> Bool {
        text.range(of: term, options: .literal) != nil
    }

    static func hasPrefix(_ text: String, _ term: String) -> Bool {
        text.range(of: term, options: [.caseInsensitive, .widthInsensitive, .anchored]) != nil
    }

    /// 語を含む最初の行．なければ最初の行．
    static func snippet(in texts: [String], terms: [String]) -> String {
        // 長いメモでは，見つかった行より後ろを調べない．
        let lines = texts.lazy
            .flatMap { $0.split(whereSeparator: \.isNewline) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let match = lines.first { line in terms.contains { contains(line, $0) } } ?? lines.first ?? ""
        return match.count > snippetLimit ? match.prefix(snippetLimit) + "…" : match
    }
}

/// `--since` の値を日時に変換する．`7d`，`12h`，`2026-12-27` の形式を受け付ける．
public enum SinceParser {
    private static let secondsPerHour: TimeInterval = 3_600
    private static let secondsPerDay: TimeInterval = 86_400

    public static func parse(_ raw: String, now: Date, calendar: Calendar = .current) -> Date? {
        if let unit = raw.last, let amount = Int(raw.dropLast()), amount > 0 {
            switch unit {
            case "h": return now.addingTimeInterval(-TimeInterval(amount) * secondsPerHour)
            case "d": return now.addingTimeInterval(-TimeInterval(amount) * secondsPerDay)
            default: break
            }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter.date(from: raw)
    }
}
