import Darwin
import Foundation

public enum NoteArchiveError: Error, LocalizedError, Equatable {
    case emptyMemo
    case folderMissing(String)
    case unreadableSettings(String)
    case unsupportedDateFormat(String)
    case unsupportedTemplate(String)
    case outsideVault(String)
    case notAFile(String)
    case writeFailed(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .emptyMemo:
            return L10n.tr(ja: "メモが空です", en: "The memo is empty")
        case .folderMissing(let path):
            return L10n.tr(ja: "追記先のフォルダが見つかりません: \(path)", en: "The note folder was not found: \(path)")
        case .unreadableSettings(let path):
            return L10n.tr(ja: "デイリーノートの設定を読み取れません: \(path)", en: "The daily note settings could not be read: \(path)")
        case .unsupportedDateFormat(let format):
            return L10n.tr(
                ja: "デイリーノートの日付形式に対応していません: \(format)",
                en: "This daily note date format is not supported: \(format)"
            )
        case .unsupportedTemplate(let name):
            return L10n.tr(
                ja: "デイリーノートのテンプレート「\(name)」を適用できません．Obsidian で今日のノートを開いてから，もう一度実行してください",
                en: "The daily note template \"\(name)\" cannot be applied. Open today's note in Obsidian, then try again"
            )
        case .outsideVault(let path):
            return L10n.tr(ja: "デイリーノートの場所が Vault の外を指しています: \(path)", en: "The daily note is outside the vault: \(path)")
        case .notAFile(let path):
            return L10n.tr(ja: "追記先が通常のファイルではありません: \(path)", en: "The note is not a regular file: \(path)")
        case .writeFailed(let path, let code):
            let reason = String(cString: strerror(code))
            return L10n.tr(ja: "ノートに追記できませんでした: \(path)（\(reason)）", en: "Could not write the note: \(path) (\(reason))")
        }
    }
}

/// Obsidian（moment.js）の日付形式のうち，表示言語に左右されないものを文字列にする．
/// 曜日や月の名前は Obsidian の表示言語で変わり，別のノートを作るおそれがあるため受け付けない．
public enum MomentDateFormat {
    private static let tokens = [
        "YYYY", "GGGG", "DDDD", "YY", "MM", "DD", "WW", "HH", "mm", "ss", "M", "D", "W", "H",
    ]

    public static func string(from date: Date, format: String, timeZone: TimeZone = .current) throws -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = timeZone
        let parts = gregorian.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let week = iso.dateComponents([.weekOfYear, .yearForWeekOfYear], from: date)
        let dayOfYear = gregorian.ordinality(of: .day, in: .year, for: date) ?? 1

        var result = ""
        var rest = Substring(format)
        while let first = rest.first {
            // [ ] で囲んだ部分は，そのままの文字として扱う．
            if first == "[", let end = rest.firstIndex(of: "]") {
                result += rest[rest.index(after: rest.startIndex)..<end]
                rest = rest[rest.index(after: end)...]
                continue
            }
            guard first.isASCII, first.isLetter else {
                result.append(first)
                rest = rest.dropFirst()
                continue
            }
            let run = rest.prefix { $0 == first }
            guard let token = tokens.first(where: { run == $0 }) else {
                throw NoteArchiveError.unsupportedDateFormat(format)
            }
            rest = rest.dropFirst(run.count)
            switch token {
            case "YYYY": result += pad(parts.year, 4)
            case "YY": result += pad((parts.year ?? 0) % 100, 2)
            case "GGGG": result += pad(week.yearForWeekOfYear, 4)
            case "MM": result += pad(parts.month, 2)
            case "M": result += pad(parts.month, 1)
            case "DDDD": result += pad(dayOfYear, 3)
            case "DD": result += pad(parts.day, 2)
            case "D": result += pad(parts.day, 1)
            case "WW": result += pad(week.weekOfYear, 2)
            case "W": result += pad(week.weekOfYear, 1)
            case "HH": result += pad(parts.hour, 2)
            case "H": result += pad(parts.hour, 1)
            case "mm": result += pad(parts.minute, 2)
            default: result += pad(parts.second, 2)
            }
        }
        return result
    }

    private static func pad(_ value: Int?, _ width: Int) -> String {
        let digits = String(value ?? 0)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}

