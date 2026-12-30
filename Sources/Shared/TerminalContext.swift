import Darwin
import Foundation

/// 対応ターミナルの Bundle ID．
public enum TerminalBundleID {
    public static let ghostty = "com.mitchellh.ghostty"
    public static let orca = "com.stablyai.orca"
    public static let terminalApp = "com.apple.Terminal"
    public static let iTerm2 = "com.googlecode.iterm2"
    public static let wezterm = "com.github.wez.wezterm"
    public static let warp = "dev.warp.Warp-Stable"
    /// アプリではないが，タブを開いているプログラムとして，ターミナルと同じように扱う．
    public static let tmux = "tmux"

    public static let tracked: Set<String> = [ghostty, orca, terminalApp, iTerm2, wezterm, warp]
}

/// タブを識別する contextID の組み立てと分解．CLI とアプリの両方がここを通ることで，
/// 同じタブに対して必ず同じ ID を使う．
public enum TerminalContextID {
    public static let global = "global"
    /// Warp はタブを識別する公開 API がないため，アプリ全体で 1 つのメモを共有する．
    public static let warp = "warp:app"

    static let ghosttyPrefix = "ghostty:"
    static let orcaTabPrefix = "orca:"
    static let orcaTerminalPrefix = "orca-term:"
    static let iTerm2Prefix = "iterm2:"
    static let weztermPrefix = "wezterm:"
    static let ttyPrefix = "tty:"
    static let tmuxPrefix = "tmux:"
    static let terminalAppPrefix = "terminal:"

    /// タブを特定できなかったときに使う ID の末尾．
    static let unresolvedSuffix = "default"

    public static func tty(_ path: String) -> String { ttyPrefix + path }

    public static func ghostty(tabID: String) -> String { ghosttyPrefix + tabID }

    public static func wezterm(paneID: Int) -> String { "\(weztermPrefix)\(paneID)" }

    /// `ITERM_SESSION_ID` は `w0t0p0:UUID`，AppleScript の `unique ID` は `UUID` を返すため，UUID に揃える．
    public static func iTerm2(sessionID: String) -> String {
        let uuid = sessionID.split(separator: ":").last.map(String.init) ?? sessionID
        return iTerm2Prefix + uuid
    }

    /// 指定した接頭辞を取り除いた値．空またはタブ未特定の場合は nil．
    static func value(of contextID: String, prefix: String) -> String? {
        guard contextID.hasPrefix(prefix) else { return nil }
        let value = String(contextID.dropFirst(prefix.count))
        return (value.isEmpty || value == unresolvedSuffix) ? nil : value
    }
}

/// コマンドを実行したタブを，利用者が今見ているかの判断．
///
/// 分からないときは，見ているとみなす．`!m` を実行したのにメモが出ないほうが，AI のコマンドで前面に出るより困るため．
struct ViewedTabCheck: Equatable {
    enum Step: Equatable {
        case answer(Bool)
        /// 前面のターミナルに，選ばれているタブを問い合わせる．
        case askTerminal
    }

    var contextID: String
    /// コマンドを実行したターミナルのアプリ．
    var terminal: String?
    var frontmostApp: String?
    /// 利用者が，QuickMemo の設定などのウインドウを操作しているか．
    var isUsingQuickMemo = false
    /// 前面のアプリにならない，ドロップダウン型のウインドウを出しているか．
    var hasFloatingTerminal = false

    func firstStep(ownBundleID: String?, canAsk: (String) -> Bool) -> Step {
        guard let frontmostApp, let terminal else { return .answer(true) }
        if frontmostApp == ownBundleID { return .answer(!isUsingQuickMemo) }
        guard frontmostApp == terminal else { return .answer(hasFloatingTerminal) }
        // Orca がタブではなく端末の ID だけを教えたときは，選ばれているタブと比べられない．
        let isComparable = !contextID.hasPrefix(TerminalContextID.orcaTerminalPrefix)
        return isComparable && canAsk(frontmostApp) ? .askTerminal : .answer(true)
    }

    /// - Parameter activeTab: 選ばれているタブ．分からなければ nil．
    func answer(activeTab: String?) -> Bool {
        activeTab == nil || activeTab == contextID
    }
}

