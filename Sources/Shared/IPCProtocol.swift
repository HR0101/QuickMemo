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

    public init(
        terminalKind: TerminalKind,
        bundleIdentifier: String? = nil,
        explicitContextID: String? = nil,
        fallbackContextID: String? = nil,
        terminalHandle: String? = nil,
        ttyPath: String? = nil,
        label: String? = nil
    ) {
        self.terminalKind = terminalKind
        self.bundleIdentifier = bundleIdentifier
        self.explicitContextID = explicitContextID
        self.fallbackContextID = fallbackContextID
        self.terminalHandle = terminalHandle
        self.ttyPath = ttyPath
        self.label = label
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

    public init(
        contextID: String,
        label: String,
        charCount: Int,
        isOpen: Bool,
        isActive: Bool,
        colorTag: MemoColorTag = .none,
        pageCount: Int = 1,
        activePageIndex: Int = 0,
        isCollapsed: Bool = false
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
    case quit
    case ping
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
        self.context = context
    }
}

public struct IPCResponse: Codable, Sendable, Equatable {
    public var ok: Bool
    public var message: String?
    public var text: String?
    public var visible: Bool?
    public var pinned: Bool?
    public var contextID: String?
    public var label: String?
    public var exportPath: String?
    public var sessions: [SessionSummary]?

    public init(
        ok: Bool,
        message: String? = nil,
        text: String? = nil,
        visible: Bool? = nil,
        pinned: Bool? = nil,
        contextID: String? = nil,
        label: String? = nil,
        exportPath: String? = nil,
        sessions: [SessionSummary]? = nil
    ) {
        self.ok = ok
        self.message = message
        self.text = text
        self.visible = visible
        self.pinned = pinned
        self.contextID = contextID
        self.label = label
        self.exportPath = exportPath
        self.sessions = sessions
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
    public var text: String
    public var selectedLocation: Int
    public var selectedLength: Int
    public var scrollX: Double
    public var scrollY: Double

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
        self.selectedLocation = selectedLocation
        self.selectedLength = selectedLength
        self.scrollX = scrollX
        self.scrollY = scrollY
    }
}

public struct MemoSession: Sendable, Equatable {
    public static let maxPages = 5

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
        updatedAt: Date = Date()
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
    public mutating func addPage() -> Bool {
        guard pages.count < Self.maxPages else { return false }
        pages.append(MemoPage())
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

    public func markdownDocument() -> String {
        if pages.count == 1 {
            return pages[0].text
        }
        return pages.enumerated().map { idx, page in
            "## Page \(idx + 1)\n\n\(page.text)"
        }.joined(separator: "\n\n")
    }
}

public struct MemoSessionStore: Sendable {
    public private(set) var sessions: [String: MemoSession] = [:]
    public var activeContextID: String?

    public init() {}

    public func session(for contextID: String) -> MemoSession? {
        sessions[contextID]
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
                s.updatedAt = Date()
                sessions[key] = s
            }
        }
    }

    public func summaries() -> [SessionSummary] {
        sessions.values
            .filter { $0.isOpen || $0.totalCharCount > 0 }
            .sorted { lhs, rhs in
                if lhs.contextID == activeContextID { return true }
                if rhs.contextID == activeContextID { return false }
                return lhs.updatedAt > rhs.updatedAt
            }
            .map {
                SessionSummary(
                    contextID: $0.contextID,
                    label: $0.label,
                    charCount: $0.totalCharCount,
                    isOpen: $0.isOpen,
                    isActive: $0.contextID == activeContextID,
                    colorTag: $0.colorTag,
                    pageCount: $0.pages.count,
                    activePageIndex: $0.activePageIndex,
                    isCollapsed: $0.isCollapsed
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
    public static func parseActiveTab(from jsonData: Data) -> OrcaActiveTab? {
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

    public static func socketPath(uid: uid_t = getuid()) -> String {
        "\(socketDirectory(uid: uid))/ipc.sock"
    }
}

public enum CLIAction: Sendable, Equatable {
    case request(IPCRequest)
    case help
    case version
}

public struct CLIParseError: Error, LocalizedError, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

public enum CLIParser {
    public static let versionString = "0.3.0"

    public static func parse(
        arguments: [String],
        context: TerminalContextHint? = nil,
        stdinText: (() throws -> String)? = nil
    ) throws -> CLIAction {
        var replace = false
        var clear = false
        var toggle = false
        var hide = false
        var shouldPrint = false
        var shouldCopy = false
        var shouldList = false
        var shouldQuit = false
        var shouldExport = false
        var exportPath: String? = nil
        var readStdin = false
        var openAfterClear = false
        var allTabs = false
        var pinOverride: Bool? = nil
        var pageIndex: Int? = nil
        var colorTag: MemoColorTag? = nil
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

            switch arg {
            case "--":
                stopFlags = true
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
            case "--export":
                shouldExport = true
                if index + 1 < arguments.count && !arguments[index + 1].hasPrefix("-") {
                    index += 1
                    exportPath = arguments[index]
                }
            case "-", "--stdin":
                readStdin = true
            default:
                if arg.hasPrefix("-") && arg.count > 1 {
                    throw CLIParseError("Unknown option: \(arg). Run with --help for usage.")
                }
                textParts.append(arg)
            }
            index += 1
        }

        if shouldQuit {
            return .request(IPCRequest(command: .quit, context: context))
        }
        if shouldList {
            return .request(IPCRequest(command: .list, context: context))
        }
        if shouldExport {
            return .request(
                IPCRequest(command: .export, pageIndex: pageIndex, exportPath: exportPath, context: context)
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
                    context: context
                )
            )
        }

        if let pin = pinOverride, combinedText == nil, colorTag == nil, pageIndex == nil {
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
                context: context
            )
        )
    }

    private static func parsePageNumber(_ raw: String) throws -> Int {
        guard let num = Int(raw), num >= 1 && num <= MemoSession.maxPages else {
            throw CLIParseError("Invalid page number '\(raw)'. Expected 1..\(MemoSession.maxPages).")
        }
        return num
    }

    private static func parseColorTag(_ raw: String) throws -> MemoColorTag {
        guard let tag = MemoColorTag(rawValue: raw.lowercased()) else {
            throw CLIParseError("Unknown color '\(raw)'. Use: none, blue, green, amber, red, purple.")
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
              --export [path]    Export current tab's memo to a Markdown file
          -c, --clear            Clear current tab's memo (combine with -a/--all or -o)
          -o, --open             Open window when combined with --clear
          -t, --toggle           Toggle current tab's memo window visibility
          -H, --hide             Hide current tab's memo window (keeps memo in memory)
          -p, --print            Print current tab's memo text to stdout
          -y, --copy             Copy current tab's memo text to clipboard
          -l, --list             List tabs with active temporary memos
          -a, --all              Apply --clear to all tabs
              --pin              Keep current tab's memo window always on top
              --unpin            Disable always-on-top for current tab
              --no-focus         Open/update without stealing focus from terminal
          -,  --stdin            Read text from stdin and append to current tab's memo
          -q, --quit             Quit QuickMemo background app and discard all temporary memos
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
