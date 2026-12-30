import Foundation

/// 送るときに，ターミナルでの表示をどう変えるか．
public enum TabPresentation: Sendable {
    /// タブを選び，ターミナルを前面に出す．
    case front
    /// タブを選ぶが，メモを前面に残す．
    case select
    /// 表示しているタブを変えない．
    case keep
}

/// 修飾キーと一緒に押す Enter．
public struct EnterKey: Hashable, Sendable {
    /// 値は，端末がキーを表すとき（CSI u）のビット．
    private enum Modifier: Int {
        case shift = 1
        case option = 2
        case control = 4
        case command = 8
    }

    private static let enterNames: Set<String> = ["enter", "return"]
    private static let enterCode = 13

    public static let enter = EnterKey(modifiers: 0)
    public static let controlEnter = EnterKey(modifiers: Modifier.control.rawValue)

    private let modifiers: Int

    private init(modifiers: Int) {
        self.modifiers = modifiers
    }

    /// `ctrl+enter` や `ctrl-enter` のような，AI CLI の設定での書き方を読む．Enter を使わないキーと，続けて押すキーは nil．
    init?(name: String) {
        var parts = name.lowercased().split(whereSeparator: { "+-".contains($0) }).map(String.init)
        guard let key = parts.popLast(), Self.enterNames.contains(key) else { return nil }
        var modifiers = 0
        for part in parts {
            guard let modifier = Self.modifier(named: part) else { return nil }
            modifiers |= modifier.rawValue
        }
        self.modifiers = modifiers
    }

    private static func modifier(named name: String) -> Modifier? {
        switch name {
        case "shift": return .shift
        case "alt", "opt", "option", "meta": return .option
        case "ctrl", "control": return .control
        case "cmd", "command", "super", "win": return .command
        default: return nil
        }
    }

    /// `ESC [` に続けて送ると，このキーを押したことになる文字列．Enter だけなら nil．
    var controlSequence: String? {
        modifiers == 0 ? nil : "\(Self.enterCode);\(modifiers + 1)u"
    }

    /// 送信に使えるキーが複数あるときに選ぶ 1 つ．Enter，⌃Enter の順に優先し，1 つもなければ Enter とする．
    static func preferred(from keys: some Collection<EnterKey>) -> EnterKey {
        [.enter, .controlEnter].first(where: keys.contains) ?? keys.min { $0.modifiers < $1.modifiers } ?? .enter
    }
}

/// 送信に使うキーを利用者が変えられる AI CLI．
public enum AgentCLI: Sendable {
    case claudeCode
    case codex
    case antigravity

    private static let codexProgram = "codex"
    private static let nodeProgram = "node"

    init?(command: String) {
        switch Self.programName(command) {
        case "claude": self = .claudeCode
        case Self.codexProgram: self = .codex
        case "agy": self = .antigravity
        default: return nil
        }
    }

    /// 端末の前面のプロセスから調べる．シェルなど，ほかのプログラムなら nil．
    public static func running(as pid: pid_t) -> AgentCLI? {
        guard let command = TTYFolder.command(of: pid) else { return nil }
        if let agent = AgentCLI(command: command) { return agent }
        // npm で入れた Codex は node が先頭になり，本体は同じグループの別のプロセスになる．
        guard programName(command) == nodeProgram, TTYFolder.groupNames(of: pid).contains(codexProgram) else { return nil }
        return .codex
    }

    private static func programName(_ command: String) -> String {
        (command.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).lastPathComponent
    }
}

/// 送信して実行するときに，AI CLI ごとに押すキー．それぞれのキー設定のファイルを読み，分からなければ Enter とする．
public struct SubmitKeys: Sendable {
    private let claudeCode: EnterKey
    private let codex: EnterKey
    private let antigravity: EnterKey

