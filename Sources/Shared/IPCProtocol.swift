import Darwin
import Foundation

public enum TerminalKind: String, Codable, Sendable {
    case ghostty
    case orca
    case terminalApp
    case iterm2
    case wezterm
    case warp
    case other

    public var displayName: String {
        switch self {
        case .ghostty: return "Ghostty"
        case .orca: return "Orca"
        case .terminalApp: return "Terminal"
        case .iterm2: return "iTerm2"
        case .wezterm: return "WezTerm"
        case .warp: return "Warp"
        case .other: return L10n.tr(ja: "その他", en: "Other")
        }
    }
}

public enum MemoColorTag: String, Codable, Sendable, CaseIterable {
    case none
    case blue
    case green
    case amber
    case red
    case purple

    public var displayName: String {
        switch self {
        case .none: return L10n.tr(ja: "標準", en: "Default")
        case .blue: return L10n.tr(ja: "青", en: "Blue")
        case .green: return L10n.tr(ja: "緑", en: "Green")
        case .amber: return L10n.tr(ja: "黄", en: "Amber")
        case .red: return L10n.tr(ja: "赤", en: "Red")
        case .purple: return L10n.tr(ja: "紫", en: "Purple")
        }
    }

    public func next() -> MemoColorTag {
        let all = MemoColorTag.allCases
        guard let idx = all.firstIndex(of: self) else { return .none }
        return all[(idx + 1) % all.count]
    }
}

public struct TerminalContextHint: Codable, Sendable, Equatable {
    public var terminalKind: TerminalKind
    public var bundleIdentifier: String?
    public var explicitContextID: String?
    public var fallbackContextID: String?
    public var terminalHandle: String?
    public var ttyPath: String?
    public var label: String?
    /// CLI を実行したフォルダ．
    public var workingDirectory: String?
    /// tmux の中で実行した場合の，そのペイン．ほかの項目は，外側のターミナルを表す．
    public var tmuxPane: TmuxPane?

    public init(
        terminalKind: TerminalKind,
        bundleIdentifier: String? = nil,
        explicitContextID: String? = nil,
        fallbackContextID: String? = nil,
        terminalHandle: String? = nil,
        ttyPath: String? = nil,
        label: String? = nil,
        workingDirectory: String? = nil,
        tmuxPane: TmuxPane? = nil
    ) {
        self.terminalKind = terminalKind
        self.bundleIdentifier = bundleIdentifier
        self.explicitContextID = explicitContextID
        self.fallbackContextID = fallbackContextID
        self.terminalHandle = terminalHandle
        self.ttyPath = ttyPath
        self.label = label
        self.workingDirectory = workingDirectory
        self.tmuxPane = tmuxPane
    }
}

public struct SessionRect: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

extension MemoSession {
    /// 一覧での順番．現在のタブを先頭に，後は新しい順に並べる．
    func isListed(before other: MemoSession, activeContextID: String?) -> Bool {
        let isActive = contextID == activeContextID
        guard isActive == (other.contextID == activeContextID) else { return isActive }
        return updatedAt > other.updatedAt
    }
}

public struct SessionSummary: Codable, Sendable, Equatable {
    public var contextID: String
    public var label: String
    public var charCount: Int
    public var isOpen: Bool
    public var isActive: Bool
    public var colorTag: MemoColorTag
    public var pageCount: Int
    public var activePageIndex: Int
    public var isCollapsed: Bool
    public var progress: PromptProgress?

    public init(
        contextID: String,
        label: String,
        charCount: Int,
        isOpen: Bool,
        isActive: Bool,
        colorTag: MemoColorTag = .none,
        pageCount: Int = 1,
        activePageIndex: Int = 0,
        isCollapsed: Bool = false,
        progress: PromptProgress? = nil
    ) {
        self.contextID = contextID
        self.label = label
        self.charCount = charCount
        self.isOpen = isOpen
        self.isActive = isActive
        self.colorTag = colorTag
        self.pageCount = pageCount
        self.activePageIndex = activePageIndex
        self.isCollapsed = isCollapsed
        self.progress = progress
    }

    /// 一覧に出す，文字数と指示の進み具合．
    public var details: String {
        ([L10n.charCount(charCount)] + [progress?.text()].compactMap { $0 }).joined(separator: L10n.tr(ja: "・", en: ", "))
    }
}

public enum MemoCommand: String, Codable, Sendable {
    case open
    case toggle
    case hide
    case clear
    case copy
    case print
    case setPin
    case list
    case export
    case archive
    case search
    case restore
    case undelete
    case quit
    case ping
    /// AI CLI が処理を始めたか終えたことを知らせる．
    case agent
    /// AI CLI が，自分のいるタブのメモを読む．
    case readForAI

    /// メモの文章を，コマンドを実行した側やファイル，クリップボードに渡すか．
    public var releasesText: Bool {
        switch self {
        case .print, .copy, .export, .archive, .readForAI: return true
        case .open, .toggle, .hide, .clear, .setPin, .list, .search, .restore, .undelete, .quit, .ping, .agent: return false
        }
    }

    /// 実行すると，メモを画面に出すか．`clear` は，消した後に加える文章があるときなど，表示も頼まれたときだけ出す．
    public func showsMemo(show: Bool?) -> Bool {
        switch self {
        case .open, .toggle, .restore, .undelete: return true
        case .clear: return show == true
        case .hide, .copy, .print, .setPin, .list, .export, .archive, .search, .quit, .ping, .agent, .readForAI: return false
        }
    }

    /// `--page` で，すでにあるページだけを指定できるか．`open` などは，なければページを作る．
    public var needsExistingPage: Bool {
        switch self {
        case .print, .copy, .export, .clear: return true
        case .open, .toggle, .hide, .setPin, .list, .archive, .search, .restore, .undelete, .quit, .ping, .agent, .readForAI:
            return false
        }
    }
}

/// 復元するメモが，タブの最大のページ数に入り切らないときの扱い．
public enum PageOverflow: String, Codable, Sendable {
    case refuse
    /// 入り切らないページを，最後のページの末尾に加える．
    case merge
    /// 入る分だけを移し，残りは復元前のメモに残す．
    case keepRest
}

