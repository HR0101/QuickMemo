import Darwin
import Foundation

/// メモをディスクに残す期間．既定は残さない．
public enum MemoRetention: Int, CaseIterable, Sendable {
    case off = 0
    case oneDay = 1
    case sevenDays = 7
    case thirtyDays = 30
    /// 自動では消さない．
    case forever = -1

    private static let secondsPerDay: TimeInterval = 86_400

    public var isEnabled: Bool { self != .off }

    public var displayName: String {
        switch self {
        case .off:
            return L10n.tr(ja: "保存しない", en: "Do Not Save")
        case .forever:
            return L10n.tr(ja: "ずっと保存", en: "Keep Forever")
        case .oneDay, .sevenDays, .thirtyDays:
            return L10n.tr(ja: "\(rawValue)日間保存", en: "Keep for \(rawValue) Day\(rawValue == 1 ? "" : "s")")
        }
    }

    public func isExpired(updatedAt: Date, now: Date) -> Bool {
        guard self != .forever else { return false }
        return now.timeIntervalSince(updatedAt) > TimeInterval(rawValue) * Self.secondsPerDay
    }
}

/// ターミナルのタブが閉じられたとき，そのメモをどうするか．既定は残す．
public enum TabCloseAction: String, CaseIterable, Sendable {
    case keep
    case delete
    /// ノートへ追記してから消す．
    case archive

    public var displayName: String {
        switch self {
        case .keep:
            return L10n.tr(ja: "メモを残す", en: "Keep the Memo")
        case .delete:
            return L10n.tr(ja: "メモを削除", en: "Delete the Memo")
        case .archive:
            return L10n.tr(ja: "ノートに追記してからクリア", en: "Append to Notes, Then Clear")
        }
    }

    /// 自動で処理してよいメモか．「保存しない」と指定されたメモは，ファイルに残る追記の対象にしない．
    public func applies(to session: MemoSession) -> Bool {
        switch self {
        case .keep: return false
        case .delete: return !MemoArchiver.isTabIndependent(session.contextID)
        case .archive: return session.isSavable
        }
    }
}

/// メモを開いたターミナルのプロセス．
public struct TerminalOwner: Codable, Sendable, Equatable {
    public var bundleID: String
    public var pid: pid_t
    /// 起動時刻を含む識別子．PID が別のプロセスに再利用されても区別できる．
    public var processIdentifier: String

    public init?(bundleID: String, pid: pid_t) {
        guard let identifier = ProcessIdentity.identifier(of: pid) else { return nil }
        self.bundleID = bundleID
        self.pid = pid
        self.processIdentifier = identifier
    }

    /// 保存したときと同じプロセスが今も動いているか．
    public var isStillRunning: Bool {
        ProcessIdentity.identifier(of: pid) == processIdentifier
    }
}

/// ディスクに書き出すメモ 1 件分．
public struct SavedMemo: Codable, Sendable, Equatable {
    public var contextID: String
    public var label: String
    public var pages: [String]
    public var activePageIndex: Int
    public var colorTag: MemoColorTag
    public var isPinnedOnTop: Bool
    public var updatedAt: Date
    /// 保存時のターミナル．同じプロセスが続いている間だけタブ ID を信用できる．
    public var terminal: TerminalOwner?
    /// 閲覧モードを加える前に保存したファイルにはない．
    public var isViewMode: Bool?
    /// iCloud Drive に書き出したファイルの名前．
    public var cloudFileName: String?
    /// 最後に iCloud Drive へ書き出せた内容のダイジェスト．
    public var cloudDigest: String?
    /// 利用者がタブに付けた名前．
    public var customName: String?
    /// 最後にターミナルへ送ったときの，Git の状態．
    public var sentState: GitState?
    /// AI に見せないか．指定したメモだけに書く．
    public var isHiddenFromAI: Bool?

    public init(session: MemoSession, terminal: TerminalOwner?) {
        contextID = session.contextID
        label = session.label
        pages = session.pages.map(\.text)
        activePageIndex = session.activePageIndex
        colorTag = session.colorTag
        isPinnedOnTop = session.isPinnedOnTop
        updatedAt = session.updatedAt
        self.terminal = terminal
        isViewMode = session.isViewMode
        cloudFileName = session.cloudFileName
        cloudDigest = session.cloudDigest
        customName = session.customName
        sentState = session.sentState
        isHiddenFromAI = session.isHiddenFromAI ? true : nil
    }

