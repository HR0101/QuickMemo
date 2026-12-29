import Foundation

/// 作業フォルダの，ある時点での Git の状態．
public struct GitState: Codable, Sendable, Equatable {
    /// 作業コピーの最上位のフォルダ．
    public var root: String
    /// 特定のコミットを直接取り出しているときは nil．
    public var branch: String?
    /// 短いコミット ID．最初のコミットの前は nil．
    public var commit: String?
    /// 最後のコミットから変わったファイルの数．調べられないときは nil．
    public var changedFileCount: Int?

    public init(root: String, branch: String? = nil, commit: String? = nil, changedFileCount: Int? = nil) {
        self.root = root
        self.branch = branch
        self.commit = commit
        self.changedFileCount = changedFileCount
    }

    /// 送ったときの状態との違いを表す 1 行．違いがなければ nil．
    public func changes(since sent: GitState) -> String? {
        var changes: [String] = []
        if root != sent.root {
            changes.append("\(URL(fileURLWithPath: root).lastPathComponent): \(headName)")
        } else {
            if branch != sent.branch {
                changes.append(headName)
            } else if !Self.isSameCommit(commit, sent.commit) {
                changes.append(commit ?? headName)
            }
            if let changedFileCount, let before = sent.changedFileCount, changedFileCount != before {
                let difference = changedFileCount - before
                let count = "\(difference > 0 ? "+" : "-")\(abs(difference))"
                changes.append(L10n.tr(ja: "変更 \(count) 件", en: "\(count) file\(abs(difference) == 1 ? "" : "s")"))
            }
        }
        guard !changes.isEmpty else { return nil }
        let now = changes.joined(separator: ", ")
        return L10n.tr(ja: "送信時: \(sent.headName) → 現在: \(now)", en: "At send: \(sent.headName) → Now: \(now)")
    }

    /// 例: `feat/auth @ a1b2c3d`
    private var headName: String {
        [branch, commit].compactMap { $0 }.joined(separator: " @ ")
    }

    /// 短いコミット ID は，リポジトリが大きくなると長くなることがある．
    private static func isSameCommit(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return a == b }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }
}

/// 読もうとすると，macOS が利用者に許可を求めることがあるフォルダ．
public struct ProtectedFolders: Sendable {
    private static let namesInHome = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures"]
    private static let volumes = "/Volumes"

    private let paths: [String]

    public init(home: String = NSHomeDirectory()) {
        paths = Self.namesInHome.map { home + "/" + $0 } + [Self.volumes]
    }

    /// `path` が，対象のフォルダかその中にあるか．
    public func contain(_ path: String) -> Bool {
        paths.contains { Self.isInside(path, of: $0) }
    }

    /// `path` の中に，対象のフォルダがあるか．ホームフォルダ自体を Git で管理しているときなど．
    public func areInside(_ path: String) -> Bool {
        paths.contains { Self.isInside($0, of: path) }
    }

    private static func isInside(_ path: String, of folder: String) -> Bool {
        let path = path.lowercased(), folder = folder.lowercased()
        return path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }
}
