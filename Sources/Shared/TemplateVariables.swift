import Foundation

/// テンプレートを挿入するときに，その場の情報へ置き換える変数．
public enum TemplateVariable: String, CaseIterable, Sendable {
    case cwd
    case branch
    case gitStatus = "git_status"
    case gitDiffStat = "git_diff_stat"
    case clipboard
    case date
    case time

    /// 外部のコマンドを使うため，時間がかかることがあるか．
    public var usesGit: Bool {
        switch self {
        case .branch, .gitStatus, .gitDiffStat: return true
        case .cwd, .clipboard, .date, .time: return false
        }
    }
}

public struct ExpandedTemplate: Sendable, Equatable {
    public var text: String
    /// カーソルを置く位置．文章の先頭からの UTF-16 の長さで表す．
    public var cursorOffset: Int?

    public init(text: String, cursorOffset: Int? = nil) {
        self.text = text
        self.cursorOffset = cursorOffset
    }
}

/// 変数を含むテンプレート．
public struct PromptTemplate: Sendable, Equatable {
    private static let pattern = #"\{\{[ \t]*([a-z_]+)[ \t]*\}\}|\$CURSOR(?![A-Za-z0-9_])"#
    private static let cursorName = "cursor"

    public let text: String

    public init(_ text: String) {
        self.text = text
    }

    /// 使われている変数．
    public var variables: Set<TemplateVariable> {
        let source = text as NSString
        return Set(matches().compactMap { name(of: $0, in: source).flatMap(TemplateVariable.init(rawValue:)) })
    }

    /// 変数を置き換える．値に `{{…}}` が含まれていても，もう一度は置き換えない．知らない名前はそのまま残す．
    /// カーソルの位置が複数あれば最初のものを使い，残りは取り除く．
    public func expanded(_ value: (TemplateVariable) -> String) -> ExpandedTemplate {
        let source = text as NSString
        var values: [TemplateVariable: String] = [:]
        var result = ""
        var cursorOffset: Int?
        var position = 0
        for match in matches() {
            let name = name(of: match, in: source)
            let variable = name.flatMap(TemplateVariable.init(rawValue:))
            guard variable != nil || name == nil || name == Self.cursorName else { continue }
            result += source.substring(with: NSRange(location: position, length: match.range.location - position))
            position = NSMaxRange(match.range)
            if let variable {
                let text = values[variable] ?? value(variable)
                values[variable] = text
                result += text
            } else if cursorOffset == nil {
                cursorOffset = result.utf16.count
            }
        }
        return ExpandedTemplate(text: result + source.substring(from: position), cursorOffset: cursorOffset)
    }

    private func matches() -> [NSTextCheckingResult] {
        let expression = try? NSRegularExpression(pattern: Self.pattern)
        return expression?.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) ?? []
    }

    /// `$CURSOR` では nil．
    private func name(of match: NSTextCheckingResult, in source: NSString) -> String? {
        let range = match.range(at: 1)
        return range.location == NSNotFound ? nil : source.substring(with: range)
    }
}

/// 変数に入れる値．Git は，必要になったときだけ動かす．
public struct TemplateValues: Sendable {
    /// 貼り付けた文章でメモが使いにくくならないようにする長さ．
    private static let maxClipboardLength = 20_000

    private let folder: String?
    private let clipboard: String?
    private let now: Date
    private let git: GitReader

    /// - Parameter folder: タブの作業フォルダ．分からなければ nil．
    public init(folder: String?, clipboard: String?, now: Date = Date(), git: GitReader = GitReader()) {
        self.folder = folder
        self.clipboard = clipboard
        self.now = now
        self.git = git
    }

    public func text(for variable: TemplateVariable) -> String {
        switch variable {
        case .cwd: return folder ?? Self.unknownFolder
        case .branch: return gitText { git.head(in: $0).map(Self.describe) }
        case .gitStatus: return gitText(git.changedFiles(in:))
        case .gitDiffStat: return gitText(git.diffStat(in:))
        case .clipboard: return clipboardText
        case .date: return formatted("yyyy-MM-dd")
        case .time: return formatted("HH:mm")
        }
    }

    private static var unknownFolder: String { L10n.tr(ja: "（作業フォルダ不明）", en: "(unknown folder)") }

    private func gitText(_ read: (String) -> Result<String, GitFailure>) -> String {
        guard let folder else { return Self.unknownFolder }
        switch read(folder) {
        case .success(let text) where text.isEmpty: return L10n.tr(ja: "（変更なし）", en: "(no changes)")
        case .success(let text): return text
        case .failure(.notRepository): return L10n.tr(ja: "（Git 管理外）", en: "(not a Git repository)")
        case .failure(.unavailable): return L10n.tr(ja: "（Git の状態を取得できませんでした）", en: "(Git status unavailable)")
        }
    }

    private static func describe(_ head: GitHead) -> String {
        head.branch ?? L10n.tr(ja: "\(head.commit ?? "")（ブランチなし）", en: "\(head.commit ?? "") (no branch)")
    }

    private var clipboardText: String {
        guard let clipboard, !clipboard.isEmpty else {
            return L10n.tr(ja: "（クリップボードに文字がありません）", en: "(no text on the clipboard)")
        }
        guard clipboard.count > Self.maxClipboardLength else { return clipboard }
        return clipboard.prefix(Self.maxClipboardLength) + L10n.tr(ja: "\n…（長いため，以降を省略）", en: "\n…(truncated)")
    }

    private func formatted(_ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: now)
    }
}