extension TerminalContextHint {
    /// タブを特定できず，端末などから作った代わりの ID を使っているか．
    func isSubstitute(_ contextID: String) -> Bool {
        tmuxPane == nil && contextID != explicitContextID && contextID == fallbackContextID
    }
}

/// 環境変数と TTY から，CLI を実行したターミナルを判定する．
public enum TerminalEnvironmentDetector {
    private static let multiplexerPrograms: Set<String> = ["tmux", "screen"]

    /// - Parameter tmuxPane: CLI が tmux の中で動いていれば，そのペイン．
    public static func detect(
        environment env: [String: String],
        ttyPath: String?,
        label: String?,
        tmuxPane: TmuxPane? = nil
    ) -> TerminalContextHint {
        let ttyFallback = ttyPath.map(TerminalContextID.tty)
            ?? nonEmpty(env["TMUX_PANE"]).map { TerminalContextID.tmuxPrefix + $0 }
        let isMultiplexed = nonEmpty(env["TMUX"]) != nil
            || multiplexerPrograms.contains(env["TERM_PROGRAM"] ?? "")

        func hint(
            _ kind: TerminalKind,
            _ bundleID: String?,
            explicit: String?,
            fallback: String? = nil,
            handle: String? = nil
        ) -> TerminalContextHint {
            TerminalContextHint(
                terminalKind: kind,
                bundleIdentifier: bundleID,
                explicitContextID: explicit,
                fallbackContextID: ttyFallback ?? fallback,
                terminalHandle: handle,
                ttyPath: ttyPath,
                label: label,
                tmuxPane: tmuxPane
            )
        }

        let kind = detectKind(environment: env, isMultiplexed: isMultiplexed)
        switch kind {
        case .orca:
            let handle = nonEmpty(env["ORCA_TERMINAL_HANDLE"])
            if let paneKey = nonEmpty(env["ORCA_PANE_KEY"]) {
                let tabID = paneKey.split(separator: ":", maxSplits: 1).first.map(String.init) ?? paneKey
                return hint(
                    kind,
                    TerminalBundleID.orca,
                    explicit: TerminalContextID.orcaTabPrefix + tabID,
                    handle: handle
                )
            }
            return hint(
                kind,
                TerminalBundleID.orca,
                explicit: handle.map { TerminalContextID.orcaTerminalPrefix + $0 },
                handle: handle
            )

        case .ghostty:
            // タブ ID は環境変数に含まれないため，アプリ側が TTY からタブを特定する．
            return hint(kind, TerminalBundleID.ghostty, explicit: nil, fallback: "ghostty:default")

        case .terminalApp:
            // tmux 内の TTY は Terminal.app のタブの TTY と一致しないため，アプリ側に前面タブを問い合わせる．
            let explicit = isMultiplexed
                ? nil
                : ttyFallback ?? nonEmpty(env["TERM_SESSION_ID"]).map { TerminalContextID.terminalAppPrefix + $0 }
            return hint(kind, TerminalBundleID.terminalApp, explicit: explicit, fallback: "terminal:default")

        case .iterm2:
            // tmux 内の ID は tmux サーバーを起動したときのタブを指し，現在のタブと異なる場合がある．
            let explicit = isMultiplexed
                ? nil
                : nonEmpty(env["ITERM_SESSION_ID"]).map(TerminalContextID.iTerm2(sessionID:))
            return hint(kind, TerminalBundleID.iTerm2, explicit: explicit, fallback: "iterm2:default")

        case .wezterm:
            let explicit = isMultiplexed
                ? nil
                : nonEmpty(env["WEZTERM_PANE"]).flatMap(Int.init).map(TerminalContextID.wezterm(paneID:))
            return hint(kind, TerminalBundleID.wezterm, explicit: explicit, fallback: "wezterm:default")

        case .warp:
            return hint(kind, TerminalBundleID.warp, explicit: TerminalContextID.warp)

        case .other:
            return hint(
                kind,
                nil,
                explicit: ttyFallback ?? TerminalContextID.global,
                fallback: TerminalContextID.global
            )
        }
    }

