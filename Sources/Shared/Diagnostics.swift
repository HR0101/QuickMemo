import Foundation

/// ほかのアプリを操作するための，オートメーションの許可．
public enum AutomationPermission: String, Codable, Sendable, Equatable {
    case allowed
    case denied
    /// まだ確認されていない．初めて操作するときに，macOS が確認の画面を出す．
    case notAsked
    /// 相手のアプリが起動していないため，調べられない．
    case notRunning
    case unknown

    public static let bundleID = "io.github.hr0101.quickmemo"
    public static let resetCommand = "tccutil reset AppleEvents \(bundleID)"

    /// 許可がないときの直し方．
    public static func recoverySteps(appName: String) -> String {
        L10n.tr(
            ja: """
            1. 「システム設定 → プライバシーとセキュリティ → オートメーション → QuickMemo」で「\(appName)」をオンにします．
            2. 項目がないときや，オンにしても直らないときは，QuickMemo を終了して，次のコマンドを実行します．QuickMemo を開き直すと，もう一度確認されます．メモの保存がオフなら，終了する前に，必要なメモを書き出してください．
               \(resetCommand)
            """,
            en: """
            1. Turn on "\(appName)" in System Settings > Privacy & Security > Automation > QuickMemo.
            2. If it is not listed, or turning it on does not help, quit QuickMemo and run this command. macOS asks again after you reopen QuickMemo. If saving is off, export the memos you need before you quit.
               \(resetCommand)
            """
        )
    }
}

/// 起動中のアプリだけが調べられること．
public struct AppDiagnostics: Codable, Sendable, Equatable {
    public struct Terminal: Codable, Sendable, Equatable {
        public var bundleID: String
        public var name: String
        public var permission: AutomationPermission

        public init(bundleID: String, name: String, permission: AutomationPermission) {
            self.bundleID = bundleID
            self.name = name
            self.permission = permission
        }
    }

    public var version: String
    /// メモをファイルに保存する設定か．
    public var savesMemos: Bool
    /// オートメーションを使うターミナル．
    public var terminals: [Terminal]

    public init(version: String, savesMemos: Bool, terminals: [Terminal]) {
        self.version = version
        self.savesMemos = savesMemos
        self.terminals = terminals
    }
}

/// `doctor` が集めた事実．判断と文章は `DiagnosticReport` が決める．
public struct DiagnosticFacts: Sendable {
    public enum Installation: Sendable, Equatable {
        case homebrew
        case source
        case archive

        var updateAdvice: String {
            switch self {
            case .homebrew:
                return L10n.tr(
                    ja: "更新するには，brew upgrade --cask quickmemo を実行してください．",
                    en: "To update, run: brew upgrade --cask quickmemo"
                )
            case .source:
                return L10n.tr(
                    ja: "更新するには，ソースのフォルダで git pull と make install を実行してください．",
                    en: "To update, run git pull and make install in the source folder."
                )
            case .archive:
                return L10n.tr(
                    ja: "更新するには，GitHub の Releases から新しい版を入手して，install.sh を実行してください．",
                    en: "To update, get the new version from GitHub Releases and run install.sh."
                )
            }
        }
    }

    public enum Signature: Sendable, Equatable {
        case developerID
        case adHoc
        case other
        case invalid
    }

    public struct App: Sendable {
        public var path: String
        public var version: String?
        public var signature: Signature
        public var isQuarantined: Bool

        public init(path: String, version: String?, signature: Signature, isQuarantined: Bool) {
            self.path = path
            self.version = version
            self.signature = signature
            self.isQuarantined = isQuarantined
        }
    }

    public enum Connection: Sendable, Equatable {
        case connected(AppDiagnostics)
        /// 応答はあるが，診断に対応していない古い版．
        case outdated
        case notRunning
        case failed(String)
    }

    /// 自分だけが読めるはずのファイルかフォルダ．
    public struct PrivateItem: Sendable, Equatable {
        public var name: String
        public var path: String
        public var mode: mode_t
        public var isOwnedByUser: Bool
        public var isDirectory: Bool

