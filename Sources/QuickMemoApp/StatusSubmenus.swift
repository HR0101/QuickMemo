import AppKit
import ServiceManagement

/// メニューバーの「メモの保存」．
@MainActor
final class SavingMenuController: NSObject, NSMenuDelegate {
    private let controller: MemoWindowController
    private let saver: MemoSaver
    private let archiver: NoteArchiver

    init(controller: MemoWindowController, saver: MemoSaver, archiver: NoteArchiver) {
        self.controller = controller
        self.saver = saver
        self.archiver = archiver
    }

    func makeMenuItem() -> NSMenuItem {
        let title = L10n.tr(ja: "メモの保存", en: "Save Memos")
        let menu = NSMenu(title: title)
        menu.delegate = self
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for retention in MemoRetention.allCases {
            let item = menu.addItem(
                withTitle: retention.displayName, action: #selector(selectRetention(_:)), keyEquivalent: ""
            )
            item.target = self
            item.tag = retention.rawValue
            item.state = saver.retention == retention ? .on : .off
        }

        menu.addItem(.separator())
        let excludeItem = menu.addItem(
            withTitle: L10n.tr(
                ja: "このタブのメモは保存しない（QuickMemo の終了まで）", en: "Don't Save This Tab's Memo (Until QuickMemo Quits)"
            ),
            action: #selector(toggleExclusion),
            keyEquivalent: ""
        )
        excludeItem.target = self
        excludeItem.state = controller.isActiveSessionExcludedFromSaving ? .on : .off

        menu.addItem(.separator())
        let cloudItem = menu.addItem(
            withTitle: L10n.tr(ja: "iCloud Drive にもコピー（暗号化なし）", en: "Also Copy to iCloud Drive (Not Encrypted)"),
            action: saver.cloud.isAvailable || saver.cloud.isEnabled ? #selector(toggleCloud) : nil,
            keyEquivalent: ""
        )
        cloudItem.target = self
        cloudItem.state = saver.cloud.isEnabled ? .on : .off
        if saver.cloud.isEnabled {
            let openItem = menu.addItem(
                withTitle: L10n.tr(ja: "iCloud のフォルダを開く", en: "Open iCloud Folder"),
                action: #selector(openCloudFolder),
                keyEquivalent: ""
            )
            openItem.target = self
            openItem.indentationLevel = 1
        }
        if let message = saver.cloud.lastErrorMessage {
            menu.addItem(
                withTitle: L10n.tr(ja: "iCloud にコピーできませんでした: \(message)", en: "Could not copy to iCloud: \(message)"),
                action: nil,
                keyEquivalent: ""
            )
        }

        menu.addItem(.separator())
        menu.addItem(
            withTitle: L10n.tr(ja: "ターミナルのタブを閉じたとき:", en: "When a Terminal Tab Closes:"), action: nil, keyEquivalent: ""
        )
        for action in TabCloseAction.allCases {
            // 追記先を選ぶまでは，追記を選べないようにする．
            let isAvailable = action != .archive || archiver.folder != nil
            let item = menu.addItem(
                withTitle: action.displayName,
                action: isAvailable ? #selector(selectTabCloseAction(_:)) : nil,
                keyEquivalent: ""
            )
            item.target = self
            item.indentationLevel = 1
            item.representedObject = action.rawValue
            item.state = archiver.tabCloseAction == action ? .on : .off
        }

        menu.addItem(.separator())
        let note = saver.lastErrorMessage.map { L10n.tr(ja: "保存に失敗しました: \($0)", en: "Could not save: \($0)") }
            ?? L10n.tr(ja: "このMacに暗号化せずに保存します", en: "Saved on this Mac without encryption")
        menu.addItem(withTitle: note, action: nil, keyEquivalent: "")
    }

    @objc private func selectRetention(_ sender: NSMenuItem) {
        guard let retention = MemoRetention(rawValue: sender.tag) else { return }
        saver.setRetention(retention)
    }

    @objc private func toggleCloud() {
        saver.cloud.setEnabled(!saver.cloud.isEnabled)
    }

    @objc private func openCloudFolder() {
        // メモをまだ書き出していないと，フォルダがないことがある．
        let folder = saver.cloud.folderURL
        let exists = FileManager.default.fileExists(atPath: folder.path)
        NSWorkspace.shared.open(exists ? folder : folder.deletingLastPathComponent())
    }

    @objc private func selectTabCloseAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = TabCloseAction(rawValue: raw) else { return }
        archiver.setTabCloseAction(action)
    }

    @objc private func toggleExclusion() {
        controller.setExcludedFromSaving(!controller.isActiveSessionExcludedFromSaving)
        saver.saveNow()
    }
}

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

/// メニューバーの「ログイン時に起動」．システム設定でも変更できるため，状態は macOS に毎回確かめ，自分では保存しない．
@MainActor
final class LoginItemMenuController: NSObject {
    private let service: any LoginItemService
    private let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    /// 変更できなかったときに，理由を知らせる．
    var onError: ((Error) -> Void)?