    /// - Parameters:
    ///   - setting: Claude Code で押すキーの選び方．
    ///   - home: AI CLI の設定があるホームフォルダ．
    public init(setting: SubmitKey, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        func contents(_ path: String) -> Data? { try? Data(contentsOf: home.appendingPathComponent(path)) }
        switch setting {
        case .automatic: claudeCode = contents(".claude/keybindings.json").map(Self.claudeCodeKey) ?? .enter
        case .enter: claudeCode = .enter
        case .controlEnter: claudeCode = .controlEnter
        }
        codex = contents(".codex/config.toml").map(Self.codexKey) ?? .enter
        antigravity = contents(".gemini/antigravity-cli/keybindings.json").map(Self.antigravityKey) ?? .enter
    }

    /// - Parameter agent: 送信先で動いている AI CLI．どれも Enter なら調べない．
    public func key(for agent: @autoclosure () -> AgentCLI?) -> EnterKey {
        guard Set([claudeCode, codex, antigravity]) != [.enter] else { return .enter }
        switch agent() {
        case .claudeCode: return claudeCode
        case .codex: return codex
        case .antigravity: return antigravity
        // シェルなどは，Enter でないと実行しない．
        case nil: return .enter
        }
    }

    // MARK: - キー設定のファイル

    private static func claudeCodeKey(_ data: Data) -> EnterKey {
        var keys: Set<EnterKey> = [.enter]
        for block in jsonObject(data)?["bindings"] as? [[String: Any]] ?? [] where block["context"] as? String == "Chat" {
            for (name, action) in block["bindings"] as? [String: Any] ?? [:] {
                guard let key = EnterKey(name: name) else { continue }
                if action as? String == "chat:submit" {
                    keys.insert(key)
                } else {
                    keys.remove(key)
                }
            }
        }
        return .preferred(from: keys)
    }

    private static func antigravityKey(_ data: Data) -> EnterKey {
        let value = jsonObject(data)?["cli.enter"]
        let names = value as? [String] ?? (value as? String).map { [$0] } ?? []
        return .preferred(from: names.compactMap(EnterKey.init(name:)))
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data, options: .json5Allowed)) as? [String: Any]
    }

    private static func codexKey(_ data: Data) -> EnterKey {
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines)
        // 入力欄の設定がなければ，全体の設定が使われる．
        let names = ["composer", "global"].lazy.compactMap { tomlStrings(in: lines, table: "tui.keymap.\($0)", key: "submit") }.first
        return .preferred(from: (names ?? []).compactMap(EnterKey.init(name:)))
    }

    /// TOML の `[table]` にある `key` の，文字列か文字列の配列を読む．書かれていなければ nil．
    private static func tomlStrings(in lines: [String], table: String, key: String) -> [String]? {
        var isInTable = false
        for (index, line) in lines.enumerated() {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("[") {
                isInTable = text.hasPrefix("[\(table)]")
                continue
            }
            let parts = text.split(separator: "=", maxSplits: 1)
            guard isInTable, parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == key else { continue }
            var (strings, isClosed) = quotedStrings(in: parts[1])
            guard parts[1].trimmingCharacters(in: .whitespaces).hasPrefix("[") else { return strings }
            // 配列は，複数の行に分けて書ける．
            for following in lines.dropFirst(index + 1) where !isClosed {
                let next = quotedStrings(in: following[...])
                strings += next.strings
                isClosed = next.isClosed
            }
            return strings
        }
        return nil
    }

    /// 引用符で囲まれた文字列と，その外に配列の終わりがあるか．コメントは読まない．
    private static func quotedStrings(in text: Substring) -> (strings: [String], isClosed: Bool) {
        var strings: [String] = []
        var quote: Character?
        for character in text {
            if let opening = quote {
                if character == opening {
                    quote = nil
                } else {
                    strings[strings.count - 1].append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
                strings.append("")
            } else if character == "]" {
                return (strings, true)
            } else if character == "#" {
                break
            }
        }
        return (strings, false)
    }
}

/// メモの送信先．タブを確実に特定できる場合だけ直接送信し，それ以外はクリップボードへコピーする．
public enum TerminalSendRoute: Sendable, Equatable {
    case ghostty(tabID: String)
    case orca(terminalHandle: String)
    case iterm2(sessionID: String)
    case wezterm(paneID: Int)
    case tmux(TmuxPane)
    case clipboard(activateBundleID: String?)