    func makeSession(contextID: String) -> MemoSession {
        var session = MemoSession(
            contextID: contextID,
            label: label,
            pages: pages.prefix(MemoSession.maxPages).map { MemoPage(text: $0) },
            activePageIndex: activePageIndex,
            isPinnedOnTop: isPinnedOnTop,
            colorTag: colorTag,
            updatedAt: updatedAt,
            isHiddenFromAI: isHiddenFromAI ?? false,
            isViewMode: isViewMode ?? false,
            cloudFileName: cloudFileName,
            cloudDigest: cloudDigest,
            customName: customName.flatMap(MemoSession.normalizedName),
            // タブから切り離したメモでは，どのタブの状態か分からない．
            sentState: MemoArchiver.isTabIndependent(contextID) ? nil : sentState
        )
        // 止めたメモは書き出さないため，保存されていた秘密の情報は，利用者が許可したものか，
        // 検出を始める前のもの．更新や検出の追加で，保存済みのメモが消えないようにする．
        session.allowsSecrets = session.detectedSecret != nil
        return session
    }
}

public struct RestoredMemo: Sendable, Equatable {
    public var session: MemoSession
    /// タブに結び付いたまま復元できた場合のターミナル．
    public var terminal: TerminalOwner?
}

public enum MemoArchiver {
    /// タブに結び付けられない復元メモの ID の接頭辞．
    public static let detachedPrefix = "saved:"
    private static let detachedIDLength = 8

    /// 書き出す対象を選ぶ．保存しないと指定されたメモと，期限切れのメモは含めない．空のメモは，名前や「AI に見せない」を指定したものだけを残す．
    public static func savedMemos(
        from sessions: [MemoSession],
        retention: MemoRetention,
        now: Date,
        terminal: (String) -> TerminalOwner?
    ) -> [SavedMemo] {
        guard retention.isEnabled else { return [] }
        return sessions
            .filter { ($0.isSavable || hasOnlyTabSettings($0)) && !retention.isExpired(updatedAt: $0.updatedAt, now: now) }
            .sorted { $0.contextID < $1.contextID }
            .map { SavedMemo(session: $0, terminal: terminal($0.contextID)) }
    }

    /// 復元する．ターミナルが再起動するとタブ ID は別のタブに再利用されることがあるため，
    /// 同じプロセスだと確認できないメモはタブから切り離し，誤ったタブへの表示と送信を防ぐ．
    /// - Parameter occupied: すでにメモがあるタブ．どちらのメモも失わないように，復元するほうを切り離す．
    public static func restoredMemos(
        from memos: [SavedMemo],
        retention: MemoRetention,
        now: Date,
        occupied: Set<String> = [],
        isRunning: (TerminalOwner) -> Bool = { $0.isStillRunning }
    ) -> [RestoredMemo] {
        guard retention.isEnabled else { return [] }
        return memos
            .filter { !retention.isExpired(updatedAt: $0.updatedAt, now: now) }
            .compactMap { memo in
                let isOccupied = occupied.contains(memo.contextID)
                if isTabIndependent(memo.contextID), !isOccupied {
                    return RestoredMemo(session: memo.makeSession(contextID: memo.contextID))
                }
                if let terminal = memo.terminal, !isOccupied, isRunning(terminal) {
                    return RestoredMemo(
                        session: memo.makeSession(contextID: memo.contextID), terminal: terminal
                    )
                }
                let session = memo.makeSession(contextID: makeDetachedID())
                // タブへの指定だけを残したメモは，元のタブがなければ使えない．
                return session.hasText ? RestoredMemo(session: session) : nil
            }
    }

    private static func hasOnlyTabSettings(_ session: MemoSession) -> Bool {
        (session.customName != nil || session.isHiddenFromAI) && !session.hasText && !session.isExcludedFromSaving
    }

    public static func isDetached(_ contextID: String) -> Bool {
        contextID.hasPrefix(detachedPrefix)
    }