public struct IPCRequest: Codable, Sendable, Equatable {
    public var command: MemoCommand
    public var text: String?
    public var replace: Bool
    public var focus: Bool
    public var pin: Bool?
    public var show: Bool?
    public var all: Bool?
    public var pageIndex: Int?
    public var color: MemoColorTag?
    public var exportPath: String?
    public var updatedSince: Date?
    public var excludeFromSaving: Bool?
    public var overflow: PageOverflow?
    /// タブに付ける名前．空なら，ターミナルが付けた名前に戻す．
    public var name: String?
    /// 開いた後にカーソルを置く位置．`text` の先頭からの UTF-16 の長さで表す．
    public var cursorOffset: Int?
    /// 状態を読み取るだけの問い合わせか．アプリの状態を変えず，`TabReport` で答える．
    public var isQuery: Bool?
    /// 問い合わせるタブの ID．省略すると，コマンドを実行したタブ．
    public var tabID: String?
    /// AI CLI の新しい状態．
    public var agentState: AgentActivity.State?
    public var context: TerminalContextHint?

    public init(
        command: MemoCommand,
        text: String? = nil,
        replace: Bool = false,
        focus: Bool = true,
        pin: Bool? = nil,
        show: Bool? = nil,
        all: Bool? = nil,
        pageIndex: Int? = nil,
        color: MemoColorTag? = nil,
        exportPath: String? = nil,
        updatedSince: Date? = nil,
        excludeFromSaving: Bool? = nil,
        overflow: PageOverflow? = nil,
        name: String? = nil,
        cursorOffset: Int? = nil,
        isQuery: Bool? = nil,
        tabID: String? = nil,
        agentState: AgentActivity.State? = nil,
        context: TerminalContextHint? = nil
    ) {
        self.command = command
        self.text = text
        self.replace = replace
        self.focus = focus
        self.pin = pin
        self.show = show
        self.all = all
        self.pageIndex = pageIndex
        self.color = color
        self.exportPath = exportPath
        self.updatedSince = updatedSince
        self.excludeFromSaving = excludeFromSaving
        self.overflow = overflow
        self.name = name
        self.cursorOffset = cursorOffset
        self.isQuery = isQuery
        self.tabID = tabID
        self.agentState = agentState
        self.context = context
    }
}

public struct IPCResponse: Codable, Sendable, Equatable {
    /// 知らないコマンドへの答え．以前の版のアプリも同じ文を返すため，変えない．
    public static let unknownRequestMessage = "Invalid IPC request"

    public var ok: Bool
    public var message: String?
    public var text: String?
    public var visible: Bool?
    public var pinned: Bool?
    public var contextID: String?
    public var label: String?
    public var exportPath: String?
    /// すべてのメモを書き出したときの，それぞれの場所．
    public var exportPaths: [String]?
    public var sessions: [SessionSummary]?
    public var searchResults: [MemoSearchResult]?
    /// 問い合わせへの答え．問い合わせに対応する前のアプリは，何も入れない．
    public var tabs: [TabReport]?
    /// `doctor` への答え．
    public var diagnostics: AppDiagnostics?
    /// プライバシーモードのため，メモを画面に出していない．
    public var hiddenForPrivacy: Bool?
    /// 利用者が QuickMemo を使っているため，画面を変えずにメモへ加えた．
    public var keptInBackground: Bool?

    public init(
        ok: Bool,
        message: String? = nil,
        text: String? = nil,
        visible: Bool? = nil,
        pinned: Bool? = nil,
        contextID: String? = nil,
        label: String? = nil,
        exportPath: String? = nil,
        exportPaths: [String]? = nil,
        sessions: [SessionSummary]? = nil,
        searchResults: [MemoSearchResult]? = nil,
        tabs: [TabReport]? = nil,
        diagnostics: AppDiagnostics? = nil,
        hiddenForPrivacy: Bool? = nil,
        keptInBackground: Bool? = nil
    ) {
        self.ok = ok
        self.message = message
        self.text = text
        self.visible = visible
        self.pinned = pinned
        self.contextID = contextID
        self.label = label
        self.exportPath = exportPath
        self.exportPaths = exportPaths
        self.sessions = sessions
        self.searchResults = searchResults
        self.tabs = tabs
        self.diagnostics = diagnostics
        self.hiddenForPrivacy = hiddenForPrivacy
        self.keptInBackground = keptInBackground
    }
}

public struct MemoBuffer: Sendable, Equatable {
    public private(set) var text: String
    public var isPinned: Bool

    public init(text: String = "", isPinned: Bool = true) {
        self.text = text
        self.isPinned = isPinned
    }

    public mutating func setText(_ newText: String) {
        text = newText
    }

    public mutating func applyText(_ incoming: String, replace: Bool) {
        if replace {
            text = incoming
            return
        }
        guard !incoming.isEmpty else { return }
        if text.isEmpty {
            text = incoming
        } else if text.hasSuffix("\n") {
            text += incoming
        } else {
            text += "\n" + incoming
        }
    }

    public mutating func clear() {
        text = ""
    }
}

public struct MemoPage: Sendable, Equatable {
    public let id: UUID
    public var text: String {
        didSet {
            // 入力や保存のたびに読まれるため，文章が変わったときだけ調べる．
            if text != oldValue {
                secret = SecretDetector.find(in: text)
            }
        }
    }
    /// 文章の中で見つかった，保存すると危険な情報．
    public private(set) var secret: SecretKind?
    public var selectedLocation: Int
    public var selectedLength: Int
    public var scrollX: Double
    public var scrollY: Double
    /// 閲覧モードでのスクロール位置．
    public var viewScrollY: Double = 0

    public init(
        id: UUID = UUID(),
        text: String = "",
        selectedLocation: Int = 0,
        selectedLength: Int = 0,
        scrollX: Double = 0,
        scrollY: Double = 0
    ) {
        self.id = id
        self.text = text
        secret = SecretDetector.find(in: text)
        self.selectedLocation = selectedLocation
        self.selectedLength = selectedLength
        self.scrollX = scrollX
        self.scrollY = scrollY
    }
}

public struct MemoSession: Sendable, Equatable {
    public static let maxPages = 5
    private static let maxNameLength = 60