    /// 操作するアプリ．tmux とクリップボードでは nil．
    public var bundleID: String? {
        switch self {
        case .ghostty: return TerminalBundleID.ghostty
        case .orca: return TerminalBundleID.orca
        case .iterm2: return TerminalBundleID.iTerm2
        case .wezterm: return TerminalBundleID.wezterm
        case .tmux, .clipboard: return nil
        }
    }
}

public enum TerminalSendRouter {
    /// - Parameter knownBundleID: contextID から分からない場合に使う，メモを開いたターミナルの Bundle ID．
    public static func route(
        contextID: String?,
        terminalHandle: String?,
        knownBundleID: String?
    ) -> TerminalSendRoute {
        let id = contextID ?? TerminalContextID.global

        if let pane = TmuxPane(contextID: id) {
            return .tmux(pane)
        }
        if let tabID = TerminalContextID.value(of: id, prefix: TerminalContextID.ghosttyPrefix) {
            return .ghostty(tabID: tabID)
        }
        if let sessionID = TerminalContextID.value(of: id, prefix: TerminalContextID.iTerm2Prefix) {
            return .iterm2(sessionID: sessionID)
        }
        if let pane = TerminalContextID.value(of: id, prefix: TerminalContextID.weztermPrefix),
           let paneID = Int(pane)
        {
            return .wezterm(paneID: paneID)
        }
        if let handle = TerminalContextID.value(of: id, prefix: TerminalContextID.orcaTerminalPrefix) {
            return .orca(terminalHandle: handle)
        }
        if id.hasPrefix(TerminalContextID.orcaTabPrefix), let terminalHandle, !terminalHandle.isEmpty {
            return .orca(terminalHandle: terminalHandle)
        }
        return .clipboard(activateBundleID: bundleID(forContextID: id) ?? knownBundleID)
    }

    public static func bundleID(forContextID id: String) -> String? {
        if id.hasPrefix(TerminalContextID.ghosttyPrefix) { return TerminalBundleID.ghostty }
        if id.hasPrefix(TerminalContextID.orcaTabPrefix) || id.hasPrefix(TerminalContextID.orcaTerminalPrefix) {
            return TerminalBundleID.orca
        }
        if id.hasPrefix(TerminalContextID.iTerm2Prefix) { return TerminalBundleID.iTerm2 }
        if id.hasPrefix(TerminalContextID.weztermPrefix) { return TerminalBundleID.wezterm }
        if id.hasPrefix(TerminalContextID.terminalAppPrefix) { return TerminalBundleID.terminalApp }
        if id == TerminalContextID.warp { return TerminalBundleID.warp }
        return nil
    }
}

/// 複数行を「貼り付け」として届けるための制御文字（bracketed paste）．
/// 付けないと，シェルは改行のたびにその行を実行してしまう．
public enum BracketedPaste {
    private static let escape = "\u{1b}"

    /// 複数行の場合だけ囲む．本文の ESC は，貼り付けを途中で終わらせられないよう取り除く．
    public static func wrapIfMultiline(_ text: String) -> String {
        guard text.contains(where: \.isNewline) else { return text }
        let sanitized = text.replacingOccurrences(of: escape, with: "")
        return "\(escape)[200~\(sanitized)\(escape)[201~"
    }
}

/// ターミナル操作用 AppleScript の組み立て．文字列は必ずエスケープ済みリテラルとして埋め込む．
public enum TerminalScripts {
    /// 応答しないターミナルを待ち続けないための上限（秒）．
    static let timeoutSeconds = 5
    /// 前面のタブを繰り返し調べるときの上限（秒）．
    static let queryTimeoutSeconds = 2

    /// 前面のタブを `{ウインドウ ID, タブ ID, 名前, TTY}` で返す．ウインドウがなければ `{}`．
    /// `tty` プロパティがない古い Ghostty では，TTY を空にする．
    public static let ghosttyActiveTab = """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "Ghostty"
                if (count of windows) is 0 then return {}
                set w to front window
                set t to selected tab of w
                set ttyPath to ""
                try
                    set ttyPath to tty of focused terminal of t
                end try
                return {id of w, id of t, name of t, ttyPath}
            end tell
        end timeout
        """