/// 終わったメモを Markdown のノートへ追記する．
/// 追記先が Obsidian の Vault ならデイリーノート，それ以外なら日付ごとのファイルを使う．
public struct NoteArchive: Sendable {
    private struct DailyNoteSettings: Decodable {
        var folder: String?
        var format: String?
        var template: String?
    }

    private static let defaultFormat = "YYYY-MM-DD"
    private static let timeFormat = "HH:mm"
    private static let settingsPath = ".obsidian/daily-notes.json"
    private static let noteMode: mode_t = 0o600

    public let folder: URL
    private let timeZone: TimeZone

    public init(folder: URL, timeZone: TimeZone = .current) {
        self.folder = folder
        self.timeZone = timeZone
    }

    public var isObsidianVault: Bool {
        Self.isDirectory(folder.appendingPathComponent(".obsidian"))
    }

    /// 追記に成功した場合だけ戻る．失敗した場合，ノートは元のまま残る．
    @discardableResult
    public func append(_ session: MemoSession, now: Date = Date()) throws -> URL {
        guard session.hasText else { throw NoteArchiveError.emptyMemo }
        // 外付けディスクの取り外しなどで消えたフォルダを，別の場所として作り直さない．
        guard Self.isDirectory(folder) else { throw NoteArchiveError.folderMissing(folder.path) }

        let settings = isObsidianVault ? try dailyNoteSettings() : DailyNoteSettings()
        let note = try noteURL(settings: settings, now: now)
        let entry = try Self.entry(for: session, time: MomentDateFormat.string(
            from: now, format: Self.timeFormat, timeZone: timeZone
        ))
        let isNew = !FileManager.default.fileExists(atPath: note.path)
        let initialText = isNew ? try templateText(settings: settings, note: note, now: now) : ""
        try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.appendText(entry, initialText: initialText, isNew: isNew, to: note)
        return note
    }

    static func entry(for session: MemoSession, time: String) -> String {
        let label = session.label.split(whereSeparator: \.isNewline).joined(separator: " ")
        let pages = session.pages.enumerated().filter { !$0.element.text.allSatisfy(\.isWhitespace) }
        let body = pages.map { index, page in
            let text = page.text.trimmingCharacters(in: .newlines)
            return pages.count > 1 ? "### Page \(index + 1)\n\n\(text)" : text
        }
        return "## QuickMemo: \(label) (\(time))\n\n" + body.joined(separator: "\n\n") + "\n"
    }

    /// 設定ファイルがなければ Obsidian の初期値を使う．読み取れない場合は，別のノートに書かないよう中止する．
    private func dailyNoteSettings() throws -> DailyNoteSettings {
        let url = folder.appendingPathComponent(Self.settingsPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return DailyNoteSettings() }
        do {
            return try JSONDecoder().decode(DailyNoteSettings.self, from: Data(contentsOf: url))
        } catch {
            throw NoteArchiveError.unreadableSettings(url.path)
        }
    }

    private func noteURL(settings: DailyNoteSettings, now: Date) throws -> URL {
        let format = settings.format.flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultFormat
        let name = try MomentDateFormat.string(from: now, format: format, timeZone: timeZone)
        return try vaultFile([settings.folder ?? "", name + ".md"])
    }

    /// 設定に `..` が含まれていても，Vault の外は読み書きしない．
    private func vaultFile(_ components: [String]) throws -> URL {
        let url = components.filter { !$0.isEmpty }.reduce(folder) { $0.appendingPathComponent($1) }.standardizedFileURL
        guard url.path.hasPrefix(folder.standardizedFileURL.path + "/") else {
            throw NoteArchiveError.outsideVault(url.path)
        }
        return url
    }

