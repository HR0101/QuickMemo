import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// 「ログイン時に起動」の登録先．
@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
    func openSettings()
}

@MainActor
struct MainAppLoginItem: LoginItemService {
    var status: SMAppService.Status { SMAppService.mainApp.status }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// 「ログイン時に起動」．システム設定でも変更できるため，状態は macOS に毎回確かめ，自分では保存しない．
@MainActor
final class LoginItemController {
    private let service: any LoginItemService
    private(set) var errorMessage: String?

    init(service: any LoginItemService = MainAppLoginItem()) {
        self.service = service
    }

    /// macOS がログイン時に起動したか．起動した直後のイベントを渡す．
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// 登録済みでも，システム設定で許可するまでは起動しない．
    var needsApproval: Bool {
        service.status == .requiresApproval
    }

    var isEnabled: Bool {
        service.status == .enabled || needsApproval
    }

    func setEnabled(_ isOn: Bool) {
        errorMessage = nil
        guard isOn != isEnabled else { return }
        do {
            if isOn {
                try service.register()
                if needsApproval {
                    service.openSettings()
                }
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openSystemSettings() {
        service.openSettings()
    }
}

enum SettingsTab: Int, CaseIterable {
    case general
    case display
    case saving

    var title: String {
        switch self {
        case .general: return L10n.tr(ja: "一般", en: "General")
        case .display: return L10n.tr(ja: "表示", en: "Display")
        case .saving: return L10n.tr(ja: "保存", en: "Saving")
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .display: return "macwindow"
        case .saving: return "tray.and.arrow.down"
        }
    }
}

/// 設定画面と，それぞれの設定を実際に反映する処理をつなぐ．値は自分では持たず，毎回読み直す．
@MainActor
final class SettingsModel: ObservableObject {
    let saver: MemoSaver
    let archiver: NoteArchiver
    let loginItem: LoginItemController
    private let controller: MemoWindowController
    let hotkeyRecorder = HotkeyRecorder()
    private let hotkeys: any HotkeyRegistering
    private var rejectedHotkeyError: String?
    @Published var isConfirmingNoSaving = false
    /// 画面が小さく，中身をすべて出せないときの高さ．出せるときは nil．
    @Published var heightLimit: CGFloat?
    /// フォルダの選択画面を，設定画面に重ねて出すために使う．
    weak var window: NSWindow?

    init(
        controller: MemoWindowController,
        saver: MemoSaver,
        archiver: NoteArchiver,
        loginItem: LoginItemController = LoginItemController(),
        hotkeys: any HotkeyRegistering
    ) {
        self.controller = controller
        self.saver = saver
        self.archiver = archiver
        self.loginItem = loginItem
        self.hotkeys = hotkeys
        hotkeyRecorder.onRecordingChanged = { [weak self] isRecording in
            guard let self else { return }
            self.rejectedHotkeyError = nil
            // 今のショートカットも，押し直して記録できるようにする．
            self.hotkeys.register(isRecording ? nil : self.hotkey)
        }
        hotkeyRecorder.onRecorded = { [weak self] hotkey in
            self?.setHotkey(hotkey)
        }
    }

    /// ショートカットやシステム設定など，画面の外で変わった値を表示し直す．
    func refresh() {
        objectWillChange.send()
    }

    // MARK: - 一般

    var opensAtLogin: Bool {
        get { loginItem.isEnabled }
        set { update { loginItem.setEnabled(newValue) } }
    }

    var hotkey: GlobalHotkey? {
        AppPreferences.shared.hotkey
    }

    /// 登録できたときだけ保存する．できなければ，前のショートカットに戻す．
    func setHotkey(_ hotkey: GlobalHotkey?) {
        hotkeyRecorder.stop()
        update {
            if hotkeys.register(hotkey) {
                AppPreferences.shared.hotkey = hotkey
                rejectedHotkeyError = nil
            } else {
                hotkeys.register(self.hotkey)
                rejectedHotkeyError = hotkey.map(Self.registrationError)
            }
        }
    }

    /// 新しいショートカットか，起動したときのショートカットを登録できなかった理由．
    var hotkeyError: String? {
        rejectedHotkeyError ?? (hotkeys.isUnavailable ? hotkey.map(Self.registrationError) : nil)
    }

    private static func registrationError(_ hotkey: GlobalHotkey) -> String {
        L10n.tr(
            ja: "\(hotkey.displayName) は登録できませんでした．ほかのキーを選んでください．",
            en: "\(hotkey.displayName) could not be registered. Choose another shortcut."
        )
    }

    /// 登録はできても，思ったとおりに働かないことがある組み合わせ．
    var hotkeyWarning: String? {
        guard let hotkey else { return nil }
        if hotkey.isUsedByMacOS {
            return L10n.tr(
                ja: "macOS のショートカットと同じです．メモが開かないときは，ほかのキーに変更してください．",
                en: "macOS uses the same shortcut. If the memo doesn't open, choose another one."
            )
        }
        if hotkey.isTerminalControl {
            return L10n.tr(
                ja: "ターミナルで \(hotkey.displayName) を使えなくなります．", en: "\(hotkey.displayName) will no longer work in terminals."
            )
        }
        return nil
    }

    var hidesOnLock: Bool {
        get { AppPreferences.shared.hidesOnLock }
        set { update { AppPreferences.shared.hidesOnLock = newValue } }
    }

    var isExcludedFromCapture: Bool {
        get { AppPreferences.shared.isExcludedFromCapture }
        set { update { controller.setExcludedFromCapture(newValue) } }
    }

    var confirmsRiskySend: Bool {
        get { AppPreferences.shared.confirmsRiskySend }
        set { update { AppPreferences.shared.confirmsRiskySend = newValue } }
    }

    var showsSentState: Bool {
        get { AppPreferences.shared.showsSentState }
        set { update { controller.setShowsSentState(newValue) } }
    }

    var submitKey: SubmitKey {
        get { AppPreferences.shared.submitKey }
        set { update { AppPreferences.shared.submitKey = newValue } }
    }

    // MARK: - 表示

    var theme: MemoTheme {
        get { AppPreferences.shared.theme }
        set {
            update {
                AppPreferences.shared.theme = newValue
                controller.applyTheme()
            }
        }
    }

    var opacity: Double {
        get { AppPreferences.shared.opacity }
        set { update { controller.applyOpacity(newValue) } }
    }

    var showsHeaderOnHover: Bool {
        get { AppPreferences.shared.showsHeaderOnHover }
        set {
            update {
                AppPreferences.shared.showsHeaderOnHover = newValue
                controller.applyHeaderPreferences()
            }
        }
    }

    var isHeaderCustomized: Bool {
        AppPreferences.shared.headerItems != HeaderItem.defaultItems || showsHeaderOnHover
    }

    func isShown(_ item: HeaderItem) -> Bool {
        AppPreferences.shared.headerItems.contains(item)
    }

    func setShown(_ isShown: Bool, _ item: HeaderItem) {
        update {
            if isShown {
                AppPreferences.shared.headerItems.insert(item)
            } else {
                AppPreferences.shared.headerItems.remove(item)
            }
            controller.applyHeaderPreferences()
        }
    }

    func resetHeader() {
        update {
            AppPreferences.shared.headerItems = HeaderItem.defaultItems
            AppPreferences.shared.showsHeaderOnHover = false
            controller.applyHeaderPreferences()
        }
    }

    // MARK: - 保存

    var retention: MemoRetention {
        get { saver.retention }
        set {
            guard newValue != saver.retention else { return }
            if !newValue.isEnabled, saver.hasSavedFiles {
                // 保存した内容が消えるため，確かめてから変える．
                isConfirmingNoSaving = true
            } else {
                applyRetention(newValue)
            }
        }
    }

    /// 保存した内容を消して，保存をやめる．
    func stopSaving() {
        applyRetention(.off)
    }

    private func applyRetention(_ newValue: MemoRetention) {
        update {
            saver.setRetention(newValue)
            controller.applyHeaderPreferences()
        }
    }

    var encryptsMemos: Bool {
        get { AppPreferences.shared.encryptsMemos }
        set { update { saver.setEncryption(newValue) } }
    }

    func retryUnlocking() {
        update { saver.retryUnlocking() }
    }

    var copiesToCloud: Bool {
        get { saver.cloud.isEnabled }
        set {
            update {
                saver.cloud.setEnabled(newValue)
                controller.applyHeaderPreferences()
            }
        }
    }

    /// 開けない履歴も，消せるようにする．
    var hasSendHistory: Bool {
        !saver.history.items.isEmpty || saver.isHistoryLocked
    }

    func deleteSendHistory() {
        update { saver.deleteHistory() }
    }

    var tabCloseAction: TabCloseAction {
        get { archiver.tabCloseAction }
        set { update { archiver.setTabCloseAction(newValue) } }
    }

    /// 追記先を選ぶまでは，追記を選べないようにする．
    var tabCloseActions: [TabCloseAction] {
        TabCloseAction.allCases.filter { $0 != .archive || archiver.folder != nil }
    }

    var noteDestination: NoteDestination {
        get { AppPreferences.shared.noteDestination }
        set { update { AppPreferences.shared.noteDestination = newValue } }
    }

    var addsNoteMetadata: Bool {
        get { AppPreferences.shared.addsNoteMetadata }
        set { update { AppPreferences.shared.addsNoteMetadata = newValue } }
    }

    func openCloudFolder() {
        // メモをまだ書き出していないと，フォルダがないことがある．
        let folder = saver.cloud.folderURL
        let exists = FileManager.default.fileExists(atPath: folder.path)
        NSWorkspace.shared.open(exists ? folder : folder.deletingLastPathComponent())
    }

    func setNoteFolder(_ url: URL?) {
        update {
            archiver.setFolder(url)
            controller.applyHeaderPreferences()
        }
    }

    func chooseNoteFolder() {
        chooseFolder(
            startingAt: archiver.folder,
            message: L10n.tr(
                ja: "Obsidian の Vault を選ぶとデイリーノートへ，それ以外のフォルダを選ぶと日付ごとのファイルへ追記します",
                en: "Choose an Obsidian vault to use its daily notes, or any other folder to use one file per day"
            )
        ) { [weak self] url in
            self?.setNoteFolder(url)
        }
    }

    func chooseExportFolder() {
        chooseFolder(startingAt: AppPreferences.shared.quickExportDirectory, message: nil) { [weak self] url in
            self?.update { AppPreferences.shared.quickExportDirectory = url }
        }
    }

    private func chooseFolder(startingAt folder: URL?, message: String?, onChosen: @escaping (URL) -> Void) {
        guard let window else { return }
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        openPanel.directoryURL = folder
        openPanel.message = message
        openPanel.prompt = L10n.tr(ja: "選択", en: "Choose")
        openPanel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = openPanel.url else { return }
            onChosen(url)
        }
    }

    private func update(_ change: () -> Void) {
        objectWillChange.send()
        change()
    }
}

// MARK: - 画面

/// 設定の名前と説明．失敗したときは，説明の代わりに理由を出す．
private struct SettingLabel: View {
    private static let spacing: CGFloat = 3

    let title: String
    var note: String?
    var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            Text(title)
            if let text = error ?? note {
                Text(text)
                    .font(.callout)
                    .foregroundColor(error == nil ? .secondary : .red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct FolderRow<Buttons: View>: View {
    let label: SettingLabel
    let folder: URL?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        LabeledContent {
            HStack {
                Text(folder?.lastPathComponent ?? L10n.tr(ja: "未設定", en: "Not Set"))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder?.path ?? "")
                buttons
            }
        } label: {
            label
        }
    }
}

private struct HotkeyRow: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var recorder: HotkeyRecorder

    var body: some View {
        LabeledContent {
            HStack {
                if recorder.isRecording {
                    Text(recorder.heldModifiers.isEmpty
                        ? L10n.tr(ja: "新しいキーを押してください", en: "Press a new shortcut")
                        : recorder.heldModifiers.displayName)
                    Button(L10n.tr(ja: "やめる", en: "Cancel"), action: recorder.stop)
                } else {
                    Text(model.hotkey?.displayName ?? L10n.tr(ja: "未設定", en: "Not Set"))
                        .foregroundColor(.secondary)
                    if model.hotkey != nil {
                        Button(L10n.tr(ja: "解除", en: "Remove")) { model.setHotkey(nil) }
                    }
                    Button(L10n.tr(ja: "変更…", en: "Change…"), action: recorder.start)
                }
            }
        } label: {
            SettingLabel(
                title: L10n.tr(ja: "グローバルショートカット", en: "Global Shortcut"),
                note: note,
                error: recorder.problem ?? model.hotkeyError
            )
        }
        // 別のタブに切り替えたら，記録をやめる．
        .onDisappear(perform: recorder.stop)
        if model.hotkey != .standard, !recorder.isRecording {
            Button(L10n.tr(
                ja: "初期設定の \(GlobalHotkey.standard.displayName) に戻す",
                en: "Reset to \(GlobalHotkey.standard.displayName)"
            )) {
                model.setHotkey(.standard)
            }
        }
    }

    private var note: String {
        if recorder.isRecording {
            return L10n.tr(ja: "Esc を押すと，変更をやめます．", en: "Press Esc to cancel.")
        }
        return model.hotkeyWarning ?? L10n.tr(
            ja: "ほかのアプリを使っていても，現在のタブのメモを開けます．", en: "Opens the current tab's memo from any app."
        )
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.opensAtLogin) {
                    SettingLabel(
                        title: L10n.tr(ja: "ログイン時に起動", en: "Open at Login"),
                        note: L10n.tr(
                            ja: "メモは表示せず，メニューバーで待機します．", en: "Waits in the menu bar without showing a memo."
                        ),
                        error: loginItemError
                    )
                }
                if loginItemError != nil {
                    Button(L10n.tr(ja: "システム設定を開く", en: "Open System Settings")) {
                        model.loginItem.openSystemSettings()
                    }
                }
            }
            Section {
                HotkeyRow(model: model, recorder: model.hotkeyRecorder)
            }
            Section {
                Toggle(isOn: $model.confirmsRiskySend) {
                    SettingLabel(
                        title: L10n.tr(ja: "危険なコマンドや秘密の情報を送る前に確認", en: "Confirm Before Sending Risky Commands or Secrets"),
                        note: L10n.tr(
                            ja: "⇧⌘↩ で rm -rf や sudo，API キーなどを送るときと，root や本番環境のタブへ送るときに確認します．",
                            en: "Asks when ⇧⌘↩ would send commands such as rm -rf or sudo, an API key, or anything to a root or production tab."
                        )
                    )
                }
                Picker(selection: $model.submitKey) {
                    ForEach(SubmitKey.allCases, id: \.self) { Text($0.displayName) }
                } label: {
                    SettingLabel(
                        title: L10n.tr(ja: "Claude Code の送信キー", en: "Submit Key for Claude Code"),
                        note: L10n.tr(
                            ja: "⇧⌘↩ と ⌥⌘↩ で最後に押すキーです．自動では，Claude Code のキー設定に合わせます．Ghostty と tmux で使えます．",
                            en: "Pressed last by ⇧⌘↩ and ⌥⌘↩. Automatic follows Claude Code’s own key settings. Works in Ghostty and tmux."
                        )
                    )
                }
                Toggle(isOn: $model.showsSentState) {
                    SettingLabel(
                        title: L10n.tr(ja: "送った後の Git の変化を表示", en: "Show Git Changes Since You Sent"),
                        note: L10n.tr(
                            ja: "ブランチ，コミット，変更したファイルの数が，送ったときから変わっていたら，メモの下に表示します．",
                            en: "Shows a line at the bottom of the memo when the branch, commit, or number of changed files is different."
                        )
                    )
                }
            }
            Section {
                Toggle(isOn: $model.hidesOnLock) {
                    SettingLabel(
                        title: L10n.tr(ja: "画面のロックやスリープのときにメモを隠す", en: "Hide Memos When the Screen Locks or the Mac Sleeps"),
                        note: L10n.tr(
                            ja: "プライバシーモードをオンにします．戻った後は，メニューバーの「プライバシーモード」を選ぶと表示します．",
                            en: "Turns on Privacy Mode. When you are back, choose Privacy Mode in the menu bar to show them again."
                        )
                    )
                }
                Toggle(isOn: $model.isExcludedFromCapture) {
                    SettingLabel(
                        title: L10n.tr(ja: "画面共有・録画にメモを映さない", en: "Exclude Memos from Screen Sharing and Recording"),
                        note: L10n.tr(
                            ja: "自分の画面には，今までどおり表示します．", en: "Memos stay visible on your own screen."
                        )
                    )
                }
            }
        }
    }