    public let contextID: String
    public var label: String
    public var pages: [MemoPage]
    public var activePageIndex: Int
    public var isPinnedOnTop: Bool
    public var isOpen: Bool
    public var isCollapsed: Bool
    public var colorTag: MemoColorTag
    public var terminalHandle: String?
    public var frame: SessionRect?
    public var expandedHeight: Double?
    public var updatedAt: Date
    /// 機密情報を含むメモなど，保存が有効でもディスクに残さない．
    public var isExcludedFromSaving: Bool
    /// 秘密の情報を含んでいても保存してよいと，利用者が選んだか．
    public var allowsSecrets: Bool
    /// AI に見せないか．AI はどのコマンドも実行できるため，文章を渡すすべてのコマンドを断る．
    public var isHiddenFromAI: Bool
    /// Markdown を整形して表示する閲覧モードか．
    public var isViewMode: Bool
    /// iCloud Drive に書き出したファイルの名前．タブとの結び付きが変わっても引き継ぐ．
    public var cloudFileName: String?
    /// 最後に iCloud Drive へ書き出せた内容のダイジェスト．
    public var cloudDigest: String?
    /// 利用者がタブに付けた名前．ターミナルが付けた名前は label に残す．
    public var customName: String?
    /// 最後にターミナルへ送ったときの，Git の状態．
    public var sentState: GitState?
    /// タブで動いている AI CLI の状態．知らせがないか，AI CLI を終了したら nil．起動し直した後は分からないため，保存しない．
    public var agent: AgentActivity?

    public init(
        contextID: String,
        label: String = "Quick Memo",
        pages: [MemoPage] = [MemoPage()],
        activePageIndex: Int = 0,
        isPinnedOnTop: Bool = true,
        isOpen: Bool = false,
        isCollapsed: Bool = false,
        colorTag: MemoColorTag = .none,
        terminalHandle: String? = nil,
        frame: SessionRect? = nil,
        expandedHeight: Double? = nil,
        updatedAt: Date = Date(),
        isExcludedFromSaving: Bool = false,
        allowsSecrets: Bool = false,
        isHiddenFromAI: Bool = false,
        isViewMode: Bool = false,
        cloudFileName: String? = nil,
        cloudDigest: String? = nil,
        customName: String? = nil,
        sentState: GitState? = nil
    ) {
        self.contextID = contextID
        self.label = label
        self.pages = pages.isEmpty ? [MemoPage()] : pages
        self.activePageIndex = min(max(0, activePageIndex), self.pages.count - 1)
        self.isPinnedOnTop = isPinnedOnTop
        self.isOpen = isOpen
        self.isCollapsed = isCollapsed
        self.colorTag = colorTag
        self.terminalHandle = terminalHandle
        self.frame = frame
        self.expandedHeight = expandedHeight
        self.updatedAt = updatedAt
        self.isExcludedFromSaving = isExcludedFromSaving
        self.allowsSecrets = allowsSecrets
        self.isHiddenFromAI = isHiddenFromAI
        self.isViewMode = isViewMode
        self.cloudFileName = cloudFileName
        self.cloudDigest = cloudDigest
        self.customName = customName
        self.sentState = sentState
    }

    /// 画面や書き出しに使う，タブの名前．
    public var displayName: String {
        customName ?? label
    }

    /// 名前として使える 1 行の文字列にする．空なら nil．
    public static func normalizedName(_ raw: String) -> String? {
        let name = raw.components(separatedBy: .newlines.union(.controlCharacters)).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
            .prefix(maxNameLength)
        return name.isEmpty ? nil : String(name)
    }

    public var hasText: Bool {
        pages.contains { !$0.text.allSatisfy(\.isWhitespace) }
    }

    /// 最初に見つかった，保存すると危険な情報．
    public var detectedSecret: SecretKind? {
        pages.lazy.compactMap(\.secret).first
    }

    /// 秘密の情報を見つけたため，保存を止めているか．
    public var isBlockedBySecret: Bool {
        !allowsSecrets && detectedSecret != nil
    }

    /// 保存と検索の対象になるか．
    public var isSavable: Bool {
        !isExcludedFromSaving && !isBlockedBySecret && hasText
    }

    /// 別のメモのページを加える前に呼ぶ．片方だけが保存を許可されていたときは，合わせたメモを保存しない．
    public mutating func combineSecretPermission(with other: MemoSession) {
        let holders = [self, other].filter { $0.detectedSecret != nil }
        allowsSecrets = !holders.isEmpty && holders.allSatisfy(\.allowsSecrets)
    }

    /// 文章を消した後に呼ぶ．前に許可した情報がなくなれば，次に書く情報は改めて止める．
    public mutating func resetSecretPermission() {
        if detectedSecret == nil {
            allowsSecrets = false
        }
    }

    public var currentPage: MemoPage {
        get {
            let idx = min(max(0, activePageIndex), pages.count - 1)
            return pages[idx]
        }
        set {
            let idx = min(max(0, activePageIndex), pages.count - 1)
            pages[idx] = newValue
        }
    }

    public var totalCharCount: Int {
        pages.reduce(0) { $0 + $1.text.count }
    }

    public mutating func selectPage(oneBased: Int) {
        let clamped = min(max(1, oneBased), Self.maxPages)
        while pages.count < clamped {
            pages.append(MemoPage())
        }
        activePageIndex = clamped - 1
    }

    @discardableResult
    public mutating func addPage(text: String = "") -> Bool {
        guard pages.count < Self.maxPages else { return false }
        pages.append(MemoPage(text: text))
        activePageIndex = pages.count - 1
        updatedAt = Date()
        return true
    }

    @discardableResult
    public mutating func removeCurrentPage() -> UUID? {
        guard pages.count > 1 else { return nil }
        let removed = pages.remove(at: activePageIndex)
        activePageIndex = min(activePageIndex, pages.count - 1)
        updatedAt = Date()
        return removed.id
    }

    /// - Parameter pageNumber: 1 から数えたページ．省略すると，すべてのページ．
    public func markdownDocument(pageNumber: Int? = nil) -> String {
        if let pageNumber {
            return pages.indices.contains(pageNumber - 1) ? pages[pageNumber - 1].text : ""
        }
        let body = pages.count == 1 ? pages[0].text : pages.enumerated().map { idx, page in
            "## Page \(idx + 1)\n\n\(page.text)"
        }.joined(separator: "\n\n")
        // ターミナルが付けた名前は作業中に何度も変わるため，見出しには利用者が付けた名前だけを使う．
        guard let customName, hasText else { return body }
        return "# \(customName)\n\n\(body)"
    }
}

public struct MemoSessionStore: Sendable {
    public private(set) var sessions: [String: MemoSession] = [:]
    public var activeContextID: String?

    public init() {}