    /// Obsidian は既存のノートにテンプレートを適用しないため，新しく作るときはここで適用する．
    private func templateText(settings: DailyNoteSettings, note: URL, now: Date) throws -> String {
        guard let name = settings.template, !name.isEmpty else { return "" }
        // テンプレートが見つからない場合は，Obsidian と同じく空のノートから始める．
        let template = try vaultFile([name.hasSuffix(".md") ? name : name + ".md"])
        guard FileManager.default.fileExists(atPath: template.path) else { return "" }
        guard var text = try? String(contentsOf: template, encoding: .utf8), !text.contains("<%") else {
            throw NoteArchiveError.unsupportedTemplate(name)
        }

        var result = ""
        while let start = text.range(of: "{{"), let end = text.range(of: "}}", range: start.upperBound..<text.endIndex) {
            result += text[..<start.lowerBound]
            let parts = text[start.upperBound..<end.lowerBound].split(separator: ":", maxSplits: 1)
            let key = parts.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            let format = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : nil
            do {
                switch key {
                case "title":
                    result += note.deletingPathExtension().lastPathComponent
                case "date":
                    result += try MomentDateFormat.string(
                        from: now, format: format ?? Self.defaultFormat, timeZone: timeZone
                    )
                case "time":
                    result += try MomentDateFormat.string(
                        from: now, format: format ?? Self.timeFormat, timeZone: timeZone
                    )
                default:
                    throw NoteArchiveError.unsupportedTemplate(name)
                }
            } catch {
                throw NoteArchiveError.unsupportedTemplate(name)
            }
            text = String(text[end.upperBound...])
        }
        return result + text
    }

    /// Obsidian が同じノートを開いていても内容を置き換えないよう，末尾への追記だけを行う．
    private static func appendText(_ entry: String, initialText: String, isNew: Bool, to url: URL) throws {
        // FIFO などが置かれていても，開く時点で止まらないようにする．
        // 新しく作る場合は，直前に Obsidian が作ったノートへテンプレートを重ねないよう O_EXCL で確かめる．
        let creation = isNew ? O_CREAT | O_EXCL : 0
        let descriptor = open(url.path, O_RDWR | O_APPEND | O_CLOEXEC | O_NONBLOCK | creation, noteMode)
        guard descriptor >= 0 else { throw NoteArchiveError.writeFailed(url.path, errno) }
        defer { close(descriptor) }

        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw NoteArchiveError.writeFailed(url.path, errno) }
        guard status.st_mode & S_IFMT == S_IFREG else { throw NoteArchiveError.notAFile(url.path) }

        let originalSize = status.st_size
        /// 途中まで書けた分を取り消し，次に追記したときの重複を防ぐ．
        func revert() {
            ftruncate(descriptor, originalSize)
            if isNew {
                unlink(url.path)
            }
        }
        let data = Data((initialText + separator(descriptor, size: originalSize, initialText: initialText) + entry).utf8)
        var offset = 0
        while offset < data.count {
            let written = data.withUnsafeBytes { write(descriptor, $0.baseAddress! + offset, data.count - offset) }
            if written < 0 && errno == EINTR { continue }
            guard written > 0 else {
                let code = errno
                revert()
                throw NoteArchiveError.writeFailed(url.path, code)
            }
            offset += written
        }
        guard fsync(descriptor) == 0 else {
            let code = errno
            revert()
            throw NoteArchiveError.writeFailed(url.path, code)
        }
    }

    /// 見出しの前に空行が 1 行入るように，直前の内容に合わせた改行を返す．
    private static func separator(_ descriptor: Int32, size: off_t, initialText: String) -> String {
        var tail = Array(initialText.utf8.suffix(2))
        if size > 0 {
            tail = [UInt8](repeating: 0, count: Int(min(size, 2)))
            _ = pread(descriptor, &tail, tail.count, size - off_t(tail.count))
        }
        let newline = UInt8(ascii: "\n")
        if tail.isEmpty || tail == [newline, newline] { return "" }
        return tail.last == newline ? "\n" : "\n\n"
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

/// 開いているタブの一覧を定期的に受け取り，閉じられたタブを見つける．
public struct ClosedTabDetector: Sendable {
    /// タブの移動中などに一時的に消えただけのタブを，閉じたとみなさないための回数．
    private static let requiredMisses = 2

    /// 一度でも一覧で見つけたタブと，その後に続けて見つからなかった回数．
    private var misses: [String: Int] = [:]

    public init() {}

    /// 一覧に一度も現れていないタブは，ID の形式が違うだけの可能性があるため閉じたとみなさない．
    public mutating func closedTabs(among candidates: Set<String>, open: Set<String>) -> [String] {
        var closed: [String] = []
        for contextID in candidates {
            if open.contains(contextID) {
                misses[contextID] = 0
            } else if let count = misses[contextID] {
                misses[contextID] = count + 1
                if count + 1 >= Self.requiredMisses {
                    closed.append(contextID)
                }
            }
        }
        return closed.sorted()
    }

    public mutating func forget(_ contextID: String) {
        misses[contextID] = nil
    }
}
