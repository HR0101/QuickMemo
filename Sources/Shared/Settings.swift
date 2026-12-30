import Foundation

/// 設定を保存するときの名前．
public enum SettingKeys {
    public static let opacity = "QuickMemo.opacity"
    public static let hotkey = "QuickMemo.hotkey"
    /// v0.10.0 までの，4 つの選択肢から選ぶ設定．
    public static let legacyHotkeyPreset = "QuickMemo.hotkeyPreset"
    public static let quickExportDirectory = "QuickMemo.quickExportDirectory"
    public static let memoRetentionDays = "QuickMemo.memoRetentionDays"
    public static let privacyMode = "QuickMemo.privacyMode"
    public static let hidesOnLock = "QuickMemo.hidesOnLock"
    public static let excludeFromCapture = "QuickMemo.excludeFromCapture"
    public static let noteFolder = "QuickMemo.noteFolder"
    public static let noteDestination = "QuickMemo.noteDestination"
    public static let addsNoteMetadata = "QuickMemo.addsNoteMetadata"
    /// v0.7.0 以前の「タブを閉じたら自動で追記」の設定．
    public static let archivesClosedTabs = "QuickMemo.archivesClosedTabs"
    public static let copiesToCloud = "QuickMemo.copiesToCloud"
    public static let encryptsMemos = "QuickMemo.encryptsMemos"
    public static let tabCloseAction = "QuickMemo.tabCloseAction"
    public static let headerItems = "QuickMemo.headerItems"
    public static let showsHeaderOnHover = "QuickMemo.showsHeaderOnHover"
    public static let theme = "QuickMemo.theme"
    public static let confirmsRiskySend = "QuickMemo.confirmsRiskySend"
    public static let submitKey = "QuickMemo.submitKey"
    public static let showsSentState = "QuickMemo.showsSentState"
    public static let hasSentText = "QuickMemo.hasSentText"
    public static let fontSize = "QuickMemo.fontSize"
    public static let memoSize = "QuickMemo.memoSize"
}

public enum SettingDefaults {
    /// これより薄いと，メモを読めなくなる．
    public static let opacityRange = 0.45...1.0
    public static let fontSize = 14.0
    public static let fontSizeRange = 10.0...28.0
    public static let memoSize = CGSize(width: 440, height: 320)
    /// 大きな画面から持ち越した値でも使える上限．実際には，画面に収まる大きさにする．
    public static let memoLengthRange: ClosedRange<Double> = 100...10_000

    public static var exportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("QuickMemo/exports", isDirectory: true)
    }
}

/// メモの紙や板の見た目．すべてのメモで共通．
public enum MemoTheme: String, CaseIterable, Sendable {
    case standard
    case stickyNote
    case whiteboard
    case blackboard
    case dotGrid
    case indexCard
    case blueprint
    case terminal

    public var displayName: String {
        switch self {
        case .standard: return L10n.tr(ja: "標準", en: "Standard")
        case .stickyNote: return L10n.tr(ja: "付箋", en: "Sticky Note")
        case .whiteboard: return L10n.tr(ja: "ホワイトボード", en: "Whiteboard")
        case .blackboard: return L10n.tr(ja: "黒板", en: "Blackboard")
        case .dotGrid: return L10n.tr(ja: "ドット方眼", en: "Dot Grid")
        case .indexCard: return L10n.tr(ja: "情報カード", en: "Index Card")
        case .blueprint: return L10n.tr(ja: "設計図", en: "Blueprint")
        case .terminal: return L10n.tr(ja: "ターミナル風", en: "Terminal")
        }
    }
}

/// メモの右上に出せる項目．出していない項目は「⋯」のメニューに入る．
public enum HeaderItem: String, CaseIterable, Sendable {
    case viewMode
    case send
    case finish
    case copy
    case addPage
    case pin
    case collapse
    case privacy
    case shortcuts
    case charCount
    case clear

    public static let defaultItems: Set<HeaderItem> = [.send]

    /// 幅が足りないときに，残す順．
    public static let displayPriority: [HeaderItem] = [
        .send, .collapse, .viewMode, .finish, .copy, .pin, .privacy, .clear, .shortcuts, .charCount,
    ]

