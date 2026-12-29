import Foundation

/// リポジトリで決めたこと．AI に，同じ提案を繰り返させないために残す．
public struct Decision: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// 守る制約．
        case constraint
        /// 試したか検討したうえで，採用しなかった案．
        case deadEnd

        /// 表示言語を変えても同じノートに書き足せるように，ノートではこの名前を使う．
        public var tag: String {
            switch self {
            case .constraint: return "Constraint"
            case .deadEnd: return "Dead-End"
            }
        }

        public var displayName: String {
            switch self {
            case .constraint: return L10n.tr(ja: "制約", en: "Constraint")
            case .deadEnd: return L10n.tr(ja: "却下案", en: "Dead-End")
            }
        }
    }

    public var id: UUID
    public var kind: Kind
    public var text: String
    public var createdAt: Date

    public init(id: UUID = UUID(), kind: Kind, text: String, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.text = text
        self.createdAt = createdAt
    }

    public var title: String {
        "\(kind.displayName): \(text)"
    }
}

/// メモから，「制約: …」と「却下案: …」の行を取り出す．
public enum DecisionParser {
    public struct Entry: Sendable, Equatable {
        public var kind: Decision.Kind
        public var text: String

        public init(kind: Decision.Kind, text: String) {
            self.kind = kind
            self.text = text
        }
    }

    private static let tagPattern = "#?(constraint|dead[- ]?end|制約|却下案)"
    /// 「**制約**: …」と「**制約:** …」のように，太字にした書き方も読み取る．
    private static let regex = try? NSRegularExpression(
        pattern: "^[\\s>]*(?:\\*\\*\(tagPattern)\\s*[:：]\\*\\*|\\*\\*\(tagPattern)\\*\\*\\s*[:：]|\(tagPattern)\\s*[:：])\\s*(\\S.*?)\\s*$",
        options: .caseInsensitive
    )
    private static let tagGroups = 1...3
    private static let textGroup = 4

    /// コードの中の行は対象にしない．
    public static func entries(in text: String) -> [Entry] {
        MarkdownParser.outline(of: text).filter { !$0.isCode }.compactMap { line in
            if case .item(_, let text) = line.role { return entry(in: text) }
            return entry(in: line.text)
        }
    }

    private static func entry(in line: String) -> Entry? {
        let source = line as NSString
        guard let match = regex?.firstMatch(in: line, range: NSRange(location: 0, length: source.length)),
              let tagRange = tagGroups.map(match.range(at:)).first(where: { $0.location != NSNotFound })
        else { return nil }
        let isConstraint = ["constraint", "制約"].contains(source.substring(with: tagRange).lowercased())
        return Entry(kind: isConstraint ? .constraint : .deadEnd, text: source.substring(with: match.range(at: textGroup)))
    }
}

/// 決めたことを，指示に添えられる 2〜3 行にまとめる．AI は使わず，新しいものから入る分だけを選ぶ．
public enum DecisionSummary {
    /// 種類ごとの 1 行に入れる長さ．
    private static let lineLimit = 240

    /// 決めたことがなければ nil．
    public static func text(for decisions: [Decision]) -> String? {
        let lines = Decision.Kind.allCases.compactMap { kind in
            line(of: decisions.filter { $0.kind == kind }.sorted { $0.createdAt > $1.createdAt }, kind: kind)
        }
        guard !lines.isEmpty else { return nil }
        let heading = L10n.tr(
            ja: "このリポジトリで決まっていること（従ってください）:", en: "Already decided in this repository (please follow):"
        )
        return ([heading] + lines).joined(separator: "\n")
    }

    /// 見出しは，もう一度記録したときに制約や却下案として読み取られない言葉にする．
    private static func line(of decisions: [Decision], kind: Decision.Kind) -> String? {
        guard let newest = decisions.first else { return nil }
        let separator = L10n.tr(ja: "；", en: "; ")
        var joined = newest.text.count > lineLimit ? newest.text.prefix(lineLimit) + "…" : newest.text
        var count = 1
        for decision in decisions.dropFirst() where joined.count + separator.count + decision.text.count <= lineLimit {
            joined += separator + decision.text
            count += 1
        }
        let omitted = decisions.count - count
        let heading: String
        switch kind {
        case .constraint: heading = L10n.tr(ja: "守る制約", en: "Constraints")
        case .deadEnd: heading = L10n.tr(ja: "却下した案（再提案しない）", en: "Rejected (do not suggest again)")
        }
        let note = omitted == 0 ? "" : L10n.tr(ja: "（ほか\(omitted)件）", en: " (\(omitted) more)")
        return "- \(heading): \(joined)\(note)"
    }
}

