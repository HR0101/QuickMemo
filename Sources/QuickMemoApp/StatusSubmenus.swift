import AppKit

/// メニューバーの「メモの保存」．
@MainActor
final class SavingMenuController: NSObject, NSMenuDelegate {
    private let controller: MemoWindowController
    private let saver: MemoSaver

    init(controller: MemoWindowController, saver: MemoSaver) {
        self.controller = controller
        self.saver = saver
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
        let note = saver.lastErrorMessage.map { L10n.tr(ja: "保存に失敗しました: \($0)", en: "Could not save: \($0)") }
            ?? L10n.tr(ja: "このMacに暗号化せずに保存します", en: "Saved on this Mac without encryption")
        menu.addItem(withTitle: note, action: nil, keyEquivalent: "")
    }

    @objc private func selectRetention(_ sender: NSMenuItem) {
        guard let retention = MemoRetention(rawValue: sender.tag) else { return }
        saver.setRetention(retention)
    }

    @objc private func toggleExclusion() {
        controller.setExcludedFromSaving(!controller.isActiveSessionExcludedFromSaving)
        saver.saveNow()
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
