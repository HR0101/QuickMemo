import Darwin
import Foundation

/// ファイルやフォルダを，AI CLI が読める文字で表す．
public enum FileReference {
    /// 作業フォルダの中なら `@相対パス`，外ならシェルで使える絶対パス．
    public static func text(for path: String, in folder: String?) -> String {
        folder.flatMap { mention(of: path, in: $0) } ?? shellEscaped(path)
    }

    /// 貼り付けた文字が，作業フォルダの中にあるファイルのパスだけなら，`@相対パス` を返す．
    public static func mention(forPastedPath pasted: String, in folder: String) -> String? {
        var path = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        // Finder の「パス名をコピー」は，空白を含むパスを引用符で囲む．
        if path.count > 1, path.hasPrefix("'"), path.hasSuffix("'") {
            path = String(path.dropFirst().dropLast())
        }
        guard path.hasPrefix("/"), !path.contains(where: \.isNewline) else { return nil }
        var status = stat()
        guard lstat(path, &status) == 0 else { return nil }
        return mention(of: path, in: folder)
    }

    /// 前後の文字とつながって別のパスにならないように，空白を補う．
    public static func insertion(of references: [String], in text: String, at range: NSRange) -> String {
        let source = text as NSString
        func isSeparated(_ index: Int) -> Bool {
            guard index >= 0, index < source.length else { return false }
            return Unicode.Scalar(source.character(at: index)).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
        }
        let leading = range.location == 0 || isSeparated(range.location - 1) ? "" : " "
        return leading + references.joined(separator: " ") + (isSeparated(NSMaxRange(range)) ? "" : " ")
    }

    private static func mention(of path: String, in folder: String) -> String? {
        guard var relative = relativePath(of: path, in: folder) else { return nil }
        // この書き方では，引用符や改行を含む名前を表せない．
        guard !relative.contains("\""), !hasControlCharacter(relative) else { return nil }
        if isDirectory(path), !relative.hasSuffix("/") {
            relative += "/"
        }
        return relative.contains(where: \.isWhitespace) ? "@\"\(relative)\"" : "@\(relative)"
    }

    /// `/tmp` と `/private/tmp` のような違いをそろえて比べる．フォルダの中に置かれたリンクは，リンク先が外でも中とみなす．
    static func relativePath(of path: String, in folder: String) -> String? {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard let base = realPath(folder), let parent = realPath(url.deletingLastPathComponent().path) else { return nil }
        if realPath(path) == base { return "./" }
        let baseParts = base.split(separator: "/")
        let parts = parent.split(separator: "/") + [Substring(url.lastPathComponent)]
        guard parts.count > baseParts.count, parts.prefix(baseParts.count).elementsEqual(baseParts) else { return nil }
        return parts.dropFirst(baseParts.count).joined(separator: "/")
    }

    /// ターミナルにファイルをドロップしたときと同じ書き方にする．
    static func shellEscaped(_ path: String) -> String {
        guard !hasControlCharacter(path) else {
            let escaped = path.unicodeScalars.map { scalar -> String in
                switch scalar {
                case "\\", "'": return "\\\(scalar)"
                case _ where CharacterSet.controlCharacters.contains(scalar): return String(format: "\\x%02x", scalar.value)
                default: return String(scalar)
                }
            }
            return "$'\(escaped.joined())'"
        }
        return path.map { character in
            let isPlain = !character.isASCII || character.isLetter || character.isNumber || plainSymbols.contains(character)
            return isPlain ? String(character) : "\\\(character)"
        }.joined()
    }

    private static let plainSymbols = Set("/._-+,:@%=")

    private static func hasControlCharacter(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    private static func isDirectory(_ path: String) -> Bool {
        var status = stat()
        return stat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

/// メモに貼り付けた画像の置き場所．AI がパスから読めるように，一時フォルダに PNG で置く．
public struct PastedImageStore: Sendable {
    /// 残しておく期間（秒）．
    public static let lifetime: TimeInterval = 7 * 86_400
    private static let namePrefix = "image-"
    /// 画面のサムネールをドラッグしたときなど，すぐに消されるファイルが置かれるフォルダ．
    private static let shortLivedFolder = "TemporaryItems"

    public let directory: URL

    public init(
        directory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("QuickMemo", isDirectory: true)
    ) {
        self.directory = directory
    }

    public func save(_ data: Data, fileExtension: String = "png", now: Date = Date()) throws -> URL {
        try PrivateFile.ensureDirectory(directory)
        removeExpired(now: now)
        let url = unusedURL(fileExtension: fileExtension, now: now)
        try PrivateFile.write(data, to: url)
        return url
    }

    /// すぐに消されるファイルなら複製し，その場所を返す．
    public func keepingShortLivedFile(_ url: URL, now: Date = Date()) throws -> URL {
        guard url.deletingLastPathComponent().pathComponents.contains(Self.shortLivedFolder) else { return url }
        return try save(Data(contentsOf: url), fileExtension: url.pathExtension, now: now)
    }

    public func removeExpired(now: Date = Date()) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        for file in files where file.lastPathComponent.hasPrefix(Self.namePrefix) {
            let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modified, now.timeIntervalSince(modified) > Self.lifetime {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func unusedURL(fileExtension: String, now: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = Self.namePrefix + formatter.string(from: now)
        var number = 1
        while true {
            let url = directory.appendingPathComponent(number == 1 ? name : "\(name)-\(number)")
                .appendingPathExtension(fileExtension)
            guard FileManager.default.fileExists(atPath: url.path) else { return url }
            number += 1
        }
    }
}