    public var displayName: String {
        switch self {
        case .viewMode: return L10n.tr(ja: "閲覧モード", en: "View Mode")
        case .send: return L10n.tr(ja: "ターミナルへ貼り付け", en: "Paste to Terminal")
        case .finish: return L10n.tr(ja: "完了（ノートに追記してクリア）", en: "Done (Append to Notes and Clear)")
        case .copy: return L10n.tr(ja: "全文をコピー", en: "Copy All")
        case .addPage: return L10n.tr(ja: "ページを追加", en: "Add Page")
        case .pin: return L10n.tr(ja: "常に最前面に表示", en: "Always on Top")
        case .collapse: return L10n.tr(ja: "ミニバーに折りたたむ", en: "Collapse to Mini-Bar")
        case .privacy: return L10n.tr(ja: "プライバシーモード（メモを隠す）", en: "Privacy Mode (Hide Memos)")
        case .shortcuts: return L10n.tr(ja: "ショートカット一覧", en: "Keyboard Shortcuts")
        case .charCount: return L10n.tr(ja: "文字数", en: "Character Count")
        case .clear: return L10n.tr(ja: "このページをクリア", en: "Clear Current Page")
        }
    }
}

/// 送信して実行するときに，Claude Code で押すキーの選び方．
public enum SubmitKey: String, CaseIterable, Sendable {
    /// Claude Code のキー設定に合わせる．
    case automatic
    case enter
    case controlEnter = "control_enter"

    public var displayName: String {
        switch self {
        case .automatic: return L10n.tr(ja: "自動", en: "Automatic")
        case .enter: return "Enter"
        case .controlEnter: return "⌃Enter"
        }
    }
}

/// 追記するノートの選び方．
public enum NoteDestination: String, CaseIterable, Sendable {
    /// 日付ごとのノート．
    case daily
    /// リポジトリごとのノート．
    case repository
    /// `git worktree` で増やした作業コピーごとのノート．
    case worktree

    public var displayName: String {
        switch self {
        case .daily: return L10n.tr(ja: "日付ごと", en: "One per Day")
        case .repository: return L10n.tr(ja: "リポジトリごと", en: "One per Repository")
        case .worktree: return L10n.tr(ja: "worktree ごと", en: "One per Worktree")
        }
    }
}

public enum SettingValue: Sendable, Equatable, Encodable {
    case flag(Bool)
    case number(Double)
    case text(String)
    case list([String])
    case none

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .flag(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        case .list(let value): try container.encode(value)
        case .none: try container.encodeNil()
        }
    }
}

/// 保存されている設定から，アプリが使う値と，そのままでは使えない値を調べる．
public struct SettingsReport {
    public struct Entry: Sendable, Equatable {
        /// `QuickMemo.` を除いた，保存するときの名前．
        public var key: String
        public var name: String
        /// アプリが実際に使う値．
        public var value: SettingValue
        public var text: String
        /// 一度も変えていないか．
        public var isDefault: Bool
        public var problem: String?
    }

    /// 設定の画面にない，QuickMemo が覚えておくだけの値．
    static let stateKeys: Set<String> = [
        SettingKeys.privacyMode, SettingKeys.hasSentText, SettingKeys.fontSize, SettingKeys.memoSize,
    ]
    private static let keyPrefix = "QuickMemo."
    /// 今の設定がないときに読み替える，以前の設定．
    private static let legacyKeys = [
        SettingKeys.hotkey: SettingKeys.legacyHotkeyPreset, SettingKeys.tabCloseAction: SettingKeys.archivesClosedTabs,
    ]

    public private(set) var entries: [Entry] = []
    private let values: [String: Any]
    /// フォルダか．存在しなければ nil．
    private let isDirectory: (String) -> Bool?

    public var problems: [Entry] { entries.filter { $0.problem != nil } }

    /// - Parameter values: 保存されている設定．一度も変えていないものは含まない．
    public init(values: [String: Any], isDirectory: @escaping (String) -> Bool? = SettingsReport.isDirectory) {
        self.values = values
        self.isDirectory = isDirectory
        addGeneral()
        addDisplay()
        addSaving()
    }