    public static func makeDetachedID() -> String {
        detachedPrefix + UUID().uuidString.lowercased().prefix(detachedIDLength)
    }

    public static func isTabIndependent(_ contextID: String) -> Bool {
        contextID == TerminalContextID.global || contextID == TerminalContextID.warp || isDetached(contextID)
    }
}

/// 所有者だけが読み書きできるファイルの操作．
public enum PrivateFile {
    public static let fileMode: mode_t = 0o600
    public static let directoryMode: mode_t = 0o700

    public static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: Int(directoryMode)]
        )
        guard chmod(url.path, directoryMode) == 0 else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
        }
    }

    /// Time Machine などのバックアップに，期限切れや削除済みの文章を残さない．
    /// ファイルを置き換えると設定が消えるため，書き込むたびに行う．
    public static func excludeFromBackup(_ url: URL) throws {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
    }

    private static let temporaryPrefix = ".quickmemo."
    private static let temporarySuffix = ".tmp"

    /// メモを書き出す．利用者が選んだ既存のフォルダの権限は変えず，新しく作るフォルダだけを非公開にする．
    /// 書き出し先がシンボリックリンクなら，リンクを残したままリンク先を更新する．
    public static func export(_ text: String, to url: URL) throws {
        let destination = url.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: Int(directoryMode)]
        )
        try write(Data(text.utf8), to: destination)
    }

    /// まだ使われていないファイル名．同じ名前があれば「名前 2」のように番号を付ける．
    public static func unusedURL(in folder: URL, base: String, pathExtension: String = "md") -> URL {
        var candidate = folder.appendingPathComponent("\(base).\(pathExtension)")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(number).\(pathExtension)")
            number += 1
        }
        return candidate
    }

    /// ファイルがなければ nil．あるのに開けないときは，空のファイルと取り違えないように失敗する．
    public static func contents(of url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw UnreadableFileError.cannotOpen(path: url.path, reason: error.localizedDescription)
        }
    }

    private static let setAsideMark = ".corrupt"

    /// 壊れたファイルを，同じフォルダの「名前.corrupt」に移す．すでにあれば番号を付ける．
    public static func setAside(_ url: URL) throws -> URL {
        let base = url.deletingPathExtension().lastPathComponent + setAsideMark
        let destination = unusedURL(in: url.deletingLastPathComponent(), base: base, pathExtension: url.pathExtension)
        guard rename(url.path, destination.path) == 0 else {
            throw UnreadableFileError.cannotOpen(path: url.path, reason: String(cString: strerror(errno)))
        }
        _ = chmod(destination.path, fileMode)
        return destination
    }

    public static func setAsideURLs(of url: URL) -> [URL] {
        let folder = url.deletingLastPathComponent()
        let prefix = url.deletingPathExtension().lastPathComponent + setAsideMark
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) && $0.hasSuffix("." + url.pathExtension) }.sorted()
            .map(folder.appendingPathComponent)
    }

    /// 書き込み中の異常終了で残った一時ファイルを消す．
    /// `legacyName` には，v0.5.2 以前の一時ファイル名に使われていた元のファイル名を渡す．
    public static func removeTemporaryFiles(in directory: URL, legacyName: String) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasSuffix(temporarySuffix)
            && (name.hasPrefix(temporaryPrefix) || name.hasPrefix(".\(legacyName)."))
        {
            unlink(directory.appendingPathComponent(name).path)
        }
    }

    /// 途中で終了しても元のファイルが壊れないよう，一時ファイルに書いてから置き換える．
    /// 一時ファイルは最初から 0600 で作り，他のユーザーが読める瞬間を作らない．
    public static func write(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(temporaryPrefix + UUID().uuidString + temporarySuffix)
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, fileMode)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: temporary.path])
        }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(temporary.path, url.path) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }
}

/// ファイルはあるのに，内容を読めない．空の内容で上書きしないように，失敗として扱う．
public enum UnreadableFileError: LocalizedError, Equatable {
    /// 権限がないなどの理由で，ファイルを開けない．
    case cannotOpen(path: String, reason: String)
    /// 新しい版の QuickMemo が保存した．
    case newerVersion(path: String)