    private var loginItemError: String? {
        if let message = model.loginItem.errorMessage {
            return L10n.tr(ja: "変更できませんでした: \(message)", en: "Could not change this setting: \(message)")
        }
        guard model.loginItem.needsApproval else { return nil }
        return L10n.tr(
            ja: "まだ起動しません．システム設定の「ログイン項目と機能拡張」で，QuickMemo を許可してください．",
            en: "Not active yet. Allow QuickMemo in System Settings > Login Items & Extensions."
        )
    }
}

/// テーマを，紙と書体の見本から選ぶ．
private struct ThemePicker: View {
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
    private static let rowSpacing: CGFloat = 10
    private static let sampleHeight: CGFloat = 52
    private static let cornerRadius: CGFloat = 6
    private static let selectionWidth: CGFloat = 2.5

    @Binding var selection: MemoTheme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LazyVGrid(columns: Self.columns, spacing: Self.rowSpacing) {
            ForEach(MemoTheme.allCases, id: \.self) { theme in
                Button { selection = theme } label: { label(theme) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(theme.displayName)
                    .accessibilityAddTraits(theme == selection ? .isSelected : [])
            }
        }
    }

    private func label(_ theme: MemoTheme) -> some View {
        let isSelected = theme == selection
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius)
        return VStack(spacing: 5) {
            ThemeSample(theme: theme, isDark: colorScheme == .dark)
                .frame(height: Self.sampleHeight)
                .clipShape(shape)
                .overlay(shape.strokeBorder(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.18),
                    lineWidth: isSelected ? Self.selectionWidth : 1
                ))
            Text(theme.displayName)
                .font(.callout)
                .fontWeight(isSelected ? .semibold : .regular)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

/// メモと同じ描き方の，小さな見本．
private struct ThemeSample: NSViewRepresentable {
    let theme: MemoTheme
    let isDark: Bool