    public func session(for contextID: String) -> MemoSession? {
        sessions[contextID]
    }

    /// タブの切り替えに合わせて表示するメモがあるか．空のまま閉じたメモと，タブに結び付いていないメモは数えない．
    /// 特定のタブのものではないメモは，表示中だけ数える．ターミナルのタブに移ったときに隠すため．
    public var hasTabMemo: Bool {
        sessions.contains { contextID, session in
            guard !MemoArchiver.isDetached(contextID), session.isOpen || session.hasText else { return false }
            return !MemoArchiver.isTabIndependent(contextID) || contextID == activeContextID
        }
    }

    @discardableResult
    public mutating func ensureSession(contextID: String, label: String? = nil) -> MemoSession {
        if var existing = sessions[contextID] {
            if let label, !label.isEmpty {
                existing.label = label
            }
            sessions[contextID] = existing
            return existing
        }
        let created = MemoSession(
            contextID: contextID,
            label: (label?.isEmpty == false) ? label! : "Quick Memo"
        )
        sessions[contextID] = created
        return created
    }

    public mutating func updateSession(_ session: MemoSession) {
        sessions[session.contextID] = session
    }

    public enum AttachResult: Sendable, Equatable {
        case attached
        /// 入り切らないページを，元のメモに残した．
        case partlyAttached(remaining: Int)
        case notFound
        case tooManyPages

        public var isAttached: Bool {
            switch self {
            case .attached, .partlyAttached: return true
            case .notFound, .tooManyPages: return false
            }
        }
    }

    /// 終了したターミナルのタブからメモを切り離し，新しい ID を返す．同じ ID が別のタブに再利用されても，
    /// そのタブに表示や送信をしないようにする．空のメモは残さず nil を返す．
    @discardableResult
    public mutating func detachSession(_ contextID: String) -> String? {
        guard !MemoArchiver.isTabIndependent(contextID), let source = sessions[contextID] else { return nil }
        sessions[contextID] = nil
        guard source.hasText else { return nil }
        let detachedID = MemoArchiver.makeDetachedID()
        sessions[detachedID] = MemoSession(
            contextID: detachedID,
            label: source.label,
            pages: source.pages,
            activePageIndex: source.activePageIndex,
            isPinnedOnTop: source.isPinnedOnTop,
            isOpen: source.isOpen,
            isCollapsed: source.isCollapsed,
            colorTag: source.colorTag,
            frame: source.frame,
            expandedHeight: source.expandedHeight,
            updatedAt: source.updatedAt,
            isExcludedFromSaving: source.isExcludedFromSaving,
            allowsSecrets: source.allowsSecrets,
            isHiddenFromAI: source.isHiddenFromAI,
            isViewMode: source.isViewMode,
            cloudFileName: source.cloudFileName,
            cloudDigest: source.cloudDigest,
            customName: source.customName
        )
        return detachedID
    }

    /// 新しい順に並べた，タブから切り離されたメモ．
    public var detachedSessions: [MemoSession] {
        sessions.values
            .filter { MemoArchiver.isDetached($0.contextID) && $0.hasText }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public mutating func removeSession(_ contextID: String) {
        sessions[contextID] = nil
    }

    /// 終わったメモを空の 1 ページに戻して閉じる．
    /// タブは使い続けるため，色や最前面表示に加え，「保存しない」と「AI に見せない」の指定も残す．
    public mutating func resetSession(_ contextID: String) {
        guard var existing = sessions[contextID] else { return }
        existing.pages = [MemoPage()]
        existing.activePageIndex = 0
        existing.allowsSecrets = false
        existing.isOpen = false
        existing.isViewMode = false
        existing.cloudFileName = nil
        existing.cloudDigest = nil
        existing.sentState = nil
        existing.updatedAt = Date()
        sessions[contextID] = existing
    }

    /// メモの内容は変わらないため，更新日時は変えない．
    public mutating func setSentState(_ state: GitState?, for contextID: String) {
        sessions[contextID]?.sentState = state
    }

    /// メモの内容は変わらないため，更新日時は変えない．メモを開いたことのないタブでは何もしない．
    public mutating func setAgentState(_ state: AgentActivity.State, for contextID: String, at date: Date = Date()) {
        sessions[contextID]?.agent = state == .idle ? nil : AgentActivity(state: state, since: date)
    }

    public mutating func removeSentStates() {
        for contextID in sessions.keys {
            sessions[contextID]?.sentState = nil
        }
    }

    public mutating func setCloudFileName(_ name: String?, for contextID: String) {
        sessions[contextID]?.cloudFileName = name
        sessions[contextID]?.cloudDigest = nil
    }

    /// 書き込みを待つ間にタブとの結び付きが変わることがあるため，ファイル名で探す．
    public mutating func setCloudDigest(_ digest: String, forFile name: String) {
        for (contextID, session) in sessions where session.cloudFileName == name {
            sessions[contextID]?.cloudDigest = digest
        }
    }

    public mutating func updateLabel(_ label: String?, for contextID: String) {
        guard let label, !label.isEmpty, var existing = sessions[contextID] else { return }
        existing.label = label
        sessions[contextID] = existing
    }

    public mutating func setOpen(_ isOpen: Bool, for contextID: String) {
        guard var existing = sessions[contextID] else { return }
        existing.isOpen = isOpen
        existing.updatedAt = Date()
        sessions[contextID] = existing
    }

    public mutating func applyText(_ text: String, replace: Bool, for contextID: String) {
        var existing = ensureSession(contextID: contextID)
        var buf = MemoBuffer(text: existing.currentPage.text, isPinned: existing.isPinnedOnTop)
        buf.applyText(text, replace: replace)
        existing.currentPage.text = buf.text
        existing.updatedAt = Date()
        sessions[contextID] = existing
    }

    public mutating func clearSession(for contextID: String) {
        guard var existing = sessions[contextID] else { return }
        existing.currentPage.text = ""
        existing.currentPage.selectedLocation = 0
        existing.currentPage.selectedLength = 0
        existing.resetSecretPermission()
        existing.isViewMode = false
        existing.updatedAt = Date()
        sessions[contextID] = existing
    }

    public mutating func clearAllSessions() {
        for key in sessions.keys {
            if var s = sessions[key] {
                for i in s.pages.indices {
                    s.pages[i].text = ""
                    s.pages[i].selectedLocation = 0
                    s.pages[i].selectedLength = 0
                }
                s.allowsSecrets = false
                s.isViewMode = false
                s.updatedAt = Date()
                sessions[key] = s
            }
        }
    }

    public func summaries() -> [SessionSummary] {
        sessions.values
            .filter { $0.isOpen || $0.totalCharCount > 0 }
            .sorted { $0.isListed(before: $1, activeContextID: activeContextID) }
            .map {
                SessionSummary(
                    contextID: $0.contextID,
                    label: $0.displayName,
                    charCount: $0.totalCharCount,
                    isOpen: $0.isOpen,
                    isActive: $0.contextID == activeContextID,
                    colorTag: $0.colorTag,
                    pageCount: $0.pages.count,
                    activePageIndex: $0.activePageIndex,
                    isCollapsed: $0.isCollapsed,
                    progress: PromptProgress(session: $0)
                )
            }
    }
}

public struct OrcaActiveTab: Sendable, Equatable {
    public let worktreeID: String
    public let tabID: String
    public let title: String
    public let activeTerminalHandle: String?