    public var errorDescription: String? {
        switch self {
        case .cannotOpen(let path, let reason):
            return L10n.tr(ja: "ファイルを開けません（\(path)）: \(reason)", en: "The file could not be opened (\(path)): \(reason)")
        case .newerVersion(let path):
            return L10n.tr(
                ja: "新しい版の QuickMemo で保存されています．QuickMemo を更新してください: \(path)",
                en: "It was saved by a newer version of QuickMemo. Update QuickMemo: \(path)"
            )
        }
    }
}

/// 保存ファイルの読み書き．
public struct MemoArchiveFile: Sendable {
    private struct Document: Codable {
        var version: Int
        var memos: [SavedMemo]
    }

    private struct VersionOnly: Decodable {
        var version: Int
    }

    public struct Contents: Sendable, Equatable {
        public var memos: [SavedMemo]
        /// 壊れていたファイルを退避した場所．
        public var setAsideURL: URL?
    }

    private static let currentVersion = 1

    public let url: URL

    public init(url: URL = QuickMemoPaths.dataDirectory().appendingPathComponent("memos.json")) {
        self.url = url
    }

    /// 退避したファイル．何度壊れても，前に退避したものを上書きしない．
    public var corruptURLs: [URL] {
        PrivateFile.setAsideURLs(of: url)
    }

    public func load(cipher: MemoCipher? = nil) throws -> [SavedMemo] {
        try loadContents(cipher: cipher).memos
    }

    /// 壊れたファイルは退避し，空として扱う．上書きで失わせず，起動も妨げない．
    /// 鍵がないとき，開けないとき，新しい版で保存されているときは，ファイルに触れずに失敗する．
    public func loadContents(cipher: MemoCipher? = nil) throws -> Contents {
        removeTemporaryFiles()
        guard let data = try PrivateFile.contents(of: url) else { return Contents(memos: []) }
        let isSealed = MemoCipher.isSealed(data)
        if isSealed, cipher == nil { throw MemoKeyError.missing }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        if let plain = isSealed ? try? cipher?.open(data) : data,
           let version = try? decoder.decode(VersionOnly.self, from: plain).version {
            guard version <= Self.currentVersion else { throw UnreadableFileError.newerVersion(path: url.path) }
            if version == Self.currentVersion, let document = try? decoder.decode(Document.self, from: plain) {
                return Contents(memos: document.memos)
            }
        }
        let destination = try PrivateFile.setAside(url)
        // 退避したファイルを暗号化できなくても，メモは使えるようにする．
        try? convertCorruptFiles(from: nil, to: cipher)
        return Contents(memos: [], setAsideURL: destination)
    }

    /// 退避したファイルも，暗号化の設定に合わせる．読めないものは，そのまま残す．
    public func convertCorruptFiles(from current: MemoCipher?, to new: MemoCipher?) throws {
        for corruptURL in corruptURLs {
            guard let data = try? Data(contentsOf: corruptURL) else { continue }
            let isSealed = MemoCipher.isSealed(data)
            guard isSealed != (new != nil), let plain = isSealed ? try? current?.open(data) : data else { continue }
            try PrivateFile.write(new?.seal(plain) ?? plain, to: corruptURL)
            try PrivateFile.excludeFromBackup(corruptURL)
        }
    }

    public func save(_ memos: [SavedMemo], cipher: MemoCipher? = nil) throws {
        guard !memos.isEmpty else {
            try removeIfExists(url)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(version: Self.currentVersion, memos: memos))
        let directory = url.deletingLastPathComponent()
        try PrivateFile.ensureDirectory(directory)
        try PrivateFile.write(cipher?.seal(data) ?? data, to: url)

        try PrivateFile.excludeFromBackup(url)
    }

    /// 保存をやめたときに，退避したファイルも含めて消す．
    public func deleteAll() throws {
        removeTemporaryFiles()
        try removeIfExists(url)
        try corruptURLs.forEach(removeIfExists)
    }

    private func removeTemporaryFiles() {
        PrivateFile.removeTemporaryFiles(in: url.deletingLastPathComponent(), legacyName: url.lastPathComponent)
    }

    private func removeIfExists(_ target: URL) throws {
        do {
            try FileManager.default.removeItem(at: target)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