    public static func isDirectory(_ path: String) -> Bool? {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) ? isDirectory.boolValue : nil
    }

    // MARK: - 出力

    public func text() -> String {
        entries.map { entry in
            let note = entry.isDefault ? L10n.tr(ja: "（初期設定）", en: " (default)") : ""
            return "\(entry.name): \(entry.text)\(note)"
        }.joined(separator: "\n")
    }

    public func problemText() -> String {
        guard !problems.isEmpty else { return "[OK] " + L10n.tr(ja: "設定に問題はありません．", en: "No problems in the settings.") }
        return problems.map { "[!!] \($0.name): \($0.problem ?? "")" }.joined(separator: "\n")
    }

    /// 保存されている設定だけの，`defaults import` で戻せるプロパティリスト．
    public func propertyList() throws -> Data {
        let keys = Set(entries.map { Self.keyPrefix + $0.key } + Self.legacyKeys.values)
        return try PropertyListSerialization.data(
            fromPropertyList: values.filter { keys.contains($0.key) }, format: .xml, options: 0
        )
    }

    // MARK: - 設定の画面と同じ順に調べる

    private mutating func addGeneral() {
        addHotkey()
        addSwitch(
            SettingKeys.confirmsRiskySend, standard: true,
            name: L10n.tr(ja: "危険なコマンドや秘密の情報を送る前に確認", en: "Confirm Before Sending Risky Commands or Secrets")
        )
        addChoice(
            SettingKeys.submitKey, standard: SubmitKey.automatic,
            name: L10n.tr(ja: "Claude Code の送信キー", en: "Submit Key for Claude Code"), text: \.displayName
        )
        addSwitch(
            SettingKeys.showsSentState, standard: true,
            name: L10n.tr(ja: "送った後の Git の変化を表示", en: "Show Git Changes Since You Sent")
        )
        addSwitch(
            SettingKeys.hidesOnLock,
            name: L10n.tr(ja: "画面のロックやスリープのときにメモを隠す", en: "Hide Memos When the Screen Locks or the Mac Sleeps")
        )
        addSwitch(
            SettingKeys.excludeFromCapture,
            name: L10n.tr(ja: "画面共有・録画にメモを映さない", en: "Exclude Memos from Screen Sharing and Recording")
        )
    }

    private mutating func addDisplay() {
        addChoice(
            SettingKeys.theme, standard: MemoTheme.standard, name: L10n.tr(ja: "テーマ", en: "Theme"), text: \.displayName
        )
        addOpacity()
        addHeaderItems()
        addSwitch(
            SettingKeys.showsHeaderOnHover,
            name: L10n.tr(ja: "ボタンはマウスを乗せたときだけ表示", en: "Show Buttons Only While Pointing at the Memo")
        )
    }

    private mutating func addSaving() {
        addChoice(
            SettingKeys.memoRetentionDays, standard: MemoRetention.off,
            name: L10n.tr(ja: "この Mac に保存", en: "Save on This Mac"), text: \.displayName
        )
        addSwitch(
            SettingKeys.encryptsMemos,
            name: L10n.tr(ja: "保存したメモと送信履歴を暗号化", en: "Encrypt Saved Memos and Send History")
        )
        addSwitch(SettingKeys.copiesToCloud, name: L10n.tr(ja: "iCloud Drive にもコピー", en: "Also Copy to iCloud Drive"))
        addTabCloseAction()
        addNoteFolder()
        addChoice(
            SettingKeys.noteDestination, standard: NoteDestination.daily,
            name: L10n.tr(ja: "追記するノート", en: "Which Note"), text: \.displayName
        )
        addSwitch(SettingKeys.addsNoteMetadata, name: L10n.tr(ja: "タグとブランチ名を付ける", en: "Add Tags and Branch"))
        addExportFolder()
    }

    // MARK: - 値の種類ごとの調べ方

    private mutating func add(_ key: String, name: String, value: SettingValue, text: String, problem: String? = nil) {
        let isStored = values[key] != nil || Self.legacyKeys[key].map { values[$0] != nil } == true
        entries.append(Entry(
            key: String(key.dropFirst(Self.keyPrefix.count)), name: name, value: value, text: text, isDefault: !isStored,
            problem: problem
        ))
    }

    private func unusable(_ stored: Any, using text: String) -> String {
        L10n.tr(ja: "「\(stored)」は使えないため，「\(text)」として扱います．", en: "“\(stored)” cannot be used, so “\(text)” is used instead.")
    }

    private mutating func addSwitch(_ key: String, standard: Bool = false, name: String) {
        let stored = values[key]
        let value = stored as? Bool ?? standard
        let text = value ? L10n.tr(ja: "オン", en: "On") : L10n.tr(ja: "オフ", en: "Off")
        add(key, name: name, value: .flag(value), text: text, problem: stored.flatMap { $0 is Bool ? nil : unusable($0, using: text) })
    }

    private mutating func addChoice<Choice: RawRepresentable>(
        _ key: String, standard: Choice, name: String, text: (Choice) -> String
    ) {
        let stored = values[key]
        let choice = (stored as? Choice.RawValue).flatMap(Choice.init(rawValue:))
        let value = choice ?? standard
        add(
            key, name: name, value: (value.rawValue as? Int).map { .number(Double($0)) } ?? .text("\(value.rawValue)"), text: text(value),
            problem: choice == nil ? stored.map { unusable($0, using: text(standard)) } : nil
        )
    }

    private mutating func addHotkey() {
        let stored = values[SettingKeys.hotkey]
        let hotkey = GlobalHotkey.load(
            stored: stored as? String, legacyPreset: values[SettingKeys.legacyHotkeyPreset] as? String
        )
        let value = GlobalHotkey.storedValue(for: hotkey)
        let text = hotkey.map(\.positionText) ?? L10n.tr(ja: "使わない", en: "None")
        add(
            SettingKeys.hotkey, name: L10n.tr(ja: "グローバルショートカット", en: "Global Shortcut"), value: .text(value), text: text,
            problem: stored.flatMap { $0 as? String == value ? nil : unusable($0, using: text) }
        )
    }

    private mutating func addOpacity() {
        let stored = values[SettingKeys.opacity]
        let range = SettingDefaults.opacityRange
        let number = (stored as? NSNumber)?.doubleValue
        // 0 は，まだ設定していないことを表す．
        let value = number.map { $0 == 0 ? range.upperBound : min(max($0, range.lowerBound), range.upperBound) } ?? range.upperBound
        let text = "\(Int((value * 100).rounded()))%"
        add(
            SettingKeys.opacity, name: L10n.tr(ja: "ウインドウの不透明度", en: "Window Opacity"), value: .number(value), text: text,
            problem: stored.flatMap { number == 0 || number == value ? nil : unusable($0, using: text) }
        )
    }

    private mutating func addHeaderItems() {
        let stored = values[SettingKeys.headerItems]
        let names = stored as? [String]
        let items = names.map { Set($0.compactMap(HeaderItem.init(rawValue:))) } ?? HeaderItem.defaultItems
        let ordered = HeaderItem.allCases.filter(items.contains)
        let text = ordered.isEmpty
            ? L10n.tr(ja: "なし", en: "None") : ordered.map(\.displayName).joined(separator: L10n.tr(ja: "，", en: ", "))
        let unknown = names?.filter { HeaderItem(rawValue: $0) == nil } ?? []
        var problem: String?
        if let stored, names == nil {
            problem = unusable(stored, using: text)
        } else if !unknown.isEmpty {
            let list = unknown.joined(separator: ", ")
            problem = L10n.tr(ja: "「\(list)」というボタンはないため，表示しません．", en: "There is no button named “\(list)”, so it is not shown.")
        }
        add(
            SettingKeys.headerItems, name: L10n.tr(ja: "メモに表示するボタン", en: "Buttons Shown in Memo"),
            value: .list(ordered.map(\.rawValue)), text: text, problem: problem
        )
    }

    private var noteFolder: String? {
        (values[SettingKeys.noteFolder] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    private mutating func addTabCloseAction() {
        let stored = values[SettingKeys.tabCloseAction]
        let isLegacyArchive = stored == nil && values[SettingKeys.archivesClosedTabs] as? Bool == true
        let choice = isLegacyArchive ? TabCloseAction.archive : (stored as? String).flatMap(TabCloseAction.init(rawValue:))
        let action = choice == .archive && noteFolder == nil ? .keep : choice ?? .keep
        var problem: String?
        if choice == .archive, action == .keep {
            problem = L10n.tr(ja: "追記先が選ばれていないため，メモを残します．", en: "No notes folder is chosen, so memos are kept.")
        } else if choice == nil, let stored {
            problem = unusable(stored, using: action.displayName)
        }
        add(
            SettingKeys.tabCloseAction, name: L10n.tr(ja: "ターミナルのタブを閉じたとき", en: "When a Terminal Tab Closes"),
            value: .text(action.rawValue), text: action.displayName, problem: problem
        )
    }

    private mutating func addNoteFolder() {
        let folder = noteFolder
        add(
            SettingKeys.noteFolder, name: L10n.tr(ja: "ノートの追記先", en: "Notes Folder"), value: folder.map { .text($0) } ?? .none,
            text: folder ?? L10n.tr(ja: "未設定", en: "Not Set"),
            problem: folder.flatMap { isDirectory($0) == true ? nil : L10n.tr(
                ja: "フォルダが見つかりません．追記できないため，選び直してください．",
                en: "The folder was not found. Choose it again, because nothing can be appended."
            ) }
        )
    }

    /// まだないフォルダは，書き出すときに作る．
    private mutating func addExportFolder() {
        let stored = (values[SettingKeys.quickExportDirectory] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let folder = stored ?? SettingDefaults.exportDirectory.path
        add(
            SettingKeys.quickExportDirectory, name: L10n.tr(ja: "クイック保存先", en: "Quick Export Folder"), value: .text(folder),
            text: folder,
            problem: isDirectory(folder) == false
                ? L10n.tr(ja: "同じ名前のファイルがあるため，書き出せません．", en: "A file with this name exists, so nothing can be exported.")
                : nil
        )
    }
}
