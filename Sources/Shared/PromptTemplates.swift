import Foundation

public enum PromptTemplateError: Error, LocalizedError, Equatable {
    case invalidName(String)
    case notFound(String)
    case alreadyExists(String)
    case empty

    public var errorDescription: String? {
        switch self {
        case .invalidName(let name):
            return L10n.tr(ja: "テンプレート名に使えません: '\(name)'", en: "Invalid template name: '\(name)'")
        case .notFound(let name):
            return L10n.tr(ja: "テンプレートが見つかりません: \(name)", en: "Template not found: \(name)")
        case .alreadyExists(let name):
            return L10n.tr(
                ja: "テンプレートは既にあります: \(name)（上書きするには -r を付けてください）",
                en: "Template already exists: \(name) (add -r to overwrite)"
            )
        case .empty:
            return L10n.tr(ja: "メモが空のため保存できません", en: "The memo is empty, so there is nothing to save")
        }
    }
}

/// 再利用するプロンプト．1 件を 1 つの Markdown ファイルとして置き，好みのエディタでも編集できるようにする．
public struct PromptTemplateStore: Sendable {
    private static let fileExtension = "md"
    private static let maxNameLength = 64

    public let directory: URL

    public init(directory: URL = QuickMemoPaths.dataDirectory().appendingPathComponent("Templates", isDirectory: true)) {
        self.directory = directory
    }

    public func names() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        return files
            .filter { $0.pathExtension == Self.fileExtension }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func text(named name: String) throws -> String {
        let url = try fileURL(for: name)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw PromptTemplateError.notFound(name)
        }
        return text
    }

    public func save(_ text: String, named name: String, overwrite: Bool) throws {
        let url = try fileURL(for: name)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PromptTemplateError.empty
        }
        if !overwrite, FileManager.default.fileExists(atPath: url.path) {
            throw PromptTemplateError.alreadyExists(name)
        }
        try PrivateFile.ensureDirectory(directory)
        try PrivateFile.write(Data(text.utf8), to: url)
    }

    public func delete(named name: String) throws {
        let url = try fileURL(for: name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PromptTemplateError.notFound(name)
        }
        try FileManager.default.removeItem(at: url)
    }

    /// 名前をそのままファイル名に使うため，フォルダの外を指す名前や隠しファイルになる名前は拒否する．
    private func fileURL(for name: String) throws -> URL {
        let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        guard !name.isEmpty,
              name.count <= Self.maxNameLength,
              !name.hasPrefix("."),
              name == name.trimmingCharacters(in: .whitespaces),
              name.rangeOfCharacter(from: forbidden) == nil
        else {
            throw PromptTemplateError.invalidName(name)
        }
        return directory.appendingPathComponent(name).appendingPathExtension(Self.fileExtension)
    }
}