    public init(worktreeID: String, tabID: String, title: String, activeTerminalHandle: String? = nil) {
        self.worktreeID = worktreeID
        self.tabID = tabID
        self.title = title
        self.activeTerminalHandle = activeTerminalHandle
    }
}

public enum OrcaLayoutParser {
    /// `orca worktree ps --json` の出力から，画面に表示中のワークスペースの ID を取り出す．
    public static func parseActiveWorktreeID(from jsonData: Data) -> String? {
        guard
            let rootObj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
            let ok = rootObj["ok"] as? Bool, ok,
            let result = rootObj["result"] as? [String: Any],
            let worktrees = result["worktrees"] as? [[String: Any]]
        else {
            return nil
        }
        return worktrees.first { $0["isActive"] as? Bool == true }?["worktreeId"] as? String
    }

    /// - Parameter worktreeID: 指定すると，そのワークスペースのタブだけを対象にする．
    public static func parseActiveTab(from jsonData: Data, worktreeID targetID: String? = nil) -> OrcaActiveTab? {
        guard
            let rootObj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
            let ok = rootObj["ok"] as? Bool, ok,
            let result = rootObj["result"] as? [String: Any],
            let layouts = result["visualLayouts"] as? [[String: Any]]
        else {
            return nil
        }

        for layout in layouts {
            let worktreeID = layout["worktreeId"] as? String ?? ""
            if let targetID, worktreeID != targetID { continue }
            guard let rootNode = layout["root"] as? [String: Any] else { continue }
            if let found = findActiveTabInNode(rootNode, worktreeID: worktreeID) {
                return found
            }
        }
        return nil
    }

    private static func findActiveTabInNode(_ node: [String: Any], worktreeID: String) -> OrcaActiveTab? {
        let nodeType = node["type"] as? String ?? ""
        if nodeType == "group", let activeTabID = node["activeTabId"] as? String, !activeTabID.isEmpty {
            let tabs = node["tabs"] as? [[String: Any]] ?? []
            let tabDict = tabs.first(where: { ($0["tabId"] as? String) == activeTabID })
            let title = tabDict?["title"] as? String ?? "Orca"
            let activeLeafID = tabDict?["activeLeafId"] as? String
            let handle = (tabDict?["panes"] as? [String: Any]).flatMap {
                findTerminalHandle(in: $0, preferredLeafID: activeLeafID)
            }
            return OrcaActiveTab(
                worktreeID: worktreeID,
                tabID: activeTabID,
                title: title,
                activeTerminalHandle: handle
            )
        }
        if let first = node["first"] as? [String: Any], let found = findActiveTabInNode(first, worktreeID: worktreeID) {
            return found
        }
        if let second = node["second"] as? [String: Any], let found = findActiveTabInNode(second, worktreeID: worktreeID) {
            return found
        }
        return nil
    }

    private static func findTerminalHandle(in paneNode: [String: Any], preferredLeafID: String?) -> String? {
        let paneType = paneNode["type"] as? String ?? ""
        if paneType == "terminal" {
            let leafID = paneNode["leafId"] as? String
            let isActive = paneNode["active"] as? Bool ?? false
            let handle = paneNode["handle"] as? String
            if let preferredLeafID, leafID == preferredLeafID {
                return handle
            }
            if preferredLeafID == nil && isActive {
                return handle
            }
            return nil
        }
        if let first = paneNode["first"] as? [String: Any],
           let found = findTerminalHandle(in: first, preferredLeafID: preferredLeafID)
        {
            return found
        }
        if let second = paneNode["second"] as? [String: Any],
           let found = findTerminalHandle(in: second, preferredLeafID: preferredLeafID)
        {
            return found
        }
        return nil
    }
}

public enum QuickMemoPaths {
    public static func socketDirectory(uid: uid_t = getuid()) -> String {
        "/tmp/quick-memo-\(uid)"
    }

    /// 保存したメモとテンプレートの置き場所．
    public static func dataDirectory() -> URL {
        if let override = ProcessInfo.processInfo.environment["QUICK_MEMO_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/QuickMemo", isDirectory: true)
    }

    public static func socketPath(uid: uid_t = getuid()) -> String {
        "\(socketDirectory(uid: uid))/ipc.sock"
    }
}

/// 設定に対して行うこと．
public enum ConfigTask: String, Sendable, CaseIterable {
    case show
    case validate
    case export
}

public enum CLIAction: Sendable, Equatable {
    case request(IPCRequest)
    /// 状態を読み取るだけの操作．QuickMemo が起動していなくても，起動しない．
    case query(IPCRequest, format: QueryFormat)
    /// フックからの知らせ．起動していなければ何もせず，成功したときは何も表示しない．
    case notify(IPCRequest)
    /// AI CLI がメモを読む．QuickMemo が起動していなくても，起動しない．
    case readForAI(IPCRequest)
    case listTemplates(asJSON: Bool = false)
    /// 現在のページの本文を request で取得し，テンプレートとして保存する．
    case saveTemplate(name: String, overwrite: Bool, request: IPCRequest)
    case deleteTemplate(name: String)
    /// QuickMemo の状態を調べる．
    case diagnose(copies: Bool)
    case config(ConfigTask, asJSON: Bool)
    case completions(CompletionShell)
    case help
    case version
}

public enum QueryFormat: Sendable, Equatable {
    case json
    /// 人が読む短い 1 行．
    case statusLine
}

public struct CLIParseError: Error, LocalizedError, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

public enum CLIParser {
    public static let versionString = "0.16.1"
    public static let jsonOption = "--json"
    public static let agentOption = "--agent"
    static let doctorCommand = "doctor"
    static let configCommand = "config"
    /// `--tab` で，最後に使ったタブを指す名前．
    public static let activeTabName = "active"