    private static func detectKind(environment env: [String: String], isMultiplexed: Bool) -> TerminalKind {
        if nonEmpty(env["ORCA_PANE_KEY"]) != nil || nonEmpty(env["ORCA_TERMINAL_HANDLE"]) != nil {
            return .orca
        }

        // TERM_PROGRAM は起動したターミナル自身が設定する．別のターミナルから継承した変数より優先する．
        switch env["TERM_PROGRAM"] {
        case "ghostty": return .ghostty
        case "Apple_Terminal": return .terminalApp
        case "iTerm.app": return .iterm2
        case "WezTerm": return .wezterm
        case "WarpTerminal": return .warp
        case .some(let program) where !program.isEmpty && !isMultiplexed: return .other
        default: break
        }

        // iTerm2 も TERM_SESSION_ID を設定するため，Terminal.app の判定は最後に行う．
        if nonEmpty(env["ITERM_SESSION_ID"]) != nil { return .iterm2 }
        if nonEmpty(env["WEZTERM_PANE"]) != nil { return .wezterm }
        if nonEmpty(env["GHOSTTY_RESOURCES_DIR"]) != nil { return .ghostty }
        if nonEmpty(env["TERM_SESSION_ID"]) != nil { return .terminalApp }
        return .other
    }

    private static func nonEmpty(_ value: String?) -> String? {
        (value?.isEmpty == false) ? value : nil
    }
}

/// PID は再利用されるため，起動時刻と組み合わせてプロセスを識別する．
public enum ProcessIdentity {
    static func processInfo(_ pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        return info
    }

    public static func identifier(of pid: pid_t) -> String? {
        guard let started = processInfo(pid)?.kp_proc.p_un.__p_starttime else { return nil }
        return "\(pid)@\(started.tv_sec).\(started.tv_usec)"
    }

    static func isOwnedByCurrentUser(_ pid: pid_t) -> Bool {
        processInfo(pid)?.kp_eproc.e_ucred.cr_uid == getuid()
    }

    /// 近い順に並べた，親のプロセス．
    public static func ancestors(of pid: pid_t) -> [pid_t] {
        var found: [pid_t] = []
        var current = pid
        while found.count < ControllingTTY.maxDepth, let parent = processInfo(current)?.kp_eproc.e_ppid, parent > 1 {
            found.append(parent)
            current = parent
        }
        return found
    }
}

/// 制御端末の TTY を求める．AI CLI は標準入出力をパイプにした子プロセスを端末から切り離して
/// 起動するため，`ttyname` だけでは TTY が分からない．その場合は親プロセスをさかのぼる．
public enum ControllingTTY {
    public struct ProcessNode: Sendable, Equatable {
        public let parentPID: pid_t
        public let ttyPath: String?

        public init(parentPID: pid_t, ttyPath: String?) {
            self.parentPID = parentPID
            self.ttyPath = ttyPath
        }
    }

    /// さかのぼる最大段数．プロセス情報が循環しても必ず停止させる．
    public static let maxDepth = 16

    public static func resolve(startingAt pid: pid_t, lookup: (pid_t) -> ProcessNode?) -> String? {
        var current = pid
        for _ in 0..<maxDepth {
            guard current > 1, let node = lookup(current) else { return nil }
            if let tty = node.ttyPath {
                return tty
            }
            current = node.parentPID
        }
        return nil
    }

    public static func currentPath() -> String? {
        for fd in [STDERR_FILENO, STDOUT_FILENO, STDIN_FILENO] {
            if let name = ttyname(fd) {
                let path = String(cString: name)
                if !path.isEmpty { return path }
            }
        }
        return resolve(startingAt: getpid(), lookup: systemLookup)
    }

    public static func systemLookup(_ pid: pid_t) -> ProcessNode? {
        guard let info = ProcessIdentity.processInfo(pid) else { return nil }

        let device = info.kp_eproc.e_tdev
        let noDevice: dev_t = -1
        var ttyPath: String?
        if device != noDevice, let name = devname(device, S_IFCHR) {
            let deviceName = String(cString: name)
            // devname は名前を解決できないとき "??" や "#C:..." を返す．
            if deviceName.hasPrefix("tty") {
                ttyPath = "/dev/" + deviceName
            }
        }
        return ProcessNode(parentPID: info.kp_eproc.e_ppid, ttyPath: ttyPath)
    }
}
