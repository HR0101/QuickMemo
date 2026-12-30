import AppKit

@MainActor
enum MainMenuBuilder {
    static func build(target controller: MemoWindowController) -> NSMenu {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "QuickMemo")
        let settingsItem = NSMenuItem(
            title: L10n.tr(ja: "設定…", en: "Settings…"),
            action: #selector(MemoWindowController.showSettings),
            keyEquivalent: ","
        )
        settingsItem.target = controller
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L10n.tr(ja: "QuickMemo を終了", en: "Quit QuickMemo"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.tr(ja: "編集", en: "Edit"))
        editMenu.addItem(withTitle: L10n.tr(ja: "取り消す", en: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(
            withTitle: L10n.tr(ja: "やり直す", en: "Redo"),
            action: Selector(("redo:")),
            keyEquivalent: "Z"
        )
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.tr(ja: "カット", en: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.tr(ja: "コピー", en: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.tr(ja: "ペースト", en: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.tr(ja: "すべてを選択", en: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())

        let checklistItem = NSMenuItem(
            title: L10n.tr(ja: "チェックリストを切り替え", en: "Toggle Checklist"),
            action: #selector(MemoWindowController.toggleChecklistLine),
            keyEquivalent: "l"
        )
        checklistItem.target = controller
        editMenu.addItem(checklistItem)

        let moveCompletedItem = NSMenuItem(
            title: L10n.tr(ja: "完了した項目を末尾へ移動", en: "Move Completed Items to End"),
            action: #selector(MemoWindowController.moveCompletedItemsToEnd),
            keyEquivalent: "L"
        )
        moveCompletedItem.keyEquivalentModifierMask = [.command, .shift]
        moveCompletedItem.target = controller
        editMenu.addItem(moveCompletedItem)

        // 誤って消さないよう，ショートカットは付けない．
        let removeCompletedItem = NSMenuItem(
            title: L10n.tr(ja: "完了した項目を削除", en: "Delete Completed Items"),
            action: #selector(MemoWindowController.removeCompletedItems),
            keyEquivalent: ""
        )
        removeCompletedItem.target = controller
        editMenu.addItem(removeCompletedItem)

        let viewModeItem = NSMenuItem(
            title: L10n.tr(ja: "閲覧モード（Markdown を整形表示）", en: "View Mode (Formatted Markdown)"),
            action: #selector(MemoWindowController.toggleViewMode),
            keyEquivalent: "e"
        )
        viewModeItem.target = controller
        editMenu.addItem(viewModeItem)

        editMenu.addItem(.separator())
        // ⇧ を含むキーは，大文字で書かないと働かない．
        let marks: [(mark: MarkdownMark, title: String, key: String, modifiers: NSEvent.ModifierFlags)] = [
            (.bold, L10n.tr(ja: "太字", en: "Bold"), "b", .command),
            (.italic, L10n.tr(ja: "斜体", en: "Italic"), "i", .command),
            (.strikethrough, L10n.tr(ja: "取り消し線", en: "Strikethrough"), "X", [.command, .shift]),
            (.code, L10n.tr(ja: "コード", en: "Code"), "c", [.command, .option]),
        ]
        for (mark, title, key, modifiers) in marks {
            let item = NSMenuItem(
                title: title, action: #selector(MemoWindowController.applyMarkdownMark(_:)), keyEquivalent: key
            )
            item.keyEquivalentModifierMask = modifiers
            item.representedObject = mark
            item.target = controller
            editMenu.addItem(item)
        }

        editMenu.addItem(.separator())

        let findItem = NSMenuItem(
            title: L10n.tr(ja: "このページを検索…", en: "Find in This Page…"),
            action: #selector(NSTextView.performFindPanelAction(_:)),
            keyEquivalent: "f"
        )
        findItem.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        editMenu.addItem(findItem)

        let findNextItem = NSMenuItem(
            title: L10n.tr(ja: "次を検索", en: "Find Next"),
            action: #selector(NSTextView.performFindPanelAction(_:)),
            keyEquivalent: "g"
        )
        findNextItem.tag = Int(NSFindPanelAction.next.rawValue)
        editMenu.addItem(findNextItem)

        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Memo menu
        let memoMenuItem = NSMenuItem()
        let memoMenu = NSMenu(title: L10n.tr(ja: "メモ", en: "Memo"))

        let paletteItem = NSMenuItem(
            title: L10n.tr(ja: "メモと操作を検索…", en: "Search Memos and Commands…"),
            action: #selector(MemoWindowController.showPalette),
            keyEquivalent: "P"
        )
        paletteItem.keyEquivalentModifierMask = [.command, .shift]
        paletteItem.target = controller
        memoMenu.addItem(paletteItem)
        let historyItem = NSMenuItem(
            title: L10n.tr(ja: "送信履歴…", en: "Send History…"),
            action: #selector(MemoWindowController.showSendHistory),
            keyEquivalent: "y"
        )
        historyItem.target = controller
        memoMenu.addItem(historyItem)
        let shortcutsItem = NSMenuItem(
            title: HeaderItem.shortcuts.displayName,
            action: #selector(MemoWindowController.toggleShortcutList),
            keyEquivalent: "/"
        )
        shortcutsItem.target = controller
        memoMenu.addItem(shortcutsItem)
        memoMenu.addItem(.separator())

        let sendPasteItem = NSMenuItem(
            title: L10n.tr(ja: "ターミナルへ貼り付け (⌘↩)", en: "Paste to Terminal (⌘↩)"),
            action: #selector(MemoWindowController.sendToTerminalPasteOnly),
            keyEquivalent: ""
        )
        sendPasteItem.target = controller
        memoMenu.addItem(sendPasteItem)

        let sendSubmitItem = NSMenuItem(
            title: L10n.tr(ja: "ターミナルへ送信して実行 (⇧⌘↩)", en: "Send & Submit to Terminal (⇧⌘↩)"),
            action: #selector(MemoWindowController.sendToTerminalAndSubmit),
            keyEquivalent: ""
        )
        sendSubmitItem.target = controller
        memoMenu.addItem(sendSubmitItem)

        let sendNextItem = NSMenuItem(
            title: L10n.tr(ja: "次の指示を送信して実行 (⌥⌘↩)", en: "Send & Submit Next Item (⌥⌘↩)"),
            action: #selector(MemoWindowController.sendNextInstruction),
            keyEquivalent: ""
        )
        sendNextItem.target = controller
        memoMenu.addItem(sendNextItem)

        let broadcastItem = NSMenuItem(
            title: L10n.tr(ja: "複数のタブへ送る…", en: "Send to Several Tabs…"),
            action: #selector(MemoWindowController.broadcastToTabs),
            keyEquivalent: ""
        )
        broadcastItem.target = controller
        memoMenu.addItem(broadcastItem)

        let importItem = NSMenuItem(
            title: L10n.tr(ja: "ターミナルの出力を取り込む", en: "Import Terminal Output"),
            action: #selector(MemoWindowController.importTerminalOutput),
            keyEquivalent: "I"
        )
        importItem.keyEquivalentModifierMask = [.command, .shift]
        importItem.target = controller
        memoMenu.addItem(importItem)

        memoMenu.addItem(.separator())

        let finishItem = NSMenuItem(
            title: L10n.tr(ja: "完了：ノートに追記してクリア", en: "Done: Append to Notes and Clear"),
            action: #selector(MemoWindowController.finishMemo),
            keyEquivalent: "D"
        )
        finishItem.keyEquivalentModifierMask = [.command, .shift]
        finishItem.target = controller
        memoMenu.addItem(finishItem)

        let openNoteItem = NSMenuItem(
            title: MemoWindowController.openNoteTitle, action: #selector(MemoWindowController.openNote), keyEquivalent: ""
        )
        openNoteItem.target = controller
        memoMenu.addItem(openNoteItem)

        for (title, action) in [
            (MemoWindowController.recordDecisionsTitle, #selector(MemoWindowController.recordDecisions)),
            (MemoWindowController.showDecisionsTitle, #selector(MemoWindowController.showDecisions)),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = controller
            memoMenu.addItem(item)
        }

        let privacyItem = NSMenuItem(
            title: L10n.tr(ja: "プライバシーモード（メモを隠す）", en: "Privacy Mode (Hide Memos)"),
            action: #selector(MemoWindowController.turnOnPrivacyMode),
            keyEquivalent: "H"
        )
        privacyItem.keyEquivalentModifierMask = [.command, .shift]
        privacyItem.target = controller
        memoMenu.addItem(privacyItem)

        let copyAllItem = NSMenuItem(
            title: L10n.tr(ja: "全文をコピー", en: "Copy All"),
            action: #selector(MemoWindowController.copyAll),
            keyEquivalent: "C"
        )
        copyAllItem.keyEquivalentModifierMask = [.command, .shift]
        copyAllItem.target = controller
        memoMenu.addItem(copyAllItem)

        let exportItem = NSMenuItem(
            title: L10n.tr(ja: "Markdown として保存…", en: "Save as Markdown…"),
            action: #selector(MemoWindowController.exportSaveAs),
            keyEquivalent: "s"
        )
        exportItem.target = controller
        memoMenu.addItem(exportItem)

        let quickExportItem = NSMenuItem(
            title: L10n.tr(ja: "クイック保存 (Markdown)", en: "Quick Export (Markdown)"),
            action: #selector(MemoWindowController.quickExportCurrent),
            keyEquivalent: "S"
        )
        quickExportItem.keyEquivalentModifierMask = [.command, .shift]
        quickExportItem.target = controller
        memoMenu.addItem(quickExportItem)

        let clearItem = NSMenuItem(
            title: L10n.tr(ja: "このページをクリア", en: "Clear Current Page"),
            action: #selector(MemoWindowController.clearMemo),
            keyEquivalent: "k"
        )
        clearItem.target = controller
        memoMenu.addItem(clearItem)

        memoMenu.addItem(.separator())

        let addPageItem = NSMenuItem(
            title: L10n.tr(ja: "サブページを追加", en: "New Sub-Page"),
            action: #selector(MemoWindowController.addSubPage),
            keyEquivalent: "t"
        )
        addPageItem.target = controller
        memoMenu.addItem(addPageItem)

        let prevPageItem = NSMenuItem(
            title: L10n.tr(ja: "前のサブページ", en: "Previous Sub-Page"),
            action: #selector(MemoWindowController.selectPreviousSubPage),
            keyEquivalent: "{"
        )
        prevPageItem.target = controller
        memoMenu.addItem(prevPageItem)

        let nextPageItem = NSMenuItem(
            title: L10n.tr(ja: "次のサブページ", en: "Next Sub-Page"),
            action: #selector(MemoWindowController.selectNextSubPage),
            keyEquivalent: "}"
        )
        nextPageItem.target = controller
        memoMenu.addItem(nextPageItem)

        let removePageItem = NSMenuItem(
            title: L10n.tr(ja: "現在のサブページを削除", en: "Close Sub-Page"),
            action: #selector(MemoWindowController.removeCurrentSubPage),
            keyEquivalent: "W"
        )
        removePageItem.keyEquivalentModifierMask = [.command, .shift]
        removePageItem.target = controller
        memoMenu.addItem(removePageItem)

        // ショートカットのない操作も加え，パレットから選べるようにする．
        for (title, action) in [
            (L10n.tr(ja: "ページを左へ移動", en: "Move Page Left"), #selector(MemoWindowController.movePageLeft)),
            (L10n.tr(ja: "ページを右へ移動", en: "Move Page Right"), #selector(MemoWindowController.movePageRight)),
            (
                L10n.tr(ja: "前のページの末尾に結合", en: "Append to the Previous Page"),
                #selector(MemoWindowController.mergePageIntoPrevious)
            ),
            (
                L10n.tr(ja: "選択範囲を新しいページに移す", en: "Move Selection to New Page"),
                #selector(MemoWindowController.extractSelectionToNewPage)
            ),
            (L10n.tr(ja: "タブの名前を変更…", en: "Rename This Tab…"), #selector(MemoWindowController.renameTab)),
        ] {
            memoMenu.addItem(withTitle: title, action: action, keyEquivalent: "").target = controller
        }

        let restoreItem = NSMenuItem(
            title: L10n.tr(ja: "消したメモを戻す", en: "Restore Deleted Memo"),
            action: #selector(MemoWindowController.restoreLastDeletedMemo),
            keyEquivalent: "T"
        )
        restoreItem.keyEquivalentModifierMask = [.command, .shift]
        restoreItem.target = controller
        memoMenu.addItem(restoreItem)

        memoMenu.addItem(.separator())

        for (idx, tag) in MemoColorTag.allCases.enumerated() {
            let colorItem = NSMenuItem(
                title: L10n.tr(ja: "カラー: \(tag.displayName)", en: "Color: \(tag.displayName)"),
                action: #selector(MemoWindowController.selectColorTagFromMenu(_:)),
                keyEquivalent: "\(idx + 1)"
            )
            colorItem.representedObject = tag.rawValue
            colorItem.target = controller
            memoMenu.addItem(colorItem)
        }

        memoMenu.addItem(.separator())

        let collapseItem = NSMenuItem(
            title: L10n.tr(ja: "ミニバーに折りたたむ / 展開", en: "Collapse / Expand Mini-Bar"),
            action: #selector(MemoWindowController.toggleCollapse),
            keyEquivalent: "m"
        )
        collapseItem.target = controller
        memoMenu.addItem(collapseItem)

        let pinItem = NSMenuItem(
            title: L10n.tr(ja: "常に最前面表示を切り替え", en: "Toggle Always on Top"),
            action: #selector(MemoWindowController.togglePin),
            keyEquivalent: "p"
        )
        pinItem.target = controller
        memoMenu.addItem(pinItem)

        let dimmerItem = NSMenuItem(
            title: L10n.tr(ja: "ウインドウを少し透明に", en: "Decrease Opacity"),
            action: #selector(MemoWindowController.decreaseOpacity),
            keyEquivalent: "["
        )
        dimmerItem.target = controller
        memoMenu.addItem(dimmerItem)

        let brighterItem = NSMenuItem(
            title: L10n.tr(ja: "ウインドウを少し濃く", en: "Increase Opacity"),
            action: #selector(MemoWindowController.increaseOpacity),
            keyEquivalent: "]"
        )
        brighterItem.target = controller
        memoMenu.addItem(brighterItem)

        memoMenu.addItem(.separator())

        let largerItem = NSMenuItem(
            title: L10n.tr(ja: "文字を大きく", en: "Zoom In"),
            action: #selector(MemoWindowController.increaseFontSize),
            keyEquivalent: "+"
        )
        largerItem.target = controller
        memoMenu.addItem(largerItem)

        let smallerItem = NSMenuItem(
            title: L10n.tr(ja: "文字を小さく", en: "Zoom Out"),
            action: #selector(MemoWindowController.decreaseFontSize),
            keyEquivalent: "-"
        )
        smallerItem.target = controller
        memoMenu.addItem(smallerItem)

        let resetFontItem = NSMenuItem(
            title: L10n.tr(ja: "文字サイズをリセット", en: "Actual Size"),
            action: #selector(MemoWindowController.resetFontSize),
            keyEquivalent: "0"
        )
        resetFontItem.target = controller
        memoMenu.addItem(resetFontItem)

        memoMenu.addItem(.separator())

        let hideItem = NSMenuItem(
            title: L10n.tr(ja: "ウインドウを閉じる", en: "Close Window"),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        memoMenu.addItem(hideItem)

        memoMenuItem.submenu = memoMenu
        mainMenu.addItem(memoMenuItem)

        return mainMenu
    }
}
