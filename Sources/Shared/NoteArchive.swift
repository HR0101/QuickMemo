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

/// 追記するノートの選び方．
public enum NoteDestination: String, CaseIterable, Sendable {
    /// 日付ごとのノート．
    case daily
    /// リポジトリごとのノート．
    case repository
    /// `git worktree` で増やした作業コピーごとのノート．
    case worktree

    public var displayName: String {
        switch self {
        case .daily: return L10n.tr(ja: "日付ごと", en: "One per Day")
        case .repository: return L10n.tr(ja: "リポジトリごと", en: "One per Repository")
        case .worktree: return L10n.tr(ja: "worktree ごと", en: "One per Worktree")
        }
    }
}

/// 終わったメモを Markdown のノートへ追記する．
/// 日付ごとのノートでは，追記先が Obsidian の Vault ならデイリーノートを使う．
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
    /// リポジトリごとのノートを置くフォルダ．
    private static let projectFolder = "QuickMemo"
    /// 制約と却下案のノートの名前に付ける．
    private static let decisionSuffix = " - Decisions"
    private static let tagName = "quickmemo"
    private static let maxNameLength = 80

    public let folder: URL
    private let destination: NoteDestination
    private let addsMetadata: Bool
    private let timeZone: TimeZone

    /// - Parameter addsMetadata: リポジトリとブランチの名前，タグを書き加える．
    public init(
        folder: URL, destination: NoteDestination = .daily, addsMetadata: Bool = false, timeZone: TimeZone = .current
    ) {
        self.folder = folder
        self.destination = destination
        self.addsMetadata = addsMetadata
        self.timeZone = timeZone
    }

    public var isObsidianVault: Bool {
        Self.isVault(folder)
    }

    /// 今，追記するとしたら使うノート．まだないこともある．
    public func note(at location: GitLocation?, now: Date = Date()) throws -> URL {
        if let name = projectNoteName(at: location) {
            return try vaultFile([Self.projectFolder, name + ".md"])
        }
        return try dailyNoteURL(settings: dailyNoteSettings(), now: now)
    }

    /// ノートを開く URL．Vault の中なら Obsidian の，それ以外ならファイルの URL．
    public static func link(to note: URL) -> URL {
        var parent = note.deletingLastPathComponent().standardizedFileURL
        while !isVault(parent) {
            guard parent.path != "/" else { return note }
            parent.deleteLastPathComponent()
        }
        // パスの区切りも含めて変換する決まりになっている．
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let path = note.path.addingPercentEncoding(withAllowedCharacters: unreserved)
        return path.flatMap { URL(string: "obsidian://open?path=\($0)") } ?? note
    }

    /// 追記に成功した場合だけ戻る．失敗した場合，ノートは元のまま残る．
    /// - Parameter location: メモのタブで作業しているリポジトリ．なければ，日付ごとのノートに追記する．
    @discardableResult
    public func append(_ session: MemoSession, at location: GitLocation? = nil, now: Date = Date()) throws -> URL {
        guard session.hasText else { throw NoteArchiveError.emptyMemo }
        // 外付けディスクの取り外しなどで消えたフォルダを，別の場所として作り直さない．
        guard Self.isDirectory(folder) else { throw NoteArchiveError.folderMissing(folder.path) }

        let note = try note(at: location, now: now)
        let isProjectNote = projectNoteName(at: location) != nil
        // 日付ごとのノートでは，日付は名前から分かる．
        let format = isProjectNote ? "\(Self.defaultFormat) \(Self.timeFormat)" : Self.timeFormat
        let entry = try Self.entry(
            for: session,
            time: MomentDateFormat.string(from: now, format: format, timeZone: timeZone),
            metadata: addsMetadata ? Self.metadataLine(location) : nil
        )
        let isNew = !FileManager.default.fileExists(atPath: note.path)
        var initialText = ""
        if isNew {
            initialText = isProjectNote
                ? try frontmatter(location, now: now)
                : try templateText(settings: dailyNoteSettings(), note: note, now: now)
        }
        try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.appendText(entry, initialText: initialText, isNew: isNew, to: note)
        return note
    }

    /// 制約と却下案を，メモとは別の，リポジトリごとのノートに書き加える．
    /// - Returns: 書き加えた数．すでにノートに書かれているものは，重ねて書かない．
    public func appendDecisions(_ decisions: [Decision], at location: GitLocation, now: Date = Date()) throws -> Int {
        guard Self.isDirectory(folder) else { throw NoteArchiveError.folderMissing(folder.path) }
        let note = try vaultFile([Self.projectFolder, Self.fileName(location.repositoryName) + Self.decisionSuffix + ".md"])
        let isNew = !FileManager.default.fileExists(atPath: note.path)
        let written = isNew ? [] : Set(try String(contentsOf: note, encoding: .utf8).components(separatedBy: .newlines))
        let lines = try decisions.sorted { $0.createdAt < $1.createdAt }.map { decision in
            let date = try MomentDateFormat.string(from: decision.createdAt, format: Self.defaultFormat, timeZone: timeZone)
            return "- **\(decision.kind.tag)** (\(date)): \(decision.text)"
        }.filter { !written.contains($0) }
        guard !lines.isEmpty else { return 0 }
        let time = try MomentDateFormat.string(
            from: now, format: "\(Self.defaultFormat) \(Self.timeFormat)", timeZone: timeZone
        )
        try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.appendText(
            "## \(time)\n\n" + lines.joined(separator: "\n") + "\n",
            initialText: isNew ? frontmatter(location, now: now) : "", isNew: isNew, to: note
        )
        return lines.count
    }

    static func entry(for session: MemoSession, time: String, metadata: String? = nil) -> String {
        let label = session.displayName.split(whereSeparator: \.isNewline).joined(separator: " ")
        let pages = session.pages.enumerated().filter { !$0.element.text.allSatisfy(\.isWhitespace) }
        let body = pages.map { index, page in
            let text = page.text.trimmingCharacters(in: .newlines)
            return pages.count > 1 ? "### Page \(index + 1)\n\n\(text)" : text
        }
        let heading = "## QuickMemo: \(label) (\(time))"
        return ([heading, metadata].compactMap { $0 } + body).joined(separator: "\n\n") + "\n"
    }

    // MARK: - リポジトリごとのノート

    /// 日付ごとのノートを使うときは nil．
    private func projectNoteName(at location: GitLocation?) -> String? {
        guard destination != .daily, let location else { return nil }
        let names = [location.repositoryName, destination == .worktree ? location.worktreeName : nil]
        return Self.fileName(names.compactMap { $0 }.joined(separator: " - "))
    }

    /// ファイル名と Obsidian のリンクの両方で使える文字だけにする．
    private static func fileName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|#^[]").union(.controlCharacters)
        let safe = String(name.unicodeScalars.map { forbidden.contains($0) ? "-" : Character($0) })
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return safe.isEmpty ? "repository" : String(safe.prefix(maxNameLength))
    }

    /// 新しいノートの先頭に置く，Obsidian のプロパティ．既存のノートは書き換えない．
    private func frontmatter(_ location: GitLocation?, now: Date) throws -> String {
        guard addsMetadata, let location else { return "" }
        let created = try MomentDateFormat.string(from: now, format: Self.defaultFormat, timeZone: timeZone)
        let worktree = destination == .worktree ? location.worktreeName : nil
        let lines = [
            "---",
            "repository: \(Self.yamlString(location.repositoryName))",
            worktree.map { "worktree: \(Self.yamlString($0))" },
            "created: \(created)",
            "tags:",
            "  - \(Self.yamlString(Self.tag(location)))",
            "---",
        ]
        return lines.compactMap { $0 }.joined(separator: "\n") + "\n"
    }

    /// 例: `#quickmemo/api · feat/login`（ブランチ名はコードとして書く）．
    private static func metadataLine(_ location: GitLocation?) -> String {
        let branch = location?.branch.map { "`\($0.replacingOccurrences(of: "`", with: "'"))`" }
        return ["#" + tag(location), branch].compactMap { $0 }.joined(separator: " · ")
    }

    /// Obsidian のタグに使えない文字は `-` にする．
    private static func tag(_ location: GitLocation?) -> String {
        guard let name = location?.repositoryName else { return tagName }
        let allowed = CharacterSet.letters.union(.decimalDigits).union(.nonBaseCharacters).union(CharacterSet(charactersIn: "_-"))
        return tagName + "/" + String(name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
    }

    /// 名前に記号が含まれていても，別の値として読まれないようにする．
    private static func yamlString(_ text: String) -> String {
        let escaped = text.unicodeScalars.map { scalar -> String in
            switch scalar {
            case "\\", "\"": return "\\\(scalar)"
            case _ where CharacterSet.controlCharacters.contains(scalar): return " "
            default: return String(scalar)
            }
        }
        return "\"\(escaped.joined())\""
    }

    // MARK: - 日付ごとのノート

    /// 設定ファイルがなければ Obsidian の初期値を使う．読み取れない場合は，別のノートに書かないよう中止する．
    private func dailyNoteSettings() throws -> DailyNoteSettings {
        guard isObsidianVault else { return DailyNoteSettings() }
        let url = folder.appendingPathComponent(Self.settingsPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return DailyNoteSettings() }
        do {
            return try JSONDecoder().decode(DailyNoteSettings.self, from: Data(contentsOf: url))
        } catch {
            throw NoteArchiveError.unreadableSettings(url.path)
        }
    }

    private func dailyNoteURL(settings: DailyNoteSettings, now: Date) throws -> URL {
        let format = settings.format.flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultFormat
        let name = try MomentDateFormat.string(from: now, format: format, timeZone: timeZone)
        return try vaultFile([settings.folder ?? "", name + ".md"])
    }

    /// 設定に `..` が含まれていても，Vault の外は読み書きしない．
    private func vaultFile(_ components: [String]) throws -> URL {
        let path = components.filter { !$0.isEmpty }.joined(separator: "/")
        let url = folder.appendingPathComponent(path)
        // パスを正規化すると /private の有無などが変わることがあるため，文字列の前方一致では比べない．
        guard !path.split(separator: "/").contains("..") else {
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

    private static func isVault(_ url: URL) -> Bool {
        isDirectory(url.appendingPathComponent(".obsidian"))
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