    func makeNSView(context: Context) -> ThemeSampleView { ThemeSampleView() }

    func updateNSView(_ view: ThemeSampleView, context: Context) {
        view.style = MemoStyle(theme: theme, colorTag: .none, isDark: isDark)
    }
}

private struct DisplaySettingsView: View {
    private static let columns = [
        GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading),
    ]
    private static let rowSpacing: CGFloat = 10
    private static let percentWidth: CGFloat = 44

    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                ThemePicker(selection: $model.theme)
            } header: {
                SettingLabel(
                    title: L10n.tr(ja: "テーマ", en: "Theme"),
                    note: L10n.tr(
                        ja: "すべてのメモに使います．ホワイトボードは，ダークモードでは黒板になります．",
                        en: "Used for every memo. Whiteboard turns into Blackboard in Dark Mode."
                    )
                )
            }
            Section {
                LabeledContent(L10n.tr(ja: "ウインドウの不透明度", en: "Window Opacity")) {
                    HStack {
                        Slider(value: $model.opacity, in: AppPreferences.opacityRange)
                            .accessibilityLabel(L10n.tr(ja: "ウインドウの不透明度", en: "Window Opacity"))
                        Text("\(Int((model.opacity * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: Self.percentWidth, alignment: .trailing)
                    }
                }
            }
            Section {
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Self.rowSpacing) {
                    ForEach(HeaderItem.allCases, id: \.self) { item in
                        Toggle(item.displayName, isOn: Binding(
                            get: { model.isShown(item) },
                            set: { model.setShown($0, item) }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
                Toggle(
                    L10n.tr(ja: "マウスを乗せたときだけ表示", en: "Show Only While Pointing at the Memo"),
                    isOn: $model.showsHeaderOnHover
                )
                Button(L10n.tr(ja: "初期設定に戻す", en: "Reset to Default"), action: model.resetHeader)
                    .disabled(!model.isHeaderCustomized)
            } header: {
                SettingLabel(
                    title: L10n.tr(ja: "メモに表示するボタン", en: "Buttons Shown in Memo"),
                    note: L10n.tr(
                        ja: "選んだ項目をメモの右上に出します．ほかの操作は「⋯」から使えます．",
                        en: "Selected items appear at the top right of a memo. Other actions are in its ⋯ menu."
                    )
                )
            }
        }
    }
}

private struct SavingSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var isConfirmingDeletion = false

    var body: some View {
        Form {
            Section(L10n.tr(ja: "メモの保存", en: "Save Memos")) {
                Picker(selection: $model.retention) {
                    ForEach(MemoRetention.allCases, id: \.self) { Text($0.displayName) }
                } label: {
                    SettingLabel(
                        title: L10n.tr(ja: "このMacに保存", en: "Save on This Mac"),
                        note: L10n.tr(
                            ja: "「保存しない」にすると，保存分を消します．",
                            en: "Choosing Do Not Save deletes the saved file."
                        ),
                        error: model.saver.memoFailure.map {
                            L10n.tr(ja: "保存に失敗しました: \($0)", en: "Could not save: \($0)")
                        }
                    )
                }
                .confirmationDialog(
                    L10n.tr(ja: "保存したメモと送信履歴を消しますか？", en: "Delete saved memos and send history?"),
                    isPresented: $model.isConfirmingNoSaving
                ) {
                    Button(
                        L10n.tr(ja: "消して保存をやめる", en: "Delete and Stop Saving"), role: .destructive, action: model.stopSaving
                    )
                } message: {
                    Text(L10n.tr(
                        ja: "元に戻せません．今あるメモは，QuickMemo を終了するまで使えます．",
                        en: "This cannot be undone. Current memos stay available until you quit QuickMemo."
                    ))
                }
                if model.saver.isLocked {
                    LabeledContent {
                        Button(L10n.tr(ja: "もう一度試す", en: "Try Again"), action: model.retryUnlocking)
                    } label: {
                        SettingLabel(
                            title: L10n.tr(ja: "保存したメモを開けません", en: "Saved Memos Cannot Be Opened"),
                            note: L10n.tr(
                                ja: "開けるまで，この Mac には保存しません．「保存しない」にすると，開けないメモも消えます．",
                                en: "Nothing is saved on this Mac until then. Choosing Do Not Save also deletes these memos."
                            )
                        )
                    }
                }
                let damagedFileURLs = model.saver.damagedFileURLs
                if let url = damagedFileURLs.last {
                    LabeledContent {
                        Button(L10n.tr(ja: "Finder で表示", en: "Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting(damagedFileURLs)
                        }
                    } label: {
                        SettingLabel(
                            title: L10n.tr(ja: "壊れていたファイルを残しています", en: "A Damaged File Was Kept"),
                            note: L10n.tr(
                                ja: "「\(url.lastPathComponent)」です．不要なら，Finder で削除してください．",
                                en: "It is “\(url.lastPathComponent)”. Delete it in Finder if you do not need it."
                            )
                        )
                    }
                }
                Toggle(isOn: $model.encryptsMemos) {
                    SettingLabel(
                        title: L10n.tr(ja: "保存したメモと送信履歴を暗号化", en: "Encrypt Saved Memos and Send History"),
                        note: L10n.tr(
                            ja: "鍵はキーチェーンに置きます．QuickMemo を更新するたびに，キーチェーンの許可が必要です．",
                            en: "The key is kept in your keychain. After each QuickMemo update, macOS asks you to allow access."
                        ),
                        error: model.saver.encryptionErrorMessage.map {
                            L10n.tr(ja: "変更できませんでした: \($0)", en: "Could not change this: \($0)")
                        }
                    )
                }
                .disabled(!model.saver.isSaving)
                Toggle(isOn: $model.copiesToCloud) {
                    SettingLabel(
                        title: L10n.tr(ja: "iCloud Drive にもコピー", en: "Also Copy to iCloud Drive"),
                        note: L10n.tr(
                            ja: "iPhone でも読める Markdown ファイルです．暗号化しません．",
                            en: "Markdown files you can also read on an iPhone. Not encrypted."
                        ),
                        error: model.saver.cloud.lastErrorMessage.map {
                            L10n.tr(ja: "iCloud にコピーできませんでした: \($0)", en: "Could not copy to iCloud: \($0)")
                        }
                    )
                }
                .disabled(!model.saver.cloud.isAvailable && !model.copiesToCloud)
                if model.copiesToCloud {
                    Button(L10n.tr(ja: "iCloud のフォルダを開く", en: "Open iCloud Folder"), action: model.openCloudFolder)
                }
            }
            Section {
                LabeledContent {
                    if model.saver.isHistoryLocked {
                        Button(L10n.tr(ja: "もう一度試す", en: "Try Again"), action: model.retryUnlocking)
                    }
                    Button(L10n.tr(ja: "すべて削除…", en: "Delete All…")) { isConfirmingDeletion = true }
                        .disabled(!model.hasSendHistory)
                } label: {
                    SettingLabel(
                        title: L10n.tr(ja: "送信履歴", en: "Send History"),
                        note: L10n.tr(
                            ja: "送った文章を，メモと同じ期間だけ残します．",
                            en: "Text you sent to a terminal, kept as long as memos."
                        ),
                        error: model.saver.historyFailure.map {
                            L10n.tr(ja: "履歴を保存していません: \($0)", en: "History is not being saved: \($0)")
                        }
                    )
                }
                .confirmationDialog(
                    L10n.tr(ja: "送信履歴をすべて削除しますか？", en: "Delete all send history?"),
                    isPresented: $isConfirmingDeletion
                ) {
                    Button(L10n.tr(ja: "削除", en: "Delete"), role: .destructive, action: model.deleteSendHistory)
                } message: {
                    Text(L10n.tr(ja: "元に戻せません．メモは消しません．", en: "This cannot be undone. Memos are not deleted."))
                }
            }
            Section {
                Picker(selection: $model.tabCloseAction) {
                    ForEach(model.tabCloseActions, id: \.self) { Text($0.displayName) }
                } label: {
                    SettingLabel(
                        title: L10n.tr(ja: "ターミナルのタブを閉じたとき", en: "When a Terminal Tab Closes"),
                        note: model.archiver.folder == nil
                            ? L10n.tr(
                                ja: "下の追記先を選ぶと，追記も選べます．", en: "Choose a notes folder below to allow appending."
                            )
                            : nil
                    )
                }
            }
            Section {
                FolderRow(
                    label: SettingLabel(
                        title: L10n.tr(ja: "ノートの追記先", en: "Notes Folder"),
                        note: L10n.tr(
                            ja: "「完了」のメモを Obsidian などへ追記します．暗号化しません．",
                            en: "Done appends the memo here, such as to an Obsidian vault. Not encrypted."
                        ),
                        error: model.archiver.lastErrorMessage.map {
                            L10n.tr(ja: "追記に失敗しました: \($0)", en: "Could not append: \($0)")
                        }
                    ),
                    folder: model.archiver.folder
                ) {
                    if model.archiver.folder != nil {
                        Button(L10n.tr(ja: "解除", en: "Remove")) { model.setNoteFolder(nil) }
                    }
                    Button(L10n.tr(ja: "選択…", en: "Choose…"), action: model.chooseNoteFolder)
                }
                if model.archiver.folder != nil {
                    Picker(selection: $model.noteDestination) {
                        ForEach(NoteDestination.allCases, id: \.self) { Text($0.displayName) }
                    } label: {
                        SettingLabel(
                            title: L10n.tr(ja: "追記するノート", en: "Which Note"),
                            note: model.noteDestination == .daily
                                ? nil
                                : L10n.tr(
                                    ja: "Git の外で作業しているタブは，日付ごとのノートを使います．",
                                    en: "Tabs outside a Git repository use one note per day."
                                )
                        )
                    }
                    Toggle(isOn: $model.addsNoteMetadata) {
                        SettingLabel(
                            title: L10n.tr(ja: "タグとブランチ名を付ける", en: "Add Tags and Branch"),
                            note: L10n.tr(
                                ja: "リポジトリごとの新しいノートには，プロパティも付けます．",
                                en: "New repository notes also get properties."
                            )
                        )
                    }
                }
                FolderRow(
                    label: SettingLabel(
                        title: L10n.tr(ja: "クイック保存先", en: "Quick Export Folder"),
                        note: L10n.tr(ja: "⇧⌘S で Markdown を書き出すフォルダです．", en: "Where ⇧⌘S exports Markdown.")
                    ),
                    folder: AppPreferences.shared.quickExportDirectory
                ) {
                    Button(L10n.tr(ja: "選択…", en: "Choose…"), action: model.chooseExportFolder)
                }
            }
        }
    }
}

/// 中身の高さに合わせる．画面に入り切らないときは，指定した高さまでにする．
private struct FittedHeight: Layout {
    let limit: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: min(size.height, limit ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private struct SettingsContentView: View {
    private static let width: CGFloat = 540

    let tab: SettingsTab
    @ObservedObject var model: SettingsModel
    /// 中身をすべて出したときの高さを調べるために使うか．
    var isMeasuring = false

    var body: some View {
        FittedHeight(limit: isMeasuring ? nil : model.heightLimit) {
            Group {
                switch tab {
                case .general: GeneralSettingsView(model: model)
                case .display: DisplaySettingsView(model: model)
                case .saving: SavingSettingsView(model: model)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(model.heightLimit == nil)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 設定画面．Dock にアイコンを出さないアプリのまま，通常のウインドウとして開く．
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let model: SettingsModel
    /// 高さを調べ直すまでの間に，失敗の理由などの行が増えても入り切るようにする余裕．
    private static let growthAllowance: CGFloat = 80
    /// 不透明度を動かしている間などに，何度も調べないようにする．
    private static let measuringDelay: RunLoop.SchedulerTimeType.Stride = .milliseconds(200)
    private static let minimumHeight: CGFloat = 200

    private let tabs = NSTabViewController()
    /// 閉じた後に，元の作業へ戻るためのアプリ．
    private var previousApplication: NSRunningApplication?
    private var modelObservation: AnyCancellable?

    init(model: SettingsModel) {
        self.model = model
        tabs.tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let host = NSHostingController(rootView: SettingsContentView(tab: tab, model: model))
            host.sizingOptions = .preferredContentSize
            host.title = tab.title
            let item = NSTabViewItem(viewController: host)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        // Dock からは探せないため，今の操作スペースに出す．
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        super.init(window: window)
        window.delegate = self
        model.window = window
        // 設定を変えると，説明や項目が増えて，画面に入り切らなくなることがある．
        modelObservation = model.objectWillChange
            .debounce(for: Self.measuringDelay, scheduler: RunLoop.main)
            .sink { [weak self] in
                guard self?.window?.isVisible == true else { return }
                self?.updateHeightLimit()
            }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) は使わない")
    }

    func show(_ tab: SettingsTab? = nil) {
        guard let window else { return }
        if let tab {
            tabs.selectedTabViewItemIndex = tab.rawValue
        }
        model.refresh()
        updateHeightLimit()
        if !window.isVisible {
            previousApplication = NSApp.isActive ? nil : NSWorkspace.shared.frontmostApplication
            window.center()
        }
        activateCurrentApp()
        window.makeKeyAndOrderFront(nil)
        // アプリの切り替えが macOS に受け付けられなくても，ターミナルの裏に隠れないようにする．
        window.orderFrontRegardless()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        updateHeightLimit()
    }

    /// 画面に入り切らないタブがあれば，中身をスクロールできるようにする．
    private func updateHeightLimit() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let toolbarHeight = window.frame.height - window.contentLayoutRect.height
        let limit = Self.heightLimit(
            available: screen.visibleFrame.height - toolbarHeight, contentHeights: contentHeights
        )
        if model.heightLimit != limit { model.heightLimit = limit }
    }

    /// - Parameter contentHeights: それぞれのタブの，中身をすべて出したときの高さ．
    static func heightLimit(available: CGFloat, contentHeights: [CGFloat]) -> CGFloat? {
        guard let tallest = contentHeights.max(), tallest + growthAllowance > available else { return nil }
        return max(available, minimumHeight)
    }

    private var contentHeights: [CGFloat] {
        SettingsTab.allCases.map { tab in
            let content = NSHostingController(rootView: SettingsContentView(tab: tab, model: model, isMeasuring: true))
            return content.sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).height
        }
    }

    /// 画面の外で変わった設定を反映する．閉じている間は何もしない．
    func refresh() {
        guard window?.isVisible == true else { return }
        model.refresh()
    }

    @objc private func applicationDidActivate(_ notification: Notification) {
        guard window?.isVisible == true,
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app != .current
        else { return }
        previousApplication = app
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // 最前面のメモに隠れないようにする．
        window?.level = .floating
        refresh()
    }

    func windowDidResignKey(_ notification: Notification) {
        model.hotkeyRecorder.stop()
        // フォルダの選択画面を重ねている間は，前面のままにする．
        window?.level = window?.attachedSheet == nil ? .normal : .floating
    }

    func windowWillClose(_ notification: Notification) {
        model.hotkeyRecorder.stop()
        guard NSApp.isActive else { return }
        previousApplication?.activate()
    }
}
