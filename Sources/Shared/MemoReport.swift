import Foundation

/// 外部のツールに渡す，1 つのタブのメモの情報．
/// 項目の名前は `--json` の出力にそのまま使うため，変えるときは `MemoJSON.schemaVersion` を上げる．
public struct TabReport: Codable, Sendable, Equatable {
    public struct Page: Codable, Sendable, Equatable {
        /// 1 から始まる番号．
        public var number: Int
        public var characterCount: Int
        public var openTaskCount: Int
        public var completedTaskCount: Int
        public var text: String
    }

    public var id: String
    public var name: String
    public var isActive: Bool
    public var isOpen: Bool
    public var isCollapsed: Bool
    public var isPinned: Bool
    public var color: MemoColorTag
    public var pageCount: Int
    /// 1 から始まる番号．
    public var activePage: Int
    public var characterCount: Int
    public var openTaskCount: Int
    public var completedTaskCount: Int
    public var updatedAt: Date
    /// 指示の進み具合．チェックリストも，AI CLI からの知らせもなければ nil．
    public var stage: PromptProgress.Stage?
    /// AI CLI が処理を始めたか，終えた時刻．
    public var stageSince: Date?
    /// 文章は長くなることがあるため，1 つのタブを指定して求めたときだけ含める．
    public var pages: [Page]?

    /// - Parameter pageNumber: 含めるページ．省略するとすべてのページ．
    public init(session: MemoSession, isActive: Bool, includesText: Bool = false, pageNumber: Int? = nil) {
        let pages = session.pages.enumerated().map { index, page in
            let boxes = ChecklistOutline(page.text).allItems.filter { $0.boxOffset != nil }
            let completed = boxes.filter(\.isChecked).count
            return Page(
                number: index + 1,
                characterCount: page.text.count,
                openTaskCount: boxes.count - completed,
                completedTaskCount: completed,
                text: page.text
            )
        }
        id = session.contextID
        name = session.displayName
        self.isActive = isActive
        isOpen = session.isOpen
        isCollapsed = session.isCollapsed
        isPinned = session.isPinnedOnTop
        color = session.colorTag
        pageCount = pages.count
        activePage = session.activePageIndex + 1
        characterCount = pages.map(\.characterCount).reduce(0, +)
        openTaskCount = pages.map(\.openTaskCount).reduce(0, +)
        completedTaskCount = pages.map(\.completedTaskCount).reduce(0, +)
        updatedAt = session.updatedAt
        let progress = PromptProgress(
            openTaskCount: openTaskCount, completedTaskCount: completedTaskCount, agent: session.agent
        )
        stage = progress?.stage
        stageSince = progress?.since
        self.pages = includesText ? pages.filter { pageNumber == nil || $0.number == pageNumber } : nil
    }

    /// ステータスバーなどに置く，短い 1 行．何も書かれておらず，処理中でもなければ nil．
    public var statusLine: String? {
        let running = stage == .inFlight ? L10n.tr(ja: "処理中", en: "in flight") : nil
        let line = [running, taskLine].compactMap { $0 }.joined(separator: L10n.tr(ja: "・", en: ", "))
        return line.isEmpty ? nil : line
    }

    private var taskLine: String? {
        guard characterCount > 0 else { return nil }
        guard openTaskCount + completedTaskCount > 0 else {
            return L10n.tr(ja: "メモあり", en: "Memo")
        }
        return L10n.tr(
            ja: "未完了 \(openTaskCount)・完了 \(completedTaskCount)", en: "\(openTaskCount) open, \(completedTaskCount) done"
        )
    }
}

extension MemoSessionStore {
    /// メモのあるタブ．並び順は一覧と同じ．
    public func reports() -> [TabReport] {
        summaries().compactMap { report(for: $0.contextID) }
    }

    /// メモがなければ nil．
    public func report(for contextID: String, includesText: Bool = false, pageNumber: Int? = nil) -> TabReport? {
        guard let session = session(for: contextID), session.isOpen || session.hasText else { return nil }
        return TabReport(
            session: session, isActive: contextID == activeContextID, includesText: includesText, pageNumber: pageNumber
        )
    }
}

/// `--json` の出力．どの出力も 1 行で，`schemaVersion` を含む．
public enum MemoJSON {
    /// 項目を加えるだけなら変えない．項目の削除や意味の変更で上げる．
    public static let schemaVersion = 1

    private struct Tabs: Encodable {
        let schemaVersion = MemoJSON.schemaVersion
        let isRunning: Bool
        let tabs: [TabReport]
    }

    private struct Tab: Encodable {
        let isRunning: Bool
        let tab: TabReport?

        private enum Key: CodingKey {
            case schemaVersion, isRunning, tab
        }

        /// メモがないことが分かるように，`tab` を省かず `null` にする．
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(MemoJSON.schemaVersion, forKey: .schemaVersion)
            try container.encode(isRunning, forKey: .isRunning)
            try container.encode(tab, forKey: .tab)
        }
    }

    private struct Results: Encodable {
        struct Item: Encodable {
            let id: String
            let name: String
            let snippet: String
            let updatedAt: Date
        }

        let schemaVersion = MemoJSON.schemaVersion
        let isRunning: Bool
        let results: [Item]
    }

    private struct Templates: Encodable {
        let schemaVersion = MemoJSON.schemaVersion
        let templates: [String]
    }

    private struct Settings: Encodable {
        struct Problem: Encodable {
            let key: String
            let message: String
        }

        let schemaVersion = MemoJSON.schemaVersion
        let settings: [String: SettingValue]
        let problems: [Problem]
    }

    private struct Failure: Encodable {
        struct Detail: Encodable {
            let message: String
        }

        let schemaVersion = MemoJSON.schemaVersion
        let error: Detail
    }

    public static func tabs(_ tabs: [TabReport], isRunning: Bool) throws -> String {
        try encode(Tabs(isRunning: isRunning, tabs: tabs))
    }

    public static func tab(_ tab: TabReport?, isRunning: Bool) throws -> String {
        try encode(Tab(isRunning: isRunning, tab: tab))
    }

    public static func results(_ results: [MemoSearchResult], isRunning: Bool) throws -> String {
        let items = results.map {
            Results.Item(id: $0.contextID, name: $0.label, snippet: $0.snippet, updatedAt: $0.updatedAt)
        }
        return try encode(Results(isRunning: isRunning, results: items))
    }

    public static func templates(_ names: [String]) throws -> String {
        try encode(Templates(templates: names))
    }

    public static func settings(_ report: SettingsReport) throws -> String {
        try encode(Settings(
            settings: Dictionary(uniqueKeysWithValues: report.entries.map { ($0.key, $0.value) }),
            problems: report.problems.map { .init(key: $0.key, message: $0.problem ?? "") }
        ))
    }

    public static func failure(_ message: String) throws -> String {
        try encode(Failure(error: .init(message: message)))
    }

    private static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