    /// 前面のタブを `{TTY, 名前}` で返す．ウインドウがなければ `{}`．
    public static let terminalAppActiveTab = """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "Terminal"
                if (count of windows) is 0 then return {}
                set t to selected tab of front window
                return {tty of t, custom title of t}
            end tell
        end timeout
        """

    /// 前面のセッションを `{ID, 名前, TTY}` で返す．ウインドウがなければ `{}`．
    public static let iTerm2ActiveSession = """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "iTerm2"
                if (count of windows) is 0 then return {}
                tell current session of current window
                    return {unique ID, name, tty}
                end tell
            end tell
        end timeout
        """

    /// 表示中のウインドウにあるすべてのタブを `{ID, TTY, ID, TTY, …}` で返す．
    /// どのターミナルも，隠したウインドウや最小化したウインドウは含まないことがある．
    /// `tty` プロパティがない古い Ghostty ではエラーになる．
    public static let ghosttyOpenTabs = """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "Ghostty"
                set found to {}
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in terminals of t
                            set end of found to id of t
                            set end of found to tty of s
                        end repeat
                    end repeat
                end repeat
                return found
            end tell
        end timeout
        """

    public static let terminalAppOpenTabs = """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "Terminal"
                set found to {}
                repeat with w in windows
                    repeat with t in tabs of w
                        set end of found to tty of t
                        set end of found to tty of t
                    end repeat
                end repeat
                return found
            end tell
        end timeout
        """

    public static let iTerm2OpenSessions = """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "iTerm2"
                set found to {}
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            set end of found to unique ID of s
                            set end of found to tty of s
                        end repeat
                    end repeat
                end repeat
                return found
            end tell
        end timeout
        """

    /// 指定した TTY を持つ Ghostty のタブを `{id, name}` で返す．見つからなければ `{}`．
    /// `tty` プロパティがない古い Ghostty ではエラーになる．
    public static func ghosttyFindTab(ttyPath: String) -> String {
        """
        with timeout of \(timeoutSeconds) seconds
            tell application "Ghostty"
                set wantedTTY to \(EditorTextHelpers.appleScriptStringLiteral(ttyPath))
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in terminals of t
                            if (tty of s) is wantedTTY then return {id of t, name of t}
                        end repeat
                    end repeat
                end repeat
                return {}
            end tell
        end timeout
        """
    }

    /// 指定したタブへ送信する．タブが見つからなければ何も送らず false を返す．
    /// - Parameters:
    ///   - submitKey: 貼り付けた後に押すキー．貼り付けるだけなら nil．
    public static func ghosttySend(
        text: String, tabID: String, submitKey: EnterKey?, presentation: TabPresentation = .front
    ) -> String {
        let activatePart = presentation == .front ? "activate window w" : ""
        // 入力はタブを選んでから行い，終わったら元のタブに戻す．
        let restorePart = presentation == .keep ? "select tab shownTab" : ""
        let submitPart = submitKey.map { key in
            """
            delay 0.05
                            \(ghosttyPress(key))
            """
        } ?? ""
        return """
        with timeout of \(timeoutSeconds) seconds
            tell application "Ghostty"
                set wantedTabID to \(EditorTextHelpers.appleScriptStringLiteral(tabID))
                repeat with w in windows
                    repeat with t in tabs of w
                        if (id of t) is wantedTabID then
                            set targetTerm to focused terminal of t
                            set shownTab to selected tab of w
                            select tab t
                            \(activatePart)
                            input text \(EditorTextHelpers.appleScriptStringLiteral(text)) to targetTerm
                            \(submitPart)
                            \(restorePart)
                            return true
                        end if
                    end repeat
                end repeat
                return false
            end tell
        end timeout
        """
    }