        public init(name: String, path: String, mode: mode_t, isOwnedByUser: Bool, isDirectory: Bool) {
            self.name = name
            self.path = path
            self.mode = mode
            self.isOwnedByUser = isOwnedByUser
            self.isDirectory = isDirectory
        }

        var isPrivate: Bool {
            isOwnedByUser && mode & (S_IRWXG | S_IRWXO) == 0
        }

        var expectedMode: mode_t { isDirectory ? PrivateFile.directoryMode : PrivateFile.fileMode }
    }

    public var cliVersion = CLIParser.versionString
    public var systemVersion = ""
    public var installation = Installation.archive
    /// PATH にある，実行中のものとは別の quick-memo．
    public var otherCommands: [String] = []
    public var app: App?
    public var connection = Connection.notRunning
    public var privateItems: [PrivateItem] = []
    public var terminal: TerminalContextHint?
    public var isInsideTmux = false

    public init() {}
}

/// 診断の結果．画面に出す文章と，Issue などに貼るための匿名の文章を作る．
public struct DiagnosticReport: Sendable {
    public enum Status: Sendable {
        case ok
        case note
        case problem

        var mark: String {
            switch self {
            case .ok: return "[OK]"
            case .note: return "[--]"
            case .problem: return "[!!]"
            }
        }
    }

    struct Item: Sendable {
        var status: Status
        var text: String
        /// 自分の画面にだけ出す，場所やタブの ID．
        var privateDetail: String?
        /// 直し方．複数行のこともある．
        var advice: String?
    }

    let items: [Item]

    public var hasProblem: Bool { items.contains { $0.status == .problem } }

    public init(_ facts: DiagnosticFacts) {
        items = Self.versionItems(facts) + Self.appItems(facts) + [Self.connectionItem(facts)]
            + facts.privateItems.map(Self.privateItem) + Self.terminalItems(facts)
    }

    /// - Parameter isAnonymous: 場所やタブの ID を省くか．
    public func text(isAnonymous: Bool, home: String = NSHomeDirectory()) -> String {
        let lines = items.flatMap { item -> [String] in
            var line = "\(item.status.mark) \(item.text)"
            if !isAnonymous, let detail = item.privateDetail { line += "  \(detail)" }
            let advice = item.advice?.split(separator: "\n").map { "     \($0)" } ?? []
            return [line] + advice
        }
        return Self.hidingHome(in: lines.joined(separator: "\n"), home: home)
    }

