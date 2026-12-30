import AppKit

extension SessionSummary {
    /// メニューの中で，どのタブのメモかを見分けるための表示．
    var menuTitle: String {
        let color = colorTag == .none ? "" : "[\(colorTag.displayName)] "
        let page = pageCount > 1 ? " [P\(activePageIndex + 1)/\(pageCount)]" : ""
        return "\(color)\(label)\(page) (\(details))"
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

    func paletteCommands() -> [PaletteCommand] {
        let menu = NSMenu()
        menuNeedsUpdate(menu)
        return menu.items.compactMap { item in
            if item.representedObject is String {
                item.title = L10n.tr(ja: "テンプレートを挿入: \(item.title)", en: "Insert Template: \(item.title)")
            }
            return PaletteCommand(item)
        }
    }

    @objc private func insertTemplate(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        do {
            controller.insertTemplate(PromptTemplate(try templates.text(named: name)))
        } catch {
            showError(error)
        }
    }

    @objc private func saveTemplate() {
        let field = NSTextField(frame: NSRect(origin: .zero, size: Self.nameFieldSize))
        let alert = Self.makeAlert(
            message: L10n.tr(ja: "テンプレート名を入力してください", en: "Name this template"),
            actionTitle: L10n.tr(ja: "保存", en: "Save")
        )
        alert.accessoryView = field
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
        Self.makeAlert(
            message: L10n.tr(ja: "「\(name)」を上書きしますか？", en: "Replace \"\(name)\"?"),
            actionTitle: L10n.tr(ja: "上書き", en: "Replace")
        ).runModal() == .alertFirstButtonReturn
    }

    /// 日本語の「キャンセル」には Esc が自動では付かないため，ここで付ける．
    static func makeAlert(message: String, actionTitle: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: actionTitle)
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        return alert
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