    private static func ghosttyPress(_ key: EnterKey) -> String {
        guard let code = key.controlSequence else { return "send key \"enter\" to targetTerm" }
        // `send key` では Ghostty のショートカット（全画面表示など）が働くことがあるため，キーを表す文字列を直接送る．
        return "perform action \"csi:\(code)\" on targetTerm"
    }

    /// 指定したタブで動いているプログラムのプロセス ID を返す．タブが見つからなければ 0．
    /// `pid` プロパティがない古い Ghostty ではエラーになる．
    public static func ghosttyForegroundProcess(tabID: String) -> String {
        """
        with timeout of \(queryTimeoutSeconds) seconds
            tell application "Ghostty"
                set wantedTabID to \(EditorTextHelpers.appleScriptStringLiteral(tabID))
                repeat with w in windows
                    repeat with t in tabs of w
                        if (id of t) is wantedTabID then return pid of focused terminal of t
                    end repeat
                end repeat
                return 0
            end tell
        end timeout
        """
    }

    /// 指定したセッションへ送信する．セッションが見つからなければ何も送らず false を返す．
    public static func iTerm2Send(
        text: String, sessionID: String, submit: Bool, presentation: TabPresentation = .front
    ) -> String {
        let selectPart = presentation == .keep ? "" : """
            select w
                                select t
                                select s
            """
        // `write text` は貼り付けとして扱われないため，複数行は自分で囲む．
        let payload = EditorTextHelpers.appleScriptStringLiteral(BracketedPaste.wrapIfMultiline(text))
        // Enter は貼り付けの一部として扱われないよう，別に送る．
        let submitPart = submit ? """
            delay 0.05
                                tell s to write text "" newline YES
            """ : ""
        return """
        with timeout of \(timeoutSeconds) seconds
            tell application "iTerm2"
                set wantedID to \(EditorTextHelpers.appleScriptStringLiteral(sessionID))
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if (unique ID of s) is wantedID then
                                \(selectPart)
                                tell s to write text \(payload) newline NO
                                \(submitPart)
                                return true
                            end if
                        end repeat
                    end repeat
                end repeat
                return false
            end tell
        end timeout
        """
    }
}

/// ターミナルへ直接送った結果．
public enum TerminalSendOutcome: Sendable, Equatable {
    case sent
    /// 貼り付けた後，実行するキーだけを押せなかった．もう一度送ると，同じ文章が二重に入る．
    case pastedOnly
    case failed
}

/// `orca terminal send` に渡す引数の組み立て．
public enum OrcaCLI {
    /// `--` で始まるメモがオプションとして解釈されないよう，値は `=` でつなぐ．
    public static func sendArguments(handle: String, text: String, submit: Bool) -> [String] {
        var arguments = [
            "terminal", "send", "--terminal=\(handle)", "--text=\(BracketedPaste.wrapIfMultiline(text))",
        ]
        if submit {
            arguments.append("--enter")
        }
        return arguments + ["--json"]
    }
}

/// `wezterm cli` の呼び出しに必要な値の組み立てと，出力の解析．
public enum WezTermCLI {
    /// 既定のソケットへのリンクは終了済みの WezTerm を指したまま残ることがあるため，
    /// 実行中の GUI プロセスのソケットを直接指定する．
    public static func socketPath(homeDirectory: String, guiPID: pid_t) -> String {
        "\(homeDirectory)/.local/share/wezterm/gui-sock-\(guiPID)"
    }

    /// 開いているペインと，その端末．一部でも読み取れなければ，閉じたタブと取り違えないよう nil を返す．
    public static func paneTTYs(fromListJSON data: Data) -> [Int: String]? {
        guard let panes = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var ttys: [Int: String] = [:]
        for pane in panes {
            guard let paneID = pane["pane_id"] as? Int else { return nil }
            ttys[paneID] = pane["tty_name"] as? String ?? ""
        }
        return ttys
    }

    public static func focusedPaneID(fromClientsJSON data: Data, guiPID: pid_t) -> Int? {
        guard let clients = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        let client = clients.first { ($0["pid"] as? Int) == Int(guiPID) }
        return client?["focused_pane_id"] as? Int
    }
}
