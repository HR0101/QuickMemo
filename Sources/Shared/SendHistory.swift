import Foundation

/// ターミナルへ送った文章．
public struct SentText: Codable, Sendable, Equatable {
    public var id: UUID
    public var sentAt: Date
    /// 文章があったメモ．
    public var contextID: String
    /// 送った先のタブの名前．
    public var tabName: String
    public var text: String

    public init(id: UUID = UUID(), sentAt: Date, contextID: String, tabName: String, text: String) {
        self.id = id
        self.sentAt = sentAt
        self.contextID = contextID
        self.tabName = tabName
        self.text = text
    }

    /// 履歴に残してよい文章か．保存しないメモが関わる文章と，秘密の情報を含む文章は残さない．
    /// 秘密の情報の保存を許可したメモでも，許可したのはメモの保存だけなので，履歴には残さない．
    /// - Parameters:
    ///   - source: 文章があったメモ．
    ///   - target: 送る先のタブのメモ．
    public static func isRecordable(_ text: String, source: MemoSession?, target: MemoSession?) -> Bool {
        let memos = [source, target].compactMap { $0 }
        return !text.allSatisfy(\.isWhitespace)
            && memos.allSatisfy { !$0.isExcludedFromSaving }
            && source?.isBlockedBySecret != true
            && SecretDetector.find(in: text) == nil
    }

    /// 一覧に出す最初の行．見出しなどの記号は除く．
    public var title: String {
        MemoPage(text: text).title ?? text
    }

    /// 題名とタブの名前以外で一致したときの，その行．
    public func snippet(for query: String) -> String? {
        let names = "\(title)\n\(tabName)"
        let missing = MemoSearch.terms(in: query).filter { !MemoSearch.contains(names, $0) }
        return missing.isEmpty ? nil : MemoSearch.snippet(in: [text], terms: missing)
    }
}

/// 送った文章の履歴．新しい順に並べる．
public struct SendHistory: Sendable, Equatable {
    public static let maxCount = 500

    public private(set) var items: [SentText]

    public init(_ items: [SentText] = []) {
        self.items = items.sorted { $0.sentAt > $1.sentAt }
    }

    /// 同じ文章を送り直したときは，前のものを残さず，一番上に移す．
    public mutating func add(_ item: SentText) {
        items.removeAll { $0.text == item.text }
        items.insert(item, at: 0)
        items = Array(items.prefix(Self.maxCount))
    }

    public mutating func removeExpired(retention: MemoRetention, now: Date) {
        items.removeAll { retention.isExpired(updatedAt: $0.sentAt, now: now) }
    }

    /// 「保存しない」に変えたメモの文章を消す．
    /// タブを閉じた後や再起動の後は，メモの ID が変わるため，メモに今ある文章も手がかりにする．
    public mutating func removeAll(from session: MemoSession) {
        items.removeAll { item in
            item.contextID == session.contextID || session.pages.contains { $0.text.contains(item.text) }
        }
    }

    /// 空白で区切ったすべての語を，文章かタブの名前に含むものを，新しい順に返す．
    public func search(_ query: String) -> [SentText] {
        let terms = MemoSearch.terms(in: MemoSearch.fold(query))
        guard !terms.isEmpty else { return items }
        return items.filter { item in
            let text = MemoSearch.fold("\(item.tabName)\n\(item.text)")
            return terms.allSatisfy { MemoSearch.containsFolded(text, $0) }
        }
    }
}

/// 履歴のファイル．1 行に 1 件の JSON を，古い順に書く（JSON Lines）．暗号化するときは，全体をまとめて暗号化する．
public struct SendHistoryFile: Sendable {
    public let url: URL

    public init(url: URL = QuickMemoPaths.dataDirectory().appendingPathComponent("history.jsonl")) {
        self.url = url
    }

    public struct Contents: Sendable, Equatable {
        public var history: SendHistory
        /// 壊れていたファイルを退避した場所．
        public var setAsideURL: URL?
    }

    /// 退避したファイル．
    public var corruptURLs: [URL] {
        PrivateFile.setAsideURLs(of: url)
    }

    public func load(cipher: MemoCipher? = nil) throws -> SendHistory {
        try loadContents(cipher: cipher).history
    }

    /// 読めない行は飛ばし，残りの履歴を使えるようにする．
    /// 鍵がないときや開けないときは，ファイルに触れずに失敗する．
    public func loadContents(cipher: MemoCipher? = nil) throws -> Contents {
        guard var data = try PrivateFile.contents(of: url) else { return Contents(history: SendHistory()) }
        if MemoCipher.isSealed(data) {
            guard let cipher else { throw MemoKeyError.missing }
            // 鍵が合わないだけのこともあるため，上書きしないように退避する．
            guard let plain = try? cipher.open(data) else {
                return Contents(history: SendHistory(), setAsideURL: try PrivateFile.setAside(url))
            }
            data = plain
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let items = data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(SentText.self, from: $0) }
        return Contents(history: SendHistory(items))
    }

    public func save(_ history: SendHistory, cipher: MemoCipher? = nil) throws {
        guard !history.items.isEmpty else {
            try delete()
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = Data()
        for item in history.items.reversed() {
            data.append(try encoder.encode(item))
            data.append(UInt8(ascii: "\n"))
        }
        try PrivateFile.ensureDirectory(url.deletingLastPathComponent())
        try PrivateFile.write(cipher?.seal(data) ?? data, to: url)
        try PrivateFile.excludeFromBackup(url)
    }

    /// 履歴を消すときに，退避したファイルも含めて消す．
    public func deleteAll() throws {
        try delete()
        try corruptURLs.forEach { try FileManager.default.removeItem(at: $0) }
    }

    private func delete() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