    private static func configAction(_ arguments: [String]) -> CLIAction? {
        guard arguments.first == configCommand else { return nil }
        switch arguments.dropFirst() {
        case [], [ConfigTask.show.rawValue]: return .config(.show, asJSON: false)
        case [jsonOption], [ConfigTask.show.rawValue, jsonOption]: return .config(.show, asJSON: true)
        case [ConfigTask.validate.rawValue]: return .config(.validate, asJSON: false)
        case [ConfigTask.export.rawValue]: return .config(.export, asJSON: false)
        default: return nil
        }
    }

    public static func parse(
        arguments: [String],
        context: TerminalContextHint? = nil,
        now: Date = Date(),
        expandedTemplate: ((String) throws -> ExpandedTemplate)? = nil,
        stdinText: (() throws -> String)? = nil
    ) throws -> CLIAction {
        // ほかの文字が続くときは，これまでどおりメモに書く文章として扱う．
        if arguments == [doctorCommand] { return .diagnose(copies: false) }
        if arguments == [doctorCommand, "--copy"] { return .diagnose(copies: true) }
        if let config = configAction(arguments) { return config }

        var findQuery: String? = nil
        var updatedSince: Date? = nil
        var shouldRestore = false
        var restoreID: String? = nil
        var overflow: PageOverflow? = nil
        var shouldUndelete = false
        var excludeFromSaving: Bool? = nil
        var templateName: String? = nil
        var saveTemplateName: String? = nil
        var deleteTemplateName: String? = nil
        var shouldListTemplates = false
        var replace = false
        var clear = false
        var toggle = false
        var hide = false
        var shouldPrint = false
        var shouldCopy = false
        var shouldList = false
        var shouldShowStatus = false
        var asJSON = false
        var tabID: String? = nil
        var shouldQuit = false
        var shouldExport = false
        var shouldArchive = false
        var exportPath: String? = nil
        var readStdin = false
        var openAfterClear = false
        var allTabs = false
        var pinOverride: Bool? = nil
        var pageIndex: Int? = nil
        var colorTag: MemoColorTag? = nil
        var name: String? = nil
        var focus = true
        var textParts: [String] = []
        var stopFlags = false

        var index = 0
        while index < arguments.count {
            let arg = arguments[index]
            if stopFlags {
                textParts.append(arg)
                index += 1
                continue
            }

            if arg.hasPrefix("--page=") {
                let raw = String(arg.dropFirst("--page=".count))
                pageIndex = try parsePageNumber(raw)
                index += 1
                continue
            }
            if arg.hasPrefix("--name=") {
                name = String(arg.dropFirst("--name=".count))
                index += 1
                continue
            }
            if arg.hasPrefix("--color=") {
                let raw = String(arg.dropFirst("--color=".count))
                colorTag = try parseColorTag(raw)
                index += 1
                continue
            }
            if arg.hasPrefix("--export=") {
                shouldExport = true
                exportPath = String(arg.dropFirst("--export=".count))
                index += 1
                continue
            }

            func value(_ description: String) throws -> String {
                index += 1
                guard index < arguments.count else {
                    throw CLIParseError("\(arg) requires \(description)")
                }
                return arguments[index]
            }

            switch arg {
            case "--":
                stopFlags = true
            case "-f", "--find":
                findQuery = try value("search text")
            case "--since":
                let raw = try value("a period or date (e.g. 7d, 12h, 2026-12-27)")
                guard let date = SinceParser.parse(raw, now: now) else {
                    throw CLIParseError("Invalid --since '\(raw)'. Use e.g. 7d, 12h, or 2026-12-27.")
                }
                updatedSince = date
            case "--restore":
                shouldRestore = true
                if index + 1 < arguments.count && !arguments[index + 1].hasPrefix("-") {
                    index += 1
                    restoreID = arguments[index]
                }
            case "--merge", "--keep-rest":
                let choice: PageOverflow = arg == "--merge" ? .merge : .keepRest
                guard overflow == nil || overflow == choice else {
                    throw CLIParseError(L10n.tr(
                        ja: "--merge と --keep-rest は，どちらか 1 つだけを指定してください", en: "Use either --merge or --keep-rest, not both."
                    ))
                }
                overflow = choice
            case "--undelete":
                shouldUndelete = true
            case "--no-save":
                excludeFromSaving = true
            case "--allow-save":
                excludeFromSaving = false
            case "--template":
                templateName = try value("a template name")
            case "--templates":
                shouldListTemplates = true
            case "--save-template":
                saveTemplateName = try value("a template name")
            case "--delete-template":
                deleteTemplateName = try value("a template name")
            case agentOption:
                let name = try value("running, done, or idle")
                guard let state = AgentActivity.State(rawValue: name) else {
                    throw CLIParseError(L10n.tr(
                        ja: "状態「\(name)」は使えません．running，done，idle のどれかを指定してください",
                        en: "Unknown state '\(name)'. Use running, done, or idle."
                    ))
                }
                // フックは，続く引数や標準入力で詳しい情報を渡すことがある．メモに書く文章ではないため，読まない．
                return .notify(IPCRequest(command: .agent, focus: false, agentState: state, context: context))
            case "--for-ai":
                guard arguments.count == 1 else {
                    throw CLIParseError("\(arg) prints the whole memo of the current tab. It takes no text or other options.")
                }
                return .readForAI(IPCRequest(command: .readForAI, focus: false, context: context))
            case "--completions":
                let name = try value("zsh, bash, or fish")
                guard let shell = CompletionShell(rawValue: name) else {
                    throw CLIParseError(L10n.tr(
                        ja: "シェル「\(name)」は使えません．zsh，bash，fish のどれかを指定してください",
                        en: "Unknown shell '\(name)'. Use zsh, bash, or fish."
                    ))
                }
                return .completions(shell)
            case "-h", "--help":
                return .help
            case "-v", "--version":
                return .version
            case "-r", "--replace":
                replace = true
            case "-c", "--clear":
                clear = true
            case "-o", "--open":
                openAfterClear = true
            case "-t", "--toggle":
                toggle = true
            case "-H", "--hide":
                hide = true
            case "-p", "--print":
                shouldPrint = true
            case "-y", "--copy":
                shouldCopy = true
            case "-l", "--list":
                shouldList = true
            case "--status":
                shouldShowStatus = true
            case jsonOption:
                asJSON = true
            case "--tab":
                tabID = try value("a tab ID from --list --json, or \(activeTabName)")
            case "-a", "--all":
                allTabs = true
            case "-q", "--quit":
                shouldQuit = true
            case "--pin":
                pinOverride = true
            case "--unpin":
                pinOverride = false
            case "--no-focus":
                focus = false
            case "--page":
                index += 1
                guard index < arguments.count else {
                    throw CLIParseError("--page requires a number (1-\(MemoSession.maxPages))")
                }
                pageIndex = try parsePageNumber(arguments[index])
            case "--color":
                index += 1
                guard index < arguments.count else {
                    throw CLIParseError("--color requires one of: none, blue, green, amber, red, purple")
                }
                colorTag = try parseColorTag(arguments[index])
            case "--name":
                index += 1
                guard index < arguments.count, !arguments[index].hasPrefix("-") else {
                    throw CLIParseError("--name requires a name. Use --name \"\" to go back to the terminal's name.")
                }
                name = arguments[index]
            case "--export":
                shouldExport = true
                if index + 1 < arguments.count && !arguments[index + 1].hasPrefix("-") {
                    index += 1
                    exportPath = arguments[index]
                }
            case "--done":
                shouldArchive = true
            case "-", "--stdin":
                readStdin = true
            default:
                if arg.hasPrefix("-") && arg.count > 1 {
                    throw CLIParseError(L10n.tr(
                        ja: "オプション「\(arg)」はありません．--help で使い方を確認してください",
                        en: "Unknown option: \(arg). Run with --help for usage."
                    ))
                }
                textParts.append(arg)
            }
            index += 1
        }

        // アプリの作業フォルダは違う場所なので，コマンドを実行したフォルダからの場所として渡す．
        if let path = exportPath, !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~"),
           let folder = context?.workingDirectory
        {
            exportPath = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(path).standardizedFileURL.path
        }

        guard overflow == nil || shouldRestore else {
            throw CLIParseError("--merge and --keep-rest work only with --restore.")
        }

        if asJSON || shouldShowStatus || tabID != nil {
            guard textParts.isEmpty, !readStdin else {
                throw CLIParseError("--json, --status, and --tab only read memos. They take no text.")
            }
            if shouldListTemplates { return .listTemplates(asJSON: true) }
            let command: MemoCommand
            if shouldList {
                command = .list
            } else if findQuery != nil || updatedSince != nil {
                command = .search
            } else if shouldShowStatus || shouldPrint {
                command = .print
            } else {
                throw CLIParseError("--json works with --list, --status, --print, --find, and --templates.")
            }
            guard tabID == nil || command == .print else {
                throw CLIParseError("--tab works with --status and --print.")
            }
            guard asJSON || shouldShowStatus else {
                throw CLIParseError("Add --json to use --tab with --print.")
            }
            return .query(
                IPCRequest(
                    command: command,
                    text: command == .search ? findQuery ?? "" : nil,
                    focus: false,
                    // 状態だけを求めるときは，文章を渡さない．
                    show: command == .print ? shouldPrint : nil,
                    pageIndex: shouldPrint ? pageIndex : nil,
                    updatedSince: updatedSince,
                    isQuery: true,
                    tabID: tabID,
                    context: context
                ),
                format: asJSON ? .json : .statusLine
            )
        }

        if shouldQuit {
            return .request(IPCRequest(command: .quit, context: context))
        }
        if shouldList {
            return .request(IPCRequest(command: .list, context: context))
        }
        if shouldListTemplates {
            return .listTemplates()
        }
        if let deleteTemplateName {
            return .deleteTemplate(name: deleteTemplateName)
        }
        if let saveTemplateName {
            return .saveTemplate(
                name: saveTemplateName,
                overwrite: replace,
                request: IPCRequest(command: .print, pageIndex: pageIndex, context: context)
            )
        }
        if findQuery != nil || updatedSince != nil {
            return .request(
                IPCRequest(
                    command: .search, text: findQuery ?? "", focus: false, updatedSince: updatedSince, context: context
                )
            )
        }
        if shouldRestore {
            return .request(
                IPCRequest(command: .restore, text: restoreID, focus: focus, overflow: overflow, context: context)
            )
        }
        if shouldUndelete {
            guard textParts.isEmpty, pageIndex == nil, templateName == nil, !readStdin else {
                throw CLIParseError("--undelete brings back the last deleted memo. It takes no text, page, or template.")
            }
            return .request(IPCRequest(command: .undelete, focus: focus, context: context))
        }
        if shouldArchive {
            guard textParts.isEmpty, pageIndex == nil, templateName == nil, !readStdin else {
                throw CLIParseError("--done appends and clears the whole memo. It takes no text, page, or template.")
            }
            return .request(IPCRequest(command: .archive, focus: false, context: context))
        }
        if shouldExport {
            guard !allTabs || pageIndex == nil else {
                throw CLIParseError("--page cannot be combined with --export --all.")
            }
            return .request(
                IPCRequest(
                    command: .export, all: allTabs ? true : nil, pageIndex: pageIndex, exportPath: exportPath, context: context
                )
            )
        }
        if hide {
            return .request(IPCRequest(command: .hide, context: context))
        }
        if shouldPrint {
            return .request(IPCRequest(command: .print, pageIndex: pageIndex, context: context))
        }
        if shouldCopy {
            return .request(IPCRequest(command: .copy, pageIndex: pageIndex, context: context))
        }

        var combinedText: String? = textParts.isEmpty ? nil : textParts.joined(separator: " ")
        var cursorOffset: Int?
        if let templateName {
            let template = try expandedTemplate?(templateName) ?? ExpandedTemplate(text: "")
            // テンプレートは先頭に置くため，位置はそのまま使える．
            cursorOffset = template.cursorOffset
            combinedText = [template.text, combinedText].compactMap { $0 }.joined(separator: "\n")
        }
        if readStdin {
            let piped = try stdinText?() ?? ""
            let trimmedTrailingNewline = piped.hasSuffix("\n") ? String(piped.dropLast()) : piped
            if !trimmedTrailingNewline.isEmpty {
                if let existing = combinedText, !existing.isEmpty {
                    combinedText = existing + "\n" + trimmedTrailingNewline
                } else {
                    combinedText = trimmedTrailingNewline
                }
            }
        }

        if clear {
            if let text = combinedText, !text.isEmpty {
                return .request(
                    IPCRequest(
                        command: .open,
                        text: text,
                        replace: true,
                        focus: focus,
                        pin: pinOverride,
                        show: true,
                        pageIndex: pageIndex,
                        color: colorTag,
                        excludeFromSaving: excludeFromSaving,
                        name: name,
                        cursorOffset: cursorOffset,
                        context: context
                    )
                )
            }
            return .request(
                IPCRequest(
                    command: .clear,
                    focus: focus,
                    pin: pinOverride,
                    show: openAfterClear,
                    all: allTabs,
                    pageIndex: pageIndex,
                    context: context
                )
            )
        }

        if toggle {
            return .request(
                IPCRequest(
                    command: .toggle,
                    text: combinedText,
                    replace: replace,
                    focus: focus,
                    pin: pinOverride,
                    pageIndex: pageIndex,
                    color: colorTag,
                    excludeFromSaving: excludeFromSaving,
                    name: name,
                    cursorOffset: cursorOffset,
                    context: context
                )
            )
        }

        if let pin = pinOverride, combinedText == nil, colorTag == nil, pageIndex == nil, excludeFromSaving == nil,
           name == nil
        {
            return .request(
                IPCRequest(command: .setPin, focus: focus, pin: pin, context: context)
            )
        }

        return .request(
            IPCRequest(
                command: .open,
                text: combinedText,
                replace: replace,
                focus: focus,
                pin: pinOverride,
                pageIndex: pageIndex,
                color: colorTag,
                excludeFromSaving: excludeFromSaving,
                name: name,
                cursorOffset: cursorOffset,
                context: context
            )
        )
    }

