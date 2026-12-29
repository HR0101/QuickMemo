import Foundation

/// フォルダがどのリポジトリのどの作業コピーにあるか．Git を動かさず，`.git` の内容から調べる．
public struct GitLocation: Sendable, Equatable {
    /// 作業コピーの最上位のフォルダ．
    public let root: String
    /// 作業コピーを増やしても変わらない，リポジトリの名前．
    public let repositoryName: String
    /// `git worktree` で増やした作業コピーのフォルダ名．元の作業コピーでは nil．
    public let worktreeName: String?
    /// 特定のコミットを直接取り出しているときと，読み取れないときは nil．
    public let branch: String?

    private static let branchPrefix = "ref: refs/heads/"
    /// 新しい保存形式（reftable）で，HEAD に置かれる仮の名前．
    private static let placeholderBranch = ".invalid"

    public init(root: String, repositoryName: String, worktreeName: String? = nil, branch: String? = nil) {
        self.root = root
        self.repositoryName = repositoryName
        self.worktreeName = worktreeName
        self.branch = branch
    }

    /// Git で管理していないフォルダでは nil．
    public init?(folder: String) {
        guard let root = GitReader.repositoryRoot(of: folder) else { return nil }
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        let gitDirectory = Self.gitDirectory(of: rootURL)
        self.root = root
        branch = Self.branch(in: gitDirectory)
        // `commondir` は，増やした作業コピーだけにある．
        if let common = Self.firstLine(of: gitDirectory.appendingPathComponent("commondir")) {
            repositoryName = Self.repositoryName(ofGitDirectory: Self.resolve(common, from: gitDirectory))
            worktreeName = rootURL.lastPathComponent
        } else {
            repositoryName = rootURL.lastPathComponent
            worktreeName = nil
        }
    }

    /// 作業コピーを増やしても変わらない，Git のデータの場所．同じ名前のリポジトリを区別するために使う．
    public var commonDirectory: String {
        let gitDirectory = Self.gitDirectory(of: URL(fileURLWithPath: root, isDirectory: true))
        let common = Self.firstLine(of: gitDirectory.appendingPathComponent("commondir"))
            .map { Self.resolve($0, from: gitDirectory) }
        return (common ?? gitDirectory).resolvingSymlinksInPath().path
    }

    /// 増やした作業コピーとサブモジュールの `.git` は，本体の場所を書いたファイル．
    static func gitDirectory(of root: URL) -> URL {
        let url = root.appendingPathComponent(".git")
        let prefix = "gitdir: "
        guard let line = firstLine(of: url), line.hasPrefix(prefix) else { return url }
        return resolve(String(line.dropFirst(prefix.count)), from: root)
    }

    /// `/src/api/.git` と `/src/api/.bare` は `api`，`/src/api.git` も `api`．
    private static func repositoryName(ofGitDirectory url: URL) -> String {
        let name = url.lastPathComponent
        if name.hasPrefix(".") { return url.deletingLastPathComponent().lastPathComponent }
        return url.pathExtension == "git" ? url.deletingPathExtension().lastPathComponent : name
    }

    private static func branch(in gitDirectory: URL) -> String? {
        guard let line = firstLine(of: gitDirectory.appendingPathComponent("HEAD")), line.hasPrefix(branchPrefix) else {
            return nil
        }
        let name = String(line.dropFirst(branchPrefix.count))
        return name == placeholderBranch ? nil : name
    }

    private static func resolve(_ path: String, from base: URL) -> URL {
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : base.appendingPathComponent(path)
        return url.standardizedFileURL
    }

    private static func firstLine(of url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.split(separator: "\n", maxSplits: 1).first.map(String.init)
    }
}
