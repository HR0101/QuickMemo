import Darwin
import Foundation

/// 端末デバイスを使っているプロセスがあるか調べる．
public enum TTYUsage {
    /// 調べられなかった場合は，閉じたタブと取り違えないよう使用中とみなす．
    public static func isInUse(_ path: String) -> Bool {
        var status = stat()
        guard stat(path, &status) == 0 else { return errno != ENOENT }
        guard status.st_mode & S_IFMT == S_IFCHR else { return true }
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, status.st_rdev]
        var size = 0
        guard sysctl(&name, u_int(name.count), nil, &size, nil, 0) == 0 else { return true }
        guard size > 0 else { return false }
        // 最初に返る大きさには余裕が含まれるため，実際に読み取った件数で判断する．
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 1)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&name, u_int(name.count), &processes, &size, nil, 0) == 0 else { return true }
        return size > 0
    }
}

/// 開いているタブの一覧を定期的に受け取り，閉じられたタブを見つける．
/// 隠したウインドウや最小化したウインドウのタブは一覧から外れることがあるため，
/// そのタブの端末を使うプロセスが残っていないことも確かめる．
public struct ClosedTabDetector: Sendable {
    /// タブの移動中などに一時的に消えただけのタブを，閉じたとみなさないための回数．
    private static let requiredMisses = 2

    private struct Sighting: Sendable {
        /// 最後に一覧で見つけたときの端末．画面分割したタブには複数ある．
        var ttyPaths: Set<String>
        var misses = 0
    }

    private var sightings: [String: Sighting] = [:]

    public init() {}

    /// 一覧に一度も現れていないタブは，ID の形式が違うだけの可能性があるため閉じたとみなさない．
    /// - Parameter open: 開いているタブの ID と，そのタブの端末．
    public mutating func closedTabs(
        among candidates: Set<String>,
        open: [String: Set<String>],
        isInUse: (String) -> Bool = TTYUsage.isInUse
    ) -> [String] {
        var closed: [String] = []
        for contextID in candidates {
            if let ttyPaths = open[contextID] {
                sightings[contextID] = Sighting(ttyPaths: ttyPaths.filter { !$0.isEmpty })
            } else if var sighting = sightings[contextID] {
                let isGone = !sighting.ttyPaths.isEmpty && !sighting.ttyPaths.contains(where: isInUse)
                sighting.misses = isGone ? sighting.misses + 1 : 0
                sightings[contextID] = sighting
                if sighting.misses >= Self.requiredMisses {
                    closed.append(contextID)
                }
            }
        }
        return closed.sorted()
    }

    public mutating func forget(_ contextID: String) {
        sightings[contextID] = nil
    }

    /// `[ID, TTY, ID, TTY, …]` の並びを，タブごとの端末にまとめる．
    public static func groupTabs(_ pairs: [String], makeContextID: (String) -> String) -> [String: Set<String>]? {
        guard pairs.count.isMultiple(of: 2) else { return nil }
        var tabs: [String: Set<String>] = [:]
        for index in stride(from: 0, to: pairs.count, by: 2) {
            tabs[makeContextID(pairs[index]), default: []].insert(pairs[index + 1])
        }
        return tabs
    }
}