    private static func parsePageNumber(_ raw: String) throws -> Int {
        guard let num = Int(raw), num >= 1 && num <= MemoSession.maxPages else {
            throw CLIParseError(L10n.tr(
                ja: "ページ番号「\(raw)」は使えません．1〜\(MemoSession.maxPages) を指定してください",
                en: "Invalid page number '\(raw)'. Expected 1..\(MemoSession.maxPages)."
            ))
        }
        return num
    }

    private static func parseColorTag(_ raw: String) throws -> MemoColorTag {
        guard let tag = MemoColorTag(rawValue: raw.lowercased()) else {
            throw CLIParseError(L10n.tr(
                ja: "色「\(raw)」は使えません．none，blue，green，amber，red，purple のどれかを指定してください",
                en: "Unknown color '\(raw)'. Use: none, blue, green, amber, red, purple."
            ))
        }
        return tag
    }

    public static func helpText(programName: String = "memo") -> String {
        """
        QuickMemo \(versionString) - Per-tab temporary floating memo window for AI CLI workflows

        Usage:
          \(programName) [options] [text...]
          !\(programName) [options] [text...]   (inside Claude Code / Codex / Gemini CLI)

        Options:
          -r, --replace          Replace current page instead of appending text
              --page <1..5>      Target sub-page (1..5) in the current terminal tab
              --color <name>     Set tab color tag (none, blue, green, amber, red, purple)
              --name <text>      Name this tab in QuickMemo (use "" to go back to the terminal's name)
              --export [path]    Export current tab's memo to a Markdown file (with -a: every tab's, to a folder)
              --done             Append current tab's memo to your note folder, then clear it
          -c, --clear            Clear current tab's memo (combine with -a/--all or -o)
          -o, --open             Open window when combined with --clear
          -t, --toggle           Toggle current tab's memo window visibility
          -H, --hide             Hide current tab's memo window (keeps memo in memory)
          -p, --print            Print current tab's memo text to stdout
          -y, --copy             Copy current tab's memo text to clipboard
          -l, --list             List tabs with active temporary memos
          -a, --all              Apply --clear or --export to all tabs
              --status           Print current tab's open and completed task counts (nothing without a memo)
              --json             Print JSON with --list, --status, --print, --find, or --templates
              --agent <state>    Tell QuickMemo that the AI CLI in this tab is running, done, or idle (for hooks)
              --for-ai           Print every page of current tab's memo for an AI CLI
                                 (refused if the tab is unknown or the memo is hidden from AI)
              --tab <id>         With --status or --print --json: another tab, or "active" for the last used one
          -f, --find <text>      Search saved memos by title and text (requires saving to be on)
              --since <when>     Only memos updated since e.g. 7d, 12h, or 2026-12-27
              --restore [id]     Move a restored memo into the current tab (default: most recent)
              --merge            With --restore: append pages over the 5-page limit to the last page
              --keep-rest        With --restore: move only the pages that fit and keep the rest saved
              --undelete         Bring back the last cleared or deleted memo, until QuickMemo quits
              --no-save          Keep current tab's memo off the disk until QuickMemo quits
              --allow-save       Let current tab's memo be saved again
              --template <name>  Insert a prompt template into the current page
                                 ({{cwd}}, {{branch}}, {{git_status}}, {{git_diff_stat}}, {{clipboard}},
                                 {{date}}, and {{time}} are filled in; $CURSOR sets the cursor)
              --templates        List prompt templates
              --save-template <name>    Save the current page as a template (-r to overwrite)
              --delete-template <name>  Delete a template
              --pin              Keep current tab's memo window always on top
              --unpin            Disable always-on-top for current tab
              --no-focus         Open/update without stealing focus from terminal
          -, --stdin             Read text from stdin and append to current tab's memo
          doctor                 Check permissions, the connection, and this terminal (--copy: copy without private details)
          config                 Show the settings (--json for other tools)
          config validate        Check the settings for values that cannot be used
          config export          Print the changed settings as a property list for "defaults import"
          -q, --quit             Quit QuickMemo (discards all memos unless saving is on)
              --completions <shell>    Print a completion script for zsh, bash, or fish
          -h, --help             Show this help message
          -v, --version          Show version

        Examples:
          !\(programName)
          !\(programName) --page 2 \(L10n.tr(ja: "調査ログ", en: "investigation log"))
          !\(programName) --color blue \(L10n.tr(ja: "PR確認ポイント", en: "check PR diff"))
          !\(programName) --export
          !\(programName) -l
          !\(programName) -q
        """
    }
}