    /// エラーの文章などに混ざった場所からも，ユーザ名を消す．
    static func hidingHome(in text: String, home: String) -> String {
        text.replacingOccurrences(of: home, with: "~")
            .replacingOccurrences(of: #"/Users/[^/\s"']+"#, with: "/Users/…", options: .regularExpression)
    }

    // MARK: - 項目

    private static func versionItems(_ facts: DiagnosticFacts) -> [Item] {
        let installation: String
        switch facts.installation {
        case .homebrew: installation = "Homebrew"
        case .source: installation = L10n.tr(ja: "ソースからビルド", en: "built from source")
        case .archive: installation = L10n.tr(ja: "配布ファイル", en: "release archive")
        }
        var items = [Item(status: .ok, text: "quick-memo \(facts.cliVersion) (\(installation)), macOS \(facts.systemVersion)")]
        if !facts.otherCommands.isEmpty {
            items.append(Item(
                status: .problem,
                text: L10n.tr(ja: "別の quick-memo も PATH にあります", en: "Another quick-memo is also in your PATH"),
                privateDetail: facts.otherCommands.joined(separator: ", "),
                advice: L10n.tr(
                    ja: "古い版が動くことがあります．使わないほうを，入れたときと同じ方法で削除してください．",
                    en: "An old version may run instead. Remove the one you do not use, in the same way you installed it."
                )
            ))
        }
        return items
    }

    private static func appItems(_ facts: DiagnosticFacts) -> [Item] {
        guard let app = facts.app else {
            return [Item(
                status: .problem, text: L10n.tr(ja: "QuickMemo.app が見つかりません", en: "QuickMemo.app was not found"),
                advice: L10n.tr(ja: "インストールし直してください．", en: "Install QuickMemo again.")
            )]
        }
        var items: [Item] = []
        let version = app.version ?? "?"
        items.append(version == facts.cliVersion
            ? Item(status: .ok, text: "QuickMemo.app \(version)", privateDetail: app.path)
            : Item(
                status: .problem,
                text: L10n.tr(
                    ja: "QuickMemo.app \(version) と quick-memo の版が違います", en: "QuickMemo.app \(version) does not match quick-memo"
                ),
                privateDetail: app.path,
                advice: facts.installation.updateAdvice
            ))

        switch app.signature {
        case .developerID:
            items.append(Item(status: .ok, text: L10n.tr(ja: "署名: Developer ID", en: "Signature: Developer ID")))
        case .adHoc:
            items.append(Item(
                status: .note,
                text: L10n.tr(ja: "署名: アドホック（Apple の公証なし）", en: "Signature: ad hoc (not notarized by Apple)"),
                advice: L10n.tr(
                    ja: "更新するたびに，オートメーションの許可を確認されることがあります．",
                    en: "macOS may ask for Automation permission again after each update."
                )
            ))
        case .other:
            items.append(Item(status: .note, text: L10n.tr(ja: "署名: 開発用の証明書など", en: "Signature: development or other")))
        case .invalid:
            items.append(Item(
                status: .problem,
                text: L10n.tr(ja: "署名が壊れているか，ありません", en: "The signature is missing or broken"),
                advice: L10n.tr(
                    ja: "ファイルが変更されている可能性があります．入手元を確認して，インストールし直してください．",
                    en: "The app may have been modified. Check where it came from and install it again."
                )
            ))
        }

        if app.isQuarantined {
            var isBlocked = false
            if case .notRunning = facts.connection { isBlocked = true }
            items.append(Item(
                status: isBlocked ? .problem : .note,
                text: L10n.tr(ja: "検疫属性が付いています", en: "The app has the quarantine attribute"),
                advice: isBlocked
                    ? L10n.tr(
                        ja: "起動できないときは，入手元を確認したうえで，README の「インストール」にある xattr コマンドを実行してください．",
                        en: "If it does not open, check where it came from, then run the xattr command under Install in the README."
                    )
                    : nil
            ))
        } else {
            items.append(Item(status: .ok, text: L10n.tr(ja: "検疫属性なし", en: "No quarantine attribute")))
        }
        return items
    }

    private static func connectionItem(_ facts: DiagnosticFacts) -> Item {
        switch facts.connection {
        case .connected(let app) where app.version == facts.cliVersion:
            return Item(status: .ok, text: L10n.tr(ja: "起動中の QuickMemo に接続できます", en: "Connected to the running QuickMemo"))
        case .connected, .outdated:
            return Item(
                status: .problem,
                text: L10n.tr(ja: "起動中の QuickMemo の版が違います", en: "The running QuickMemo is a different version"),
                advice: L10n.tr(
                    ja: "QuickMemo を起動し直してください．保存がオフなら，先に必要なメモを書き出してください．",
                    en: "Restart QuickMemo. If saving is off, export the memos you need first."
                )
            )
        case .notRunning:
            return Item(
                status: .note,
                text: L10n.tr(ja: "QuickMemo は起動していません", en: "QuickMemo is not running"),
                advice: L10n.tr(
                    ja: "オートメーションの許可は，起動してから調べられます．", en: "Open it to check Automation permission."
                )
            )
        case .failed(let message):
            return Item(
                status: .problem,
                text: L10n.tr(ja: "QuickMemo に接続できません: \(message)", en: "Could not connect to QuickMemo: \(message)"),
                advice: L10n.tr(ja: "QuickMemo を起動し直してください．", en: "Restart QuickMemo.")
            )
        }
    }

    private static func privateItem(_ item: DiagnosticFacts.PrivateItem) -> Item {
        let mode = String(item.mode, radix: 8)
        guard !item.isPrivate else {
            return Item(status: .ok, text: "\(item.name): \(mode)", privateDetail: item.path)
        }
        guard item.isOwnedByUser else {
            return Item(
                status: .problem,
                text: L10n.tr(ja: "\(item.name): 別のユーザのものです", en: "\(item.name): owned by another user"),
                privateDetail: item.path
            )
        }
        return Item(
            status: .problem,
            text: L10n.tr(ja: "\(item.name): \(mode)（ほかのユーザが読める設定です）", en: "\(item.name): \(mode) (accessible to other users)"),
            privateDetail: item.path,
            advice: L10n.tr(
                ja: "上の場所の権限を \(String(item.expectedMode, radix: 8)) に変えてください．",
                en: "Change the permissions of the item above to \(String(item.expectedMode, radix: 8))."
            )
        )
    }

    private static func terminalItems(_ facts: DiagnosticFacts) -> [Item] {
        var items: [Item] = []
        if let terminal = facts.terminal {
            let isKnown = terminal.tmuxPane != nil || terminal.terminalKind != .other
            let name = terminal.tmuxPane == nil ? terminal.terminalKind.displayName : "tmux"
            items.append(Item(
                status: isKnown ? .ok : .note,
                text: isKnown
                    ? L10n.tr(ja: "このターミナル: \(name)", en: "This terminal: \(name)")
                    : L10n.tr(ja: "このターミナル: 判別できません", en: "This terminal: not recognized"),
                privateDetail: terminal.tmuxPane?.contextID ?? terminal.explicitContextID ?? terminal.fallbackContextID,
                advice: isKnown ? nil : L10n.tr(
                    ja: "⌘↩ は，入力欄に入れる代わりにクリップボードへコピーします．",
                    en: "⌘↩ copies to the clipboard instead of filling the input line."
                )
            ))
        }
        if facts.isInsideTmux, facts.terminal?.tmuxPane == nil {
            items.append(Item(
                status: .note,
                text: L10n.tr(ja: "tmux のペインを特定できません", en: "The tmux pane could not be identified"),
                advice: L10n.tr(
                    ja: "元のタブの代わりに，前面にあるタブのメモを使うことがあります．",
                    en: "The memo of the frontmost tab may be used instead of the original tab's."
                )
            ))
        }
        if case .connected(let app) = facts.connection {
            items += app.terminals.compactMap { permissionItem($0) }
        }
        return items
    }

    private static func permissionItem(_ terminal: AppDiagnostics.Terminal) -> Item? {
        let title = L10n.tr(ja: "オートメーションの許可（\(terminal.name)）: ", en: "Automation permission for \(terminal.name): ")
        switch terminal.permission {
        case .allowed:
            return Item(status: .ok, text: title + L10n.tr(ja: "あり", en: "allowed"))
        case .denied:
            return Item(
                status: .problem, text: title + L10n.tr(ja: "なし（エラー -1743）", en: "denied (error -1743)"),
                advice: AutomationPermission.recoverySteps(appName: terminal.name)
            )
        case .notAsked:
            return Item(
                status: .note, text: title + L10n.tr(ja: "未確認", en: "not asked yet"),
                advice: L10n.tr(
                    ja: "\(terminal.name) を前面に出してメモを開くと，macOS の確認が出ます．「許可」を選んでください．",
                    en: "Bring \(terminal.name) to the front and open a memo. When macOS asks, choose Allow."
                )
            )
        case .unknown:
            return Item(status: .note, text: title + L10n.tr(ja: "調べられません", en: "could not be checked"))
        case .notRunning:
            return nil
        }
    }
}
