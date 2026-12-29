import Darwin
import Foundation

public enum GitFailure: Error, Equatable, Sendable {
    /// Git で管理していないフォルダ．
    case notRepository
    /// Git がない，時間切れ，権限がないなど．
    case unavailable
}

/// 今いるブランチとコミット．
public struct GitHead: Sendable, Equatable {
    /// 特定のコミットを直接取り出しているときは nil．
    public var branch: String?
    /// 短いコミット ID．最初のコミットの前は nil．
    public var commit: String?

    public init(branch: String?, commit: String?) {
        self.branch = branch
        self.commit = commit
    }
}

/// 作業フォルダの Git の状態を読み取る．リポジトリには何も書き込まない．
public struct GitReader: Sendable {
    public static let defaultTimeout: TimeInterval = 5
    /// 長い一覧で，メモや IPC があふれないようにする行数．
    public static let maxLines = 50

    /// `/usr/bin/git` は，開発ツールがないと導入の画面を出すため使わない．
    private static let candidates = [
        "/opt/homebrew/bin/git",
        "/usr/local/bin/git",
        "/Library/Developer/CommandLineTools/usr/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
    ]

    /// 状態を調べるだけで，リポジトリの設定にあるコマンドを動かしたり，索引を書き換えたりしないようにする．
    private static let safeOptions = [
        "--no-optional-locks",
        "-c", "core.fsmonitor=false",
        "-c", "safe.bareRepository=explicit",
        "-c", "core.quotePath=false",
        "-c", "color.ui=false",
        "-c", "column.ui=never",
    ]

    private let executablePath: String?
    private let environment: [String: String]
    private let timeout: TimeInterval

    public init(
        executablePath: String? = Self.installedPath(),
        extraEnvironment: [String: String] = [:],
        timeout: TimeInterval = Self.defaultTimeout
    ) {
        self.executablePath = executablePath
        self.timeout = timeout
        // Git のフックなどから起動されると，別のリポジトリを指す変数を引き継ぐことがある．
        environment = ProcessInfo.processInfo.environment
            .filter { !$0.key.hasPrefix("GIT_") }
            .merging(["LC_ALL": "C", "GIT_NO_LAZY_FETCH": "1"]) { _, new in new }
            .merging(extraEnvironment) { _, new in new }
    }

    public static func installedPath() -> String? {
        candidates.first(where: FileManager.default.isExecutableFile(atPath:))
    }

    /// 作業フォルダを含むリポジトリの最上位のフォルダ．Git を動かさずに調べる．
    public static func repositoryRoot(of folder: String) -> String? {
        var url = URL(fileURLWithPath: folder, isDirectory: true).standardizedFileURL
        while true {
            var status = stat()
            if lstat(url.appendingPathComponent(".git").path, &status) == 0 { return url.path }
            guard url.path != "/" else { return nil }
            url.deleteLastPathComponent()
        }
    }

    public func head(in folder: String) -> Result<GitHead, GitFailure> {
        run(["symbolic-ref", "--quiet", "--short", "HEAD"], in: folder, allowsNoResult: true).flatMap { branch in
            run(["rev-parse", "--quiet", "--short", "--verify", "HEAD"], in: folder, allowsNoResult: true).flatMap { commit in
                guard branch != nil || commit != nil else { return .failure(.unavailable) }
                return .success(GitHead(branch: branch, commit: commit))
            }
        }
    }

    /// `git status --short` の内容．変更がなければ空．
    public func changedFiles(in folder: String) -> Result<String, GitFailure> {
        run(["status", "--short", "--no-branch", "--ignore-submodules=dirty"], in: folder)
            .map { Self.limited($0 ?? "") }
    }

    /// 最後のコミットからの変更量．変更がなければ空．新しく加えただけのファイルは含まない．
    public func diffStat(in folder: String) -> Result<String, GitFailure> {
        head(in: folder).flatMap { head in
            run(
                ["diff", "--stat=100", "--stat-count=\(Self.maxLines)", "--no-ext-diff", "--no-textconv", "--ignore-submodules=dirty"]
                    + (head.commit == nil ? ["--cached"] : ["HEAD"]) + ["--"],
                in: folder
            ).map { $0 ?? "" }
        }
    }

    /// 利用者の操作を待たずに調べるための状態．Git で管理していないフォルダと，macOS の許可が必要になりうるフォルダでは nil．
    public func state(in folder: String, protected: ProtectedFolders = ProtectedFolders()) -> GitState? {
        // ホームフォルダ自体を Git で管理していると，作業フォルダだけが対象のフォルダの中にあることがある．
        guard !protected.contain(folder), let root = Self.repositoryRoot(of: folder), !protected.contain(root),
              !protected.contain(GitLocation.gitDirectory(of: URL(fileURLWithPath: root, isDirectory: true)).path),
              case .success(let head) = head(in: folder)
        else { return nil }
        return GitState(
            root: root, branch: head.branch, commit: head.commit,
            changedFileCount: protected.areInside(root) ? nil : changedFileCount(in: folder)
        )
    }

    /// 変わったファイルの数．変更を調べると，リポジトリの設定にあるコマンドが動く場合は調べない．
    private func changedFileCount(in folder: String) -> Int? {
        guard case .success(let filters) = run(
            ["config", "--show-scope", "--get-regexp", #"^filter\..*\.(clean|process)$"#], in: folder, allowsNoResult: true
        ) else { return nil }
        // 利用者自身の設定にあるもの（Git LFS など）は，ふだんの `git status` でも動いている．
        let trustedScopes = ["global", "system"]
        let hasOwnFilter = (filters ?? "").split(separator: "\n").contains { line in
            !trustedScopes.contains { line.hasPrefix($0 + "\t") }
        }
        guard !hasOwnFilter, case .success(let files) = run(
            ["status", "--porcelain", "--ignore-submodules=dirty"], in: folder
        ) else { return nil }
        return (files ?? "").split(separator: "\n").count
    }

    /// - Parameter allowsNoResult: 該当するものがないことを表す終了コード 1 を，失敗とみなさない．
    private func run(
        _ arguments: [String], in folder: String, allowsNoResult: Bool = false
    ) -> Result<String?, GitFailure> {
        guard Self.repositoryRoot(of: folder) != nil else { return .failure(.notRepository) }
        guard let executablePath, let output = ProcessRunner.run(
            executablePath: executablePath,
            arguments: Self.safeOptions + ["-C", folder] + arguments,
            environment: environment,
            timeout: timeout
        ) else { return .failure(.unavailable) }
        if allowsNoResult, output.exitCode == 1 { return .success(nil) }
        guard output.succeeded else { return .failure(.unavailable) }
        return .success(String(decoding: output.standardOutput, as: UTF8.self).trimmingCharacters(in: .newlines))
    }

    private static func limited(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > maxLines else { return text }
        let rest = lines.count - maxLines
        return (lines.prefix(maxLines) + [Substring(L10n.tr(ja: "…ほか \(rest) 件", en: "…and \(rest) more"))])
            .joined(separator: "\n")
    }
}