    init(service: any LoginItemService = MainAppLoginItem()) {
        self.service = service
        super.init()
        onError = { [weak self] error in
            self?.showError(error)
        }
    }

    /// macOS がログイン時に起動したか．起動した直後のイベントを渡す．
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func makeMenuItem() -> NSMenuItem {
        item.target = self
        item.action = #selector(toggle)
        refresh()
        return item
    }

    func refresh() {
        let status = service.status
        item.title = status == .requiresApproval
            ? L10n.tr(ja: "ログイン時に起動（システム設定で許可が必要）", en: "Open at Login (Allow in System Settings)")
            : L10n.tr(ja: "ログイン時に起動", en: "Open at Login")
        switch status {
        case .enabled: item.state = .on
        case .requiresApproval: item.state = .mixed
        default: item.state = .off
        }
    }

    @objc private func toggle() {
        do {
            switch service.status {
            case .enabled:
                try service.unregister()
            case .requiresApproval:
                service.openSettings()
            default:
                try service.register()
                if service.status == .requiresApproval {
                    service.openSettings()
                }
            }
        } catch {
            onError?(error)
        }
        refresh()
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "「ログイン時に起動」を変更できませんでした", en: "Could not change Open at Login")
        alert.informativeText = L10n.tr(
            ja: "\(error.localizedDescription)\n\nシステム設定の「一般」→「ログイン項目と機能拡張」で、QuickMemo を追加・削除できます。",
            en: "\(error.localizedDescription)\n\nYou can add or remove QuickMemo in System Settings > General > Login Items & Extensions."
        )
        alert.addButton(withTitle: L10n.tr(ja: "システム設定を開く", en: "Open System Settings"))
        alert.addButton(withTitle: L10n.tr(ja: "閉じる", en: "Close"))
        activateCurrentApp()
        if alert.runModal() == .alertFirstButtonReturn {
            service.openSettings()
        }
    }
}

/// メニューバーの「テンプレート」．
@MainActor
final class TemplatesMenuController: NSObject, NSMenuDelegate {
    private static let nameFieldSize = NSSize(width: 260, height: 24)

    private let controller: MemoWindowController
    private let templates: PromptTemplateStore

    init(controller: MemoWindowController, templates: PromptTemplateStore = PromptTemplateStore()) {
        self.controller = controller
        self.templates = templates
    }

    func makeMenuItem() -> NSMenuItem {
        let title = L10n.tr(ja: "テンプレート", en: "Templates")
        let menu = NSMenu(title: title)
        menu.delegate = self
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let names = templates.names()
        for name in names {
            let item = menu.addItem(withTitle: name, action: #selector(insertTemplate(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = name
        }
        if names.isEmpty {
            menu.addItem(
                withTitle: L10n.tr(ja: "（テンプレートなし）", en: "(No templates)"), action: nil, keyEquivalent: ""
            )
        }

        menu.addItem(.separator())
        let saveItem = menu.addItem(
            withTitle: L10n.tr(ja: "現在のページをテンプレートとして保存…", en: "Save Current Page as Template…"),
            action: #selector(saveTemplate),
            keyEquivalent: ""
        )
        saveItem.target = self
        let openItem = menu.addItem(
            withTitle: L10n.tr(ja: "テンプレートフォルダを開く（編集・削除）", en: "Open Templates Folder (Edit or Delete)"),
            action: #selector(openFolder),
            keyEquivalent: ""
        )
        openItem.target = self
    }

    @objc private func insertTemplate(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        do {
            controller.insertAtCursor(try templates.text(named: name))
        } catch {
            showError(error)
        }
    }

    @objc private func saveTemplate() {
        let field = NSTextField(frame: NSRect(origin: .zero, size: Self.nameFieldSize))
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "テンプレート名を入力してください", en: "Name this template")
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.tr(ja: "保存", en: "Save"))
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel"))
        alert.window.initialFirstResponder = field
        activateCurrentApp()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        let text = controller.currentText
        do {
            try templates.save(text, named: name, overwrite: false)
        } catch PromptTemplateError.alreadyExists {
            guard confirmOverwrite(name) else { return }
            do {
                try templates.save(text, named: name, overwrite: true)
            } catch {
                showError(error)
            }
        } catch {
            showError(error)
        }
    }

    private func confirmOverwrite(_ name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "「\(name)」を上書きしますか？", en: "Replace \"\(name)\"?")
        alert.addButton(withTitle: L10n.tr(ja: "上書き", en: "Replace"))
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func openFolder() {
        do {
            try PrivateFile.ensureDirectory(templates.directory)
            NSWorkspace.shared.open(templates.directory)
        } catch {
            showError(error)
        }
    }

    private func showError(_ error: Error) {
        activateCurrentApp()
        let alert = NSAlert()
        alert.messageText = error.localizedDescription
        alert.runModal()
    }
}