/// リポジトリごとの記録．同じ名前のリポジトリや worktree を区別できるように，Git の共通フォルダの場所で見分ける．
public struct DecisionVault: Codable, Sendable, Equatable {
    public struct Repository: Codable, Sendable, Equatable {
        public var directory: String
        /// ファイルを読む人のための名前．
        public var name: String
        public var decisions: [Decision]
    }

    public private(set) var repositories: [Repository]

    public init(repositories: [Repository] = []) {
        self.repositories = repositories
    }

    /// 新しい順に返す．同時に記録したものは，メモに書いた順に並べる．
    public func decisions(in directory: String) -> [Decision] {
        let decisions = repositories.first { $0.directory == directory }?.decisions ?? []
        return decisions.enumerated()
            .sorted { ($1.element.createdAt, $0.offset) < ($0.element.createdAt, $1.offset) }
            .map(\.element)
    }

    /// 同じ内容は重ねて記録しない．
    /// - Returns: 新しく記録した数．
    public mutating func add(
        _ entries: [DecisionParser.Entry], directory: String, name: String, now: Date = Date()
    ) -> Int {
        let index = repositories.firstIndex { $0.directory == directory }
        var repository = index.map { repositories[$0] } ?? Repository(directory: directory, name: name, decisions: [])
        let previousCount = repository.decisions.count
        for entry in entries where !repository.decisions.contains(where: { $0.kind == entry.kind && $0.text == entry.text }) {
            repository.decisions.append(Decision(kind: entry.kind, text: entry.text, createdAt: now))
        }
        let addedCount = repository.decisions.count - previousCount
        guard addedCount > 0 else { return 0 }
        if let index {
            repositories[index] = repository
        } else {
            repositories.append(repository)
        }
        return addedCount
    }

    public mutating func remove(_ ids: Set<UUID>, directory: String) {
        guard let index = repositories.firstIndex(where: { $0.directory == directory }) else { return }
        repositories[index].decisions.removeAll { ids.contains($0.id) }
        if repositories[index].decisions.isEmpty {
            repositories.remove(at: index)
        }
    }
}

public struct UnreadableDecisionsError: LocalizedError, Equatable {
    public let path: String

    public var errorDescription: String? {
        L10n.tr(
            ja: "記録を読み取れません．内容を失わないように，変更を中止しました: \(path)",
            en: "The records could not be read. Nothing was changed, so that they are not lost: \(path)"
        )
    }
}

/// 記録のファイル．メモの保存とは別に，利用者が記録を選んだときだけ書く．
public struct DecisionVaultFile: Sendable {
    private struct Document: Codable {
        var version: Int
        var repositories: [DecisionVault.Repository]
    }

    private static let currentVersion = 1

    public let url: URL

    public init(url: URL = QuickMemoPaths.dataDirectory().appendingPathComponent("decisions.json")) {
        self.url = url
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// 読めないときは，空の記録で上書きしないように失敗させる．
    public func load() throws -> DecisionVault {
        guard exists else { return DecisionVault() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: url), let document = try? decoder.decode(Document.self, from: data),
              document.version == Self.currentVersion
        else { throw UnreadableDecisionsError(path: url.path) }
        return DecisionVault(repositories: document.repositories)
    }

    public func save(_ vault: DecisionVault) throws {
        guard !vault.repositories.isEmpty else {
            if exists { try FileManager.default.removeItem(at: url) }
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Document(version: Self.currentVersion, repositories: vault.repositories))
        try PrivateFile.ensureDirectory(url.deletingLastPathComponent())
        try PrivateFile.write(data, to: url)
    }
}
