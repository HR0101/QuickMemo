import CryptoKit
import Foundation

public enum CloudMemoError: Error, LocalizedError, Equatable {
    case unavailable
    case notDownloaded(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            return L10n.tr(ja: "iCloud Drive が見つかりません", en: "iCloud Drive was not found")
        case .notDownloaded(let name):
            return L10n.tr(
                ja: "「\(name)」を iCloud からダウンロードしています", en: "\"\(name)\" is still downloading from iCloud"
            )
        }
    }
}

public enum CloudMemoOperation: Sendable, Equatable {
    /// 以前の起動で最後に書き出した内容のダイジェストを覚える．ファイルには触れない．
    case adopt(name: String, digest: String?)
    case write(name: String, text: String)
    case remove(name: String)
}

/// メモの変化から，iCloud Drive で行う操作を決める．ファイルには触れない．
/// フォルダとの差分では判断しない．メモを保存しない設定では起動直後のメモが空のため，
/// 差分で消すと，以前に書き出したファイルや別の Mac のファイルまで失われる．
public struct CloudMemoTracker: Sendable {
    public struct Changes: Sendable, Equatable {
        /// メモの ID と，新しく割り当てるファイル名．nil は割り当ての解除．
        public var names: [String: String?] = [:]
        public var operations: [CloudMemoOperation] = []
    }

    private static let fileExtension = ".md"
    private static let suffixLength = 8
    private static let maxLabelLength = 40

    /// この起動中に扱ったファイルと，最後に書き出した内容．nil は再試行が必要なもの．
    private var texts: [String: String?] = [:]

    public init() {}

    public mutating func adopt(_ sessions: [MemoSession]) -> [CloudMemoOperation] {
        sessions.compactMap { session in
            guard let name = session.cloudFileName, Self.isValidName(name) else { return nil }
            // 書き出す前に終了したり，コピーをオフにしている間に編集したりすると，ファイルはメモより古い．
            let text = session.markdownDocument()
            texts[name] = .some(CloudMemoFolder.digest(of: text) == session.cloudDigest ? text : nil)
            return .adopt(name: name, digest: session.cloudDigest)
        }
    }

    public mutating func changes(for sessions: [MemoSession], now: Date = Date()) -> Changes {
        var changes = Changes()
        var used: Set<String> = []
        for session in sessions.sorted(by: { $0.contextID < $1.contextID }) {
            guard session.isSavable else {
                if session.cloudFileName != nil {
                    changes.names[session.contextID] = .some(nil)
                }
                continue
            }
            // タブ名は作業中に何度も変わるため，最初に付けた名前を使い続ける．
            var name = session.cloudFileName ?? ""
            if !Self.isValidName(name) || used.contains(name) {
                name = Self.makeName(label: session.displayName, now: now)
                changes.names[session.contextID] = name
            }
            used.insert(name)
            let text = session.markdownDocument()
            guard texts[name] != .some(.some(text)) else { continue }
            texts[name] = .some(text)
            changes.operations.append(.write(name: name, text: text))
        }
        for name in texts.keys.filter({ !used.contains($0) }).sorted() {
            texts[name] = nil
            changes.operations.append(.remove(name: name))
        }
        return changes
    }

    /// 失敗した操作を，次に調べるときにやり直す．
    public mutating func markFailed(_ name: String) {
        texts[name] = .some(nil)
    }

    static func isValidName(_ name: String) -> Bool {
        name.hasSuffix(fileExtension) && !name.hasPrefix(".") && !name.contains("/")
    }

    static func makeName(label: String, now: Date, timeZone: TimeZone = .current) -> String {
        let date = (try? MomentDateFormat.string(from: now, format: "YYYY-MM-DD", timeZone: timeZone)) ?? "memo"
        // AI CLI はタブ名の先頭に，作業中を表す記号を付けることがある．
        let words = label.drop { !$0.isLetter && !$0.isNumber }
        let safeLabel = EditorTextHelpers.sanitizeExportFilename(String(words.prefix(maxLabelLength)))
        let suffix = UUID().uuidString.lowercased().prefix(suffixLength)
        return "\(date) \(safeLabel) \(suffix)\(fileExtension)"
    }
}

/// iCloud Drive の QuickMemo フォルダ．ダウンロードや許可の確認で待たされることがあるため，メインスレッドでは使わない．
public struct CloudMemoFolder: Sendable {
    public static let folderName = "QuickMemo"
    private static let editedSuffix = " (edited)"

    private let drive: URL
    /// 最後に書き出した内容のダイジェスト．iPhone などで編集されたファイルを見分けるために使う．
    private var written: [String: String] = [:]

    public init(drive: URL = CloudMemoFolder.defaultDrive()) {
        self.drive = drive
    }

    public static func defaultDrive() -> URL {
        if let override = ProcessInfo.processInfo.environment["QUICK_MEMO_ICLOUD_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    public var url: URL {
        drive.appendingPathComponent(Self.folderName, isDirectory: true)
    }

    /// iCloud Drive を使っていない Mac で，同期されないフォルダを作らないために確かめる．
    public var isAvailable: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: drive.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public static func digest(of text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public mutating func perform(_ operation: CloudMemoOperation) throws {
        switch operation {
        case .adopt(let name, let digest):
            written[name] = digest
        case .write(let name, let text):
            try write(text, name: name)
        case .remove(let name):
            try remove(name)
        }
    }

    private mutating func write(_ text: String, name: String) throws {
        guard isAvailable else { throw CloudMemoError.unavailable }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let file = url.appendingPathComponent(name)
        if let current = try currentText(of: file), current != text, Self.digest(of: current) != written[name] {
            // 別の機器で編集された内容を，上書きで失わせない．
            try FileManager.default.moveItem(at: file, to: unusedEditedURL(for: name))
        }
        try PrivateFile.write(Data(text.utf8), to: file)
        written[name] = Self.digest(of: text)
    }

    /// 書き出した内容から変わっているファイルは，利用者が編集したものとして残す．
    private mutating func remove(_ name: String) throws {
        guard isAvailable else { throw CloudMemoError.unavailable }
        let file = url.appendingPathComponent(name)
        if let current = try currentText(of: file), Self.digest(of: current) == written[name] {
            try FileManager.default.removeItem(at: file)
        }
        written[name] = nil
    }

    private func currentText(of file: URL) throws -> String? {
        // macOS 13 では，未ダウンロードのファイルが「.名前.icloud」に置き換わる．
        let placeholder = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).icloud")
        if FileManager.default.fileExists(atPath: placeholder.path) {
            try FileManager.default.startDownloadingUbiquitousItem(at: file)
            throw CloudMemoError.notDownloaded(file.lastPathComponent)
        }
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return String(decoding: try Data(contentsOf: file), as: UTF8.self)
    }

    private func unusedEditedURL(for name: String) -> URL {
        let base = (name as NSString).deletingPathExtension + Self.editedSuffix
        var candidate = url.appendingPathComponent("\(base).md")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url.appendingPathComponent("\(base) \(number).md")
            number += 1
        }
        return candidate
    }
}
