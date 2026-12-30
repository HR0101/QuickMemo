import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let waitForIPC: Bool
    private var hasReceivedIPC = false
    private var fallbackShowWorkItem: DispatchWorkItem?
    private var windowController: MemoWindowController?
    private var watcher: TerminalContextWatcher?
    private var hotkeyManager: GlobalHotkeyManager?
    private var ipcServer: IPCServer?
    private var statusItem: NSStatusItem?
    private var memoSaver: MemoSaver?

    /// オートメーションの許可がないターミナル．
    private var automationDeniedApp: String?

    private var warningMenuItem: NSMenuItem?
    private var toggleMenuItem: NSMenuItem?
    private var privacyMenuItem: NSMenuItem?
    private var pinMenuItem: NSMenuItem?
    /// 保存などの失敗を，サブメニューを開かなくても気付けるように知らせる．
    private var failureMenuItem: NSMenuItem?
    private var commandFailureMenuItem: NSMenuItem?
    private var hotkeyFailureMenuItem: NSMenuItem?
    /// コマンドを受け付けられない理由．
    private var commandFailure: String?
    /// メモに文字があるときだけ選べる項目．
    private var textMenuItems: [NSMenuItem] = []
    private var finishMenuItem: NSMenuItem?
    private var openNoteMenuItem: NSMenuItem?
    private var exclusionMenuItem: NSMenuItem?
    private var sessionsSubmenuItem: NSMenuItem?
    private var sessionsSubmenu: NSMenu?
    private var colorSubmenu: NSMenu?
    private var quitMenuItem: NSMenuItem?
    private var templatesMenuController: TemplatesMenuController?
    private var noteArchiver: NoteArchiver?
    private var lockObserver: LockObserver?
    private var settingsWindowController: SettingsWindowController?
    /// 現在のタブを調べている間に，ショートカットを繰り返し受け付けないようにする．
    private var isHotkeyPending = false
    private var isStatusMenuOpen = false

    init(waitForIPC: Bool) {
        self.waitForIPC = waitForIPC
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        let probe = IPCClient()
        if probe.isServerReachable() {
            if !waitForIPC {
                _ = try? probe.send(IPCRequest(command: .open, focus: true))
            }
            NSApp.terminate(nil)
            return
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let isLoginLaunch = LoginItemController.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)

        let controller = MemoWindowController { [weak self] in
            self?.updateTabTracking()
            self?.memoSaver?.scheduleSave()
            self?.refreshStatusItem()
            self?.settingsWindowController?.refresh()
        }
        controller.onSettingsRequested = { [weak self] tab in
            self?.showSettings(tab)
        }
        self.windowController = controller
        NSApp.mainMenu = MainMenuBuilder.build(target: controller)

        let contextWatcher = TerminalContextWatcher()
        self.watcher = contextWatcher

        controller.onReturnFocusToTerminal = { [weak contextWatcher] in
            if let termApp = contextWatcher?.lastTerminalApplication {
                termApp.activate()
            } else {
                NSApp.hide(nil)
            }
        }

        controller.onSendToTerminalRequested = { [weak contextWatcher] request, completion in
            contextWatcher?.sendTextToTerminal(
                contextID: request.contextID,
                explicitTerminalHandle: request.terminalHandle,
                text: request.text.text,
                submit: request.submit,
                staysInMemo: request.staysInMemo,
                completion: completion
            )
        }

        controller.canSendDirectly = { [weak contextWatcher] contextID, terminalHandle in
            contextWatcher?.canSendDirectly(to: contextID, terminalHandle: terminalHandle) == true
        }
        controller.onBroadcastRequested = { [weak contextWatcher] text, targets, submit, completion in
            contextWatcher?.broadcast(text, to: targets, submit: submit, completion: completion)
        }

        controller.onWorkingFolderRequested = { [weak contextWatcher] contextID in
            contextWatcher?.workingFolder(for: contextID)
        }

        controller.onTerminalReadRequested = { [weak contextWatcher] contextID, terminalHandle, completion in
            guard let contextWatcher else {
                completion(.failed)
                return
            }
            contextWatcher.readText(contextID: contextID, explicitTerminalHandle: terminalHandle, completion: completion)
        }

        contextWatcher.onObservation = { [weak self] observation in
            guard let self, let controller = self.windowController else { return }
            switch observation {
            case .terminal(_, let contextID, let label, let windowFrame):
                self.automationDeniedApp = nil
                let handle = self.watcher?.terminalHandle(for: contextID)
                controller.switchToTerminalContext(
                    contextID: contextID,
                    label: label,
                    terminalHandle: handle,
                    terminalWindowFrame: windowFrame
                )
            case .otherApp:
                controller.hideTemporarily()
            case .automationDenied(let appName):
                self.automationDeniedApp = appName
                self.refreshStatusMenuItems()
            }
        }

        contextWatcher.onSendDenied = { [weak self] appName in
            self?.automationDeniedApp = appName
            self?.refreshStatusMenuItems()
            self?.windowController?.notifySendDenied()
        }

        contextWatcher.onLabelUpdated = { [weak self] contextID, newLabel in
            self?.windowController?.updateLabel(newLabel, for: contextID)
        }

        contextWatcher.onTabsInvalidated = { [weak controller] contextIDs in
            controller?.detachSessions(contextIDs)
        }

        let hkManager = GlobalHotkeyManager()
        hkManager.onHotKeyPressed = { [weak self] in
            self?.handleHotkey()
        }
        hkManager.register(AppPreferences.shared.hotkey)
        self.hotkeyManager = hkManager

        let saver = MemoSaver(controller: controller, watcher: contextWatcher)
        self.memoSaver = saver
        controller.onTextSent = { [weak saver] item in
            saver?.recordSent(item)
        }
        controller.onSendHistoryRequested = { [weak saver] in
            saver.flatMap { $0.retention.isEnabled ? $0.history : nil }
        }
        let templates = TemplatesMenuController(controller: controller)
        self.templatesMenuController = templates
        controller.onPaletteCommandsRequested = { [weak templates] in
            templates?.paletteCommands() ?? []
        }

        let archiver = NoteArchiver(controller: controller, watcher: contextWatcher)
        archiver.onMemoRemoved = { [weak saver] in
            saver?.saveNow()
        }
        controller.onFinishRequested = { [weak archiver] contextID in
            archiver?.archive(contextID) ?? .failure(NoteFolderNotSetError())
        }
        controller.onOpenNoteRequested = { [weak archiver] contextID in
            archiver?.openNote(for: contextID) ?? .failure(NoteFolderNotSetError())
        }
        self.noteArchiver = archiver
        controller.decisionKeeper = DecisionKeeper { [weak contextWatcher] contextID in
            contextWatcher?.workingFolder(for: contextID)
        }
        let showErrorChange: () -> Void = { [weak self] in
            self?.refreshStatusMenuItems()
            self?.settingsWindowController?.refresh()
        }
        saver.onErrorChanged = showErrorChange
        archiver.onErrorChanged = showErrorChange
        archiver.updateTimer()

        lockObserver = LockObserver { [weak controller] in
            controller?.hideOnLock()
        }

        PastedImageStore().removeExpired()
        setupStatusItem()
        saver.restore()
        updateTabTracking()
        contextWatcher.start()

        startCommandServer()

        if waitForIPC {
            let item = DispatchWorkItem { [weak self] in
                guard let self, !self.hasReceivedIPC else { return }
                self.windowController?.reopenLastActiveOrDefault()
            }
            fallbackShowWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: item)
        } else if !isLoginLaunch {
            // ログイン時は，ショートカットを使えるようにメニューバーで待つだけにする．
            controller.reopenLastActiveOrDefault()
        }
    }

    /// 失敗したときは，メニューバーに理由を出し，そこからやり直せるようにする．
    @objc private func startCommandServer() {
        let server = IPCServer { [weak self] request, reply in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else {
                        reply(IPCResponse(ok: false, message: Self.notReadyMessage))
                        return
                    }
                    self.handleIPCRequest(request, reply: reply)
                }
            }
        }
        do {
            try server.start()
            ipcServer = server
            commandFailure = nil
        } catch {
            commandFailure = error.localizedDescription
            fputs("QuickMemo failed to start IPC server: \(error.localizedDescription)\n", stderr)
        }
        refreshStatusMenuItems()
    }

    private static var notReadyMessage: String {
        L10n.tr(ja: "QuickMemo の準備ができていません．もう一度実行してください", en: "QuickMemo is not ready. Try again")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        withCurrentTab { [weak self] in
            self?.windowController?.reopenLastActiveOrDefault()
        }
        return true
    }

    private func updateTabTracking() {
        guard let watcher, let windowController else { return }
        watcher.setTrackingEnabled(windowController.hasTabMemo)
    }

    /// メモがない間はタブを追っていないため，現在のタブを確かめてから処理する．
    private func withCurrentTab(_ action: @escaping @MainActor () -> Void) {
        guard let watcher, let windowController else { return }
        watcher.refreshCurrentTab(activeContextID: windowController.activeContextID) { [weak windowController] isKnown in
            if !isKnown {
                windowController?.forgetActiveTab()
            }
            action()
        }
    }

    private func handleHotkey() {
        guard !isHotkeyPending else { return }
        isHotkeyPending = true
        withCurrentTab { [weak self] in
            self?.isHotkeyPending = false
            self?.windowController?.handleGlobalHotkey()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        memoSaver?.saveBeforeQuit()
        hotkeyManager?.unregisterAll()
        lockObserver?.stop()
        watcher?.stop()
        ipcServer?.stop()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.toolTip = L10n.tr(ja: "QuickMemo (タブ別一時メモ)", en: "QuickMemo (Per-Tab Notes)")
        }

        let menu = NSMenu()
        menu.delegate = self

        let warnItem = addItem(to: menu, title: "", action: #selector(showAutomationHelp))
        warnItem.isHidden = true
        warningMenuItem = warnItem
        let failureItem = addItem(to: menu, title: "", action: #selector(menuOpenSavingSettings))
        failureItem.isHidden = true
        failureMenuItem = failureItem
        let hotkeyItem = addItem(to: menu, title: "", action: #selector(menuOpenGeneralSettings))
        hotkeyItem.isHidden = true
        hotkeyFailureMenuItem = hotkeyItem
        let commandItem = addItem(to: menu, title: "", action: #selector(startCommandServer))
        commandItem.isHidden = true
        commandFailureMenuItem = commandItem

        toggleMenuItem = addItem(
            to: menu,
            title: L10n.tr(ja: "現在のタブのメモを表示", en: "Show Current Tab Memo"),
            action: #selector(menuToggleWindow)
        )
        let sessionsMenu = NSMenu()
        sessionsSubmenu = sessionsMenu
        sessionsSubmenuItem = addSubmenu(sessionsMenu, to: menu, title: L10n.tr(ja: "タブ別メモ一覧", en: "Tab Memos"))
        privacyMenuItem = addItem(
            to: menu,
            title: L10n.tr(ja: "プライバシーモード（メモを隠す）", en: "Privacy Mode (Hide Memos)"),
            action: #selector(menuTogglePrivacyMode)
        )

        menu.addItem(.separator())
        addSubmenu(makeMemoMenu(), to: menu, title: L10n.tr(ja: "このメモ", en: "This Memo"))
        addItem(to: menu, title: L10n.tr(ja: "設定…", en: "Settings…"), action: #selector(menuOpenSettings))
            .keyEquivalent = ","

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
        quitMenuItem = quitItem

        item.menu = menu
        statusItem = item
        refreshStatusMenuItems()
    }

    private func addItem(to menu: NSMenu, title: String, action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @discardableResult
    private func addSubmenu(_ submenu: NSMenu, to menu: NSMenu, title: String) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    /// 現在のタブのメモに対する操作．
    private func makeMemoMenu() -> NSMenu {
        let menu = NSMenu()
        // メモが空のときは選べないようにする項目があるため，自分で切り替える．
        menu.autoenablesItems = false
        textMenuItems = [
            addItem(to: menu, title: L10n.tr(ja: "全文をコピー", en: "Copy All"), action: #selector(menuCopyAll)),
            addItem(
                to: menu,
                title: L10n.tr(ja: "Markdown として保存…", en: "Save as Markdown…"),
                action: #selector(menuExportSaveAs)
            ),
            addItem(
                to: menu,
                title: L10n.tr(ja: "クイック保存 (Markdown)", en: "Quick Export (Markdown)"),
                action: #selector(menuQuickExport)
            ),
        ]
        let finishItem = addItem(to: menu, title: HeaderItem.finish.displayName, action: #selector(menuFinishMemo))
        finishMenuItem = finishItem
        textMenuItems.append(finishItem)
        openNoteMenuItem = addItem(to: menu, title: MemoWindowController.openNoteTitle, action: #selector(menuOpenNote))
        if let templatesMenuController {
            menu.addItem(templatesMenuController.makeMenuItem())
        }

        menu.addItem(.separator())
        let colorMenu = NSMenu()
        for tag in MemoColorTag.allCases {
            let item = addItem(to: colorMenu, title: tag.displayName, action: #selector(menuSelectColor(_:)))
            item.representedObject = tag.rawValue
        }
        colorSubmenu = colorMenu
        addSubmenu(colorMenu, to: menu, title: L10n.tr(ja: "カラーラベル", en: "Color Tag"))
        pinMenuItem = addItem(to: menu, title: HeaderItem.pin.displayName, action: #selector(menuTogglePin))
        exclusionMenuItem = addItem(
            to: menu,
            title: L10n.tr(ja: "このメモは保存しない（QuickMemo の終了まで）", en: "Don't Save This Memo (Until QuickMemo Quits)"),
            action: #selector(menuToggleExclusion)
        )

        menu.addItem(.separator())
        textMenuItems.append(addItem(to: menu, title: HeaderItem.clear.displayName, action: #selector(menuClearMemo)))
        return menu
    }

    private func refreshStatusMenuItems() {
        guard let windowController else { return }

        if let appName = automationDeniedApp {
            warningMenuItem?.title = L10n.tr(
                ja: "⚠️ \(appName) を操作する許可がありません（直し方を表示）", en: "⚠️ Not Allowed to Control \(appName) (Show How to Fix)"
            )
            warningMenuItem?.isHidden = false
        } else {
            warningMenuItem?.isHidden = true
        }

        let visible = windowController.isWindowVisible
        let hasText = !windowController.currentText.isEmpty
        toggleMenuItem?.title = visible
            ? L10n.tr(ja: "現在のタブのメモを閉じる", en: "Close Current Tab Memo")
            : L10n.tr(ja: "現在のタブのメモを表示", en: "Show Current Tab Memo")
        let isPrivacyModeOn = windowController.isPrivacyModeOn
        toggleMenuItem?.isHidden = isPrivacyModeOn
        privacyMenuItem?.state = isPrivacyModeOn ? .on : .off
        updateStatusIcon(isPrivacyModeOn: isPrivacyModeOn)
        pinMenuItem?.state = windowController.isPinned ? .on : .off
        textMenuItems.forEach { $0.isEnabled = hasText }
        finishMenuItem?.isHidden = AppPreferences.shared.noteFolder == nil
        openNoteMenuItem?.isHidden = AppPreferences.shared.noteFolder == nil
        exclusionMenuItem?.state = windowController.isActiveSessionExcludedFromSaving ? .on : .off

        let warning = savingWarning()
        failureMenuItem?.title = warning ?? ""
        failureMenuItem?.isHidden = warning == nil
        refreshStartupWarnings()

        quitMenuItem?.title = memoSaver?.isSaving == true
            ? L10n.tr(ja: "QuickMemo を終了", en: "Quit QuickMemo")
            : L10n.tr(ja: "QuickMemo を終了 (全メモ破棄)", en: "Quit QuickMemo (Discard All Memos)")

        let summaries = windowController.sessionSummaries()
        let activeColor = summaries.first(where: { $0.isActive })?.colorTag ?? .none
        colorSubmenu?.items.forEach { item in
            item.state = (item.representedObject as? String) == activeColor.rawValue ? .on : .off
        }

        if let sessionsMenu = sessionsSubmenu {
            sessionsMenu.removeAllItems()
            if summaries.isEmpty {
                let emptyItem = NSMenuItem(
                    title: L10n.tr(ja: "（保持中のメモなし）", en: "(No active memos)"),
                    action: nil,
                    keyEquivalent: ""
                )
                emptyItem.isEnabled = false
                sessionsMenu.addItem(emptyItem)
            } else {
                for summary in summaries {
                    let prefix = summary.isActive ? "● " : (summary.isOpen ? "○ " : "  ")
                    let item = NSMenuItem(
                        title: prefix + summary.menuTitle,
                        action: #selector(menuSelectSession(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = summary.contextID
                    sessionsMenu.addItem(item)
                }
                sessionsMenu.addItem(.separator())
                _ = addItem(
                    to: sessionsMenu,
                    title: L10n.tr(ja: "すべてのタブのメモをクリア", en: "Clear All Tab Memos"),
                    action: #selector(menuClearAllMemos)
                )
            }
            addDeletedMemos(windowController.recentlyDeletedMemos, to: sessionsMenu)
            sessionsSubmenuItem?.title = L10n.tr(
                ja: "タブ別メモ一覧 (\(summaries.count))",
                en: "Tab Memos (\(summaries.count))"
            )
        }
    }

    private func refreshStartupWarnings() {
        let hotkey = hotkeyManager?.isUnavailable == true ? AppPreferences.shared.hotkey?.displayName : nil
        hotkeyFailureMenuItem?.title = hotkey.map {
            L10n.tr(ja: "⚠️ \($0) を登録できませんでした（変更…）", en: "⚠️ Could Not Register \($0) (Change…)")
        } ?? ""
        hotkeyFailureMenuItem?.isHidden = hotkey == nil
        commandFailureMenuItem?.title = commandFailure.map {
            L10n.tr(ja: "⚠️ コマンドを受け付けられません（もう一度試す）: \($0)", en: "⚠️ Commands Are Unavailable (Try Again): \($0)")
        } ?? ""
        commandFailureMenuItem?.isHidden = commandFailure == nil
    }

    private func addDeletedMemos(_ memos: [DeletedMemo], to menu: NSMenu) {
        guard !memos.isEmpty else { return }
        let submenu = NSMenu()
        let timeFormatter = DateFormatter()
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        for memo in memos {
            let time = timeFormatter.string(from: memo.deletedAt)
            let count = L10n.charCount(memo.session.totalCharCount)
            let item = addItem(
                to: submenu, title: "\(time)  \(memo.session.displayName) (\(count))", action: #selector(menuRestoreDeletedMemo(_:))
            )
            item.representedObject = memo.id
        }
        menu.addItem(.separator())
        addSubmenu(submenu, to: menu, title: L10n.tr(ja: "消したメモを現在のタブに戻す", en: "Restore Deleted Memo to Current Tab"))
    }

    /// 文字を入力するたびに呼ばれるため，メニューの項目は，開いている間だけ作り直す．
    private func refreshStatusItem() {
        if isStatusMenuOpen {
            refreshStatusMenuItems()
        } else if let windowController {
            updateStatusIcon(isPrivacyModeOn: windowController.isPrivacyModeOn)
        }
    }

    /// メモが出ない理由に気付けるよう，プライバシーモード中はアイコンを変える．
    private func updateStatusIcon(isPrivacyModeOn: Bool) {
        let description = isPrivacyModeOn
            ? L10n.tr(ja: "QuickMemo（プライバシーモード）", en: "QuickMemo (Privacy Mode)")
            : "QuickMemo"
        guard let button = statusItem?.button, button.image?.accessibilityDescription != description else { return }
        button.image = NSImage(
            systemSymbolName: isPrivacyModeOn ? "eye.slash" : "note.text", accessibilityDescription: description
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshStatusMenuItems()
    }

    func menuDidClose(_ menu: NSMenu) {
        isStatusMenuOpen = false
    }

    func menuWillOpen(_ menu: NSMenu) {
        isStatusMenuOpen = true
        withCurrentTab { [weak self] in
            self?.refreshStatusMenuItems()
        }
    }

    @objc private func showAutomationHelp() {
        guard let automationDeniedApp else { return }
        AutomationAccess.showHelp(appName: automationDeniedApp)
    }

    @objc private func menuToggleWindow() {
        guard let windowController else { return }
        if windowController.isWindowVisible {
            windowController.closeCurrentSession()
        } else {
            withCurrentTab { [weak windowController] in
                windowController?.reopenLastActiveOrDefault()
            }
        }
    }

    @objc private func menuOpenSettings() {
        showSettings(nil)
    }

    @objc private func menuOpenSavingSettings() {
        showSettings(.saving)
    }

    @objc private func menuOpenGeneralSettings() {
        showSettings(.general)
    }

    private func showSettings(_ tab: SettingsTab?) {
        if settingsWindowController == nil, let windowController, let memoSaver, let noteArchiver, let hotkeyManager {
            let model = SettingsModel(
                controller: windowController, saver: memoSaver, archiver: noteArchiver, hotkeys: hotkeyManager
            )
            settingsWindowController = SettingsWindowController(model: model)
        }
        settingsWindowController?.show(tab)
    }

    @objc private func menuTogglePrivacyMode() {
        guard let windowController else { return }
        windowController.setPrivacyMode(!windowController.isPrivacyModeOn)
    }

    @objc private func menuTogglePin() {
        windowController?.togglePin()
    }

    @objc private func menuSelectColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let tag = MemoColorTag(rawValue: raw) else { return }
        windowController?.setColorTag(tag)
    }

    @objc private func menuCopyAll() {
        windowController?.copyAll()
    }

    @objc private func menuExportSaveAs() {
        windowController?.exportSaveAs()
    }

    @objc private func menuQuickExport() {
        windowController?.quickExportCurrent()
    }

    @objc private func menuFinishMemo() {
        windowController?.finishMemo()
    }

    @objc private func menuOpenNote() {
        windowController?.openNote()
    }

    @objc private func menuToggleExclusion() {
        guard let windowController else { return }
        windowController.setExcludedFromSaving(!windowController.isActiveSessionExcludedFromSaving)
        memoSaver?.saveNow()
    }

    @objc private func menuClearMemo() {
        windowController?.clearMemo()
    }

    @objc private func menuClearAllMemos() {
        windowController?.clearAllSessions()
        memoSaver?.saveNow()
    }

    @objc private func menuRestoreDeletedMemo(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        withCurrentTab { [weak self] in
            self?.windowController?.restoreDeletedMemoToCurrentTab(id)
        }
    }

    @objc private func menuSelectSession(_ sender: NSMenuItem) {
        guard let contextID = sender.representedObject as? String else { return }
        withCurrentTab { [weak self] in
            self?.openSession(contextID)
        }
    }

    private func savingWarning() -> String? {
        if let failure = memoSaver?.memoFailure ?? memoSaver?.cloud.lastErrorMessage ?? noteArchiver?.lastErrorMessage {
            return L10n.tr(ja: "⚠️ 保存できませんでした: \(failure)", en: "⚠️ Could not save: \(failure)")
        }
        if let failure = memoSaver?.historyFailure {
            return L10n.tr(ja: "⚠️ 送信履歴を保存していません: \(failure)", en: "⚠️ Send History Is Not Being Saved: \(failure)")
        }
        guard memoSaver?.hasFoundDamagedFile == true else { return nil }
        return L10n.tr(ja: "⚠️ 保存したファイルが壊れていました…", en: "⚠️ A Saved File Was Damaged…")
    }

    private func openSession(_ contextID: String) {
        windowController?.openSessionFromList(contextID)
    }

    private func handleIPCRequest(_ request: IPCRequest, reply sendReply: @escaping @Sendable (IPCResponse) -> Void) {
        let hiddenForPrivacy = AppPreferences.shared.isPrivacyModeOn ? true : nil
        let reply: @Sendable (IPCResponse) -> Void = { response in
            var response = response
            response.hiddenForPrivacy = hiddenForPrivacy
            sendReply(response)
        }
        guard let windowController, let watcher else {
            reply(IPCResponse(ok: false, message: Self.notReadyMessage))
            return
        }

        // 状態の問い合わせや，AI CLI のフックからの知らせは，利用者がメモを開いたことにはならない．
        if request.command != .ping, request.command != .agent, request.command != .readForAI, request.isQuery != true {
            hasReceivedIPC = true
            fallbackShowWorkItem?.cancel()
            fallbackShowWorkItem = nil
        }

        // 保存したメモを開けないときは，見つからない理由を伝える．
        if let memoSaver, memoSaver.isLocked,
           request.command == .search || (request.command == .restore && windowController.detachedSessions.isEmpty) {
            reply(IPCResponse(ok: false, message: memoSaver.lastErrorMessage))
            return
        }

        switch request.command {
        case .ping where request.isQuery == true:
            AutomationAccess.diagnose { reply(IPCResponse(ok: true, diagnostics: $0)) }
            return

        case .ping:
            reply(
                IPCResponse(
                    ok: true,
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: windowController.activeContextID
                )
            )
            return

        case .agent:
            watcher.identifyTab(of: request.context) { contextID in
                guard let contextID, let state = request.agentState else {
                    reply(IPCResponse(ok: false, message: L10n.tr(
                        ja: "このターミナルでは，どのタブからの知らせか分かりません",
                        en: "Cannot tell which tab this came from in this terminal"
                    )))
                    return
                }
                windowController.setAgentState(state, for: contextID)
                reply(IPCResponse(ok: true, contextID: contextID))
            }
            return

        case .readForAI:
            watcher.identifyTab(of: request.context) { contextID in
                reply(windowController.answerForAI(contextID: contextID))
            }
            return

        case .list where request.isQuery == true:
            reply(IPCResponse(ok: true, contextID: windowController.activeContextID, tabs: windowController.tabReports()))
            return

        case .print where request.isQuery == true:
            answerTabQuery(request, controller: windowController, watcher: watcher, reply: reply)
            return

        case .list:
            let summaries = windowController.sessionSummaries()
            reply(
                IPCResponse(
                    ok: true,
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: windowController.activeContextID,
                    sessions: summaries
                )
            )
            return

        case .quit:
            reply(IPCResponse(ok: true, message: "Quitting", visible: false))
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
            return

        case .search:
            guard AppPreferences.shared.memoRetention.isEnabled else {
                reply(IPCResponse(ok: false, message: Self.savingIsOffMessage))
                return
            }
            let results = MemoSearch.search(
                windowController.allSessions().filter { !$0.isHiddenFromAI }, query: request.text ?? "", updatedSince: request.updatedSince
            )
            reply(IPCResponse(ok: true, searchResults: results, tabs: request.isQuery == true ? [] : nil))
            return

        case .export where request.all == true:
            let (files, error) = windowController.exportAllSessions(to: request.exportPath)
            let message = files.isEmpty && error == nil
                ? L10n.tr(ja: "書き出すメモはありません", en: "There are no memos to export")
                : error?.localizedDescription
            reply(IPCResponse(ok: error == nil, message: message, exportPaths: files.map(\.path)))
            return

        case .clear where request.all == true:
            windowController.clearAllSessions()
            memoSaver?.saveNow()
            reply(
                IPCResponse(
                    ok: true,
                    message: "Cleared all",
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: windowController.activeContextID
                )
            )
            return

        default:
            break
        }

        watcher.resolveCLIContext(request.context) { [weak self, weak watcher] contextID, label, bundleID, termFrame in
            let carryOut: @MainActor (Bool) -> Void = { isTabViewed in
                self?.carryOut(
                    request, contextID: contextID, label: label, terminalWindowFrame: termFrame, isTabViewed: isTabViewed,
                    reply: reply
                )
            }
            guard request.command.showsMemo(show: request.show), let watcher else {
                carryOut(true)
                return
            }
            watcher.checkIsViewed(contextID: contextID, bundleID: bundleID, hint: request.context, completion: carryOut)
        }
    }
}

extension AppDelegate {
    /// 1 つのタブに対する操作を実行し，結果を返す．
    /// - Parameter isTabViewed: コマンドを実行したタブを，利用者が見ているか．
    private func carryOut(
        _ request: IPCRequest,
        contextID: String,
        label: String,
        terminalWindowFrame termFrame: NSRect?,
        isTabViewed: Bool,
        reply: @escaping @Sendable (IPCResponse) -> Void
    ) {
        guard let windowController, let watcher else {
            reply(IPCResponse(ok: false, message: Self.notReadyMessage))
            return
        }
        if let excluded = request.excludeFromSaving {
            // この後に加える文章に含まれる場合も，許可されたものとして扱う．
            windowController.setExcludedFromSaving(excluded, for: contextID, allowsFutureSecrets: true)
            memoSaver?.saveNow()
        }
        if let name = request.name {
            windowController.renameSession(name, for: contextID)
        }
        let effectiveHandle = request.context?.terminalHandle ?? watcher.terminalHandle(for: contextID)
        if request.command.releasesText, let refusal = windowController.refusalForAI(for: contextID) {
            reply(IPCResponse(ok: false, message: refusal, contextID: contextID))
            return
        }

        if request.command.needsExistingPage, request.show != true,
           let message = windowController.missingPageMessage(request.pageIndex, for: contextID)
        {
            reply(IPCResponse(ok: false, message: message, contextID: contextID))
            return
        }

        switch request.command {
        case .open:
            let isKept = windowController.openSessionFromCommand(
                contextID: contextID,
                label: label,
                terminalHandle: effectiveHandle,
                terminalWindowFrame: termFrame,
                text: request.text,
                replace: request.replace,
                pin: request.pin,
                pageIndexOneBased: request.pageIndex,
                colorTag: request.color,
                cursorOffset: request.cursorOffset,
                focus: request.focus,
                isTabViewed: isTabViewed
            )
            reply(
                IPCResponse(
                    ok: true,
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: contextID,
                    label: label,
                    keptInBackground: isKept ? true : nil
                )
            )

        case .toggle:
            let isKept = windowController.toggleSession(
                contextID: contextID,
                label: label,
                terminalHandle: effectiveHandle,
                terminalWindowFrame: termFrame,
                text: request.text,
                replace: request.replace,
                pin: request.pin,
                pageIndexOneBased: request.pageIndex,
                colorTag: request.color,
                cursorOffset: request.cursorOffset,
                focus: request.focus,
                isTabViewed: isTabViewed
            )
            reply(
                IPCResponse(
                    ok: true,
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: contextID,
                    label: label,
                    keptInBackground: isKept ? true : nil
                )
            )

        case .hide:
            windowController.hideSession(contextID: contextID)
            reply(
                IPCResponse(
                    ok: true,
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: contextID,
                    label: label
                )
            )

        case .clear:
            let isKept = windowController.clearSession(
                contextID: contextID,
                pageIndexOneBased: request.pageIndex,
                showWindow: request.show == true,
                focus: request.focus,
                label: label,
                terminalWindowFrame: termFrame,
                isTabViewed: isTabViewed
            )
            if let pin = request.pin {
                windowController.setPinned(pin, for: contextID)
            }
            reply(
                IPCResponse(
                    ok: true,
                    message: "Cleared",
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: contextID,
                    label: label,
                    keptInBackground: isKept ? true : nil
                )
            )

        case .copy:
            _ = windowController.copySessionText(
                contextID: contextID,
                pageIndexOneBased: request.pageIndex
            )
            reply(
                IPCResponse(
                    ok: true,
                    message: "Copied",
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: contextID,
                    label: label
                )
            )

        case .print:
            let content = windowController.text(for: contextID, pageIndexOneBased: request.pageIndex)
            reply(
                IPCResponse(
                    ok: true,
                    text: content,
                    visible: windowController.isWindowVisible,
                    pinned: windowController.isPinned,
                    contextID: contextID,
                    label: label
                )
            )

        case .export:
            switch windowController.exportSessionToPath(
                contextID: contextID, explicitPath: request.exportPath, pageIndexOneBased: request.pageIndex
            ) {
            case .success(let url):
                reply(
                    IPCResponse(
                        ok: true,
                        message: "Exported",
                        visible: windowController.isWindowVisible,
                        pinned: windowController.isPinned,
                        contextID: contextID,
                        label: label,
                        exportPath: url.path
                    )
                )
            case .failure(let err):
                reply(
                    IPCResponse(
                        ok: false,
                        message: err.localizedDescription,
                        contextID: contextID
                    )
                )
            }

        case .archive:
            guard let archiver = noteArchiver else {
                reply(IPCResponse(ok: false, message: Self.notReadyMessage))
                return
            }
            switch archiver.archive(contextID) {
            case .success(let url):
                reply(IPCResponse(ok: true, contextID: contextID, label: label, exportPath: url.path))
            case .failure(let error):
                reply(IPCResponse(ok: false, message: error.localizedDescription, contextID: contextID))
            }

        case .setPin:
            let targetPin = request.pin ?? !windowController.isPinned
            windowController.setPinned(targetPin, for: contextID)
            reply(
                IPCResponse(
                    ok: true,
                    visible: windowController.isWindowVisible,
                    pinned: targetPin,
                    contextID: contextID,
                    label: label
                )
            )

        case .restore:
            reply(Self.restore(
                id: request.text,
                overflow: request.overflow ?? .refuse,
                to: contextID,
                label: label,
                terminalWindowFrame: termFrame,
                focus: request.focus,
                inBackground: windowController.keepsScreen(isTabViewed: isTabViewed),
                controller: windowController
            ))

        case .undelete:
            let isKept = windowController.keepsScreen(isTabViewed: isTabViewed)
            let result = windowController.restoreDeletedMemo(
                to: contextID, label: label, terminalWindowFrame: termFrame, focus: request.focus, inBackground: isKept
            )
            reply(Self.restoreResponse(
                result,
                notFound: L10n.tr(ja: "戻せるメモはありません", en: "No deleted memos to restore"),
                contextID: contextID,
                label: label,
                isKept: isKept,
                controller: windowController
            ))

        case .ping, .agent, .readForAI, .list, .search, .quit:
            break
        }
    }

    /// 1 つのタブのメモを答える．フォルダや最後に使ったターミナルなどの記録は変えない．
    private func answerTabQuery(
        _ request: IPCRequest,
        controller: MemoWindowController,
        watcher: TerminalContextWatcher,
        reply: @escaping @Sendable (IPCResponse) -> Void
    ) {
        func answer(_ contextID: String?) {
            let report = contextID.flatMap {
                controller.tabReport(for: $0, includesText: request.show == true, pageNumber: request.pageIndex)
            }
            reply(IPCResponse(ok: true, contextID: contextID, tabs: report.map { [$0] } ?? []))
        }
        if let tabID = request.tabID {
            answer(tabID == CLIParser.activeTabName ? controller.activeContextID : tabID)
        } else {
            watcher.resolveCLIContext(request.context, recordsUse: false) { contextID, _, _, _ in
                answer(contextID)
            }
        }
    }

    private static var savingIsOffMessage: String {
        L10n.tr(
            ja: "メモの保存がオフのため検索できません．設定の「保存」にある「メモの保存」で期間を選んでください",
            en: "Search needs saving to be on. Choose a period under Settings > Saving > Save Memos"
        )
    }

    private static func restore(
        id: String?,
        overflow: PageOverflow,
        to contextID: String,
        label: String,
        terminalWindowFrame: NSRect?,
        focus: Bool,
        inBackground: Bool,
        controller: MemoWindowController
    ) -> IPCResponse {
        let requestedID = id.map { MemoArchiver.isDetached($0) ? $0 : MemoArchiver.detachedPrefix + $0 }
        guard let sourceID = requestedID ?? controller.detachedSessions.first?.contextID else {
            return IPCResponse(ok: false, message: L10n.tr(ja: "復元できるメモはありません", en: "No memos to restore"))
        }
        let result = controller.attachDetachedSession(
            sourceID, to: contextID, label: label, terminalWindowFrame: terminalWindowFrame, focus: focus, overflow: overflow,
            inBackground: inBackground
        )
        if result == .tooManyPages {
            return IPCResponse(ok: false, message: overflowMessage(freePageCount: controller.freePageCount(for: contextID)))
        }
        return restoreResponse(
            result,
            notFound: L10n.tr(ja: "メモが見つかりません: \(sourceID)", en: "Memo not found: \(sourceID)"),
            contextID: contextID,
            label: label,
            isKept: inBackground,
            controller: controller
        )
    }

    private static func overflowMessage(freePageCount: Int) -> String {
        let limit = MemoSession.maxPages
        guard freePageCount > 0 else {
            return L10n.tr(
                ja: "このタブには空きのページがありません（最大\(limit)ページ）．--restore に --merge を付けると，最後のページに追記します",
                en: "This tab has no room for more pages (up to \(limit)). Add --merge to --restore to append to the last page"
            )
        }
        return L10n.tr(
            ja: "このタブのメモと合わせて\(limit)ページを超えます．--restore に，最後のページに追記する --merge か，"
                + "\(freePageCount)ページだけ移して残りを取っておく --keep-rest を付けてください",
            en: "This would exceed \(limit) pages in this tab. Add --merge to --restore to append to the last page, "
                + "or --keep-rest to move \(freePageCount) and keep the rest saved"
        )
    }

    private static func restoreResponse(
        _ result: MemoSessionStore.AttachResult,
        notFound: String,
        contextID: String,
        label: String,
        isKept: Bool,
        controller: MemoWindowController
    ) -> IPCResponse {
        let keptInBackground = isKept ? true : nil
        switch result {
        case .attached:
            return IPCResponse(
                ok: true, visible: controller.isWindowVisible, contextID: contextID, label: label,
                keptInBackground: keptInBackground
            )
        case .partlyAttached(let remaining):
            let message = L10n.tr(
                ja: "入り切らない\(remaining)ページは，復元前のメモに残しました．もう一度 --restore で移せます",
                en: "\(remaining) page(s) did not fit and are still saved. Use --restore again to move them"
            )
            return IPCResponse(
                ok: true, message: message, visible: controller.isWindowVisible, contextID: contextID, label: label,
                keptInBackground: keptInBackground
            )
        case .notFound:
            return IPCResponse(ok: false, message: notFound)
        case .tooManyPages:
            return IPCResponse(ok: false, message: L10n.tr(
                ja: "このタブのメモと合わせて\(MemoSession.maxPages)ページを超えるため復元できません",
                en: "Restoring would exceed \(MemoSession.maxPages) pages in this tab"
            ))
        }
    }
}

let waitForIPC = CommandLine.arguments.contains("--wait-ipc")
let app = NSApplication.shared
let delegate = AppDelegate(waitForIPC: waitForIPC)
app.delegate = delegate
app.run()
