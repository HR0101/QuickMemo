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

    private var automationWarningText: String?

    private var warningMenuItem: NSMenuItem?
    private var toggleMenuItem: NSMenuItem?
    private var privacyMenuItem: NSMenuItem?
    private var captureMenuItem: NSMenuItem?
    private var pinMenuItem: NSMenuItem?
    private var copyMenuItem: NSMenuItem?
    private var clearMenuItem: NSMenuItem?
    private var sessionsSubmenuItem: NSMenuItem?
    private var sessionsSubmenu: NSMenu?
    private var hotkeySubmenu: NSMenu?
    private var opacitySubmenu: NSMenu?
    private var colorSubmenu: NSMenu?
    private var exportDirMenuItem: NSMenuItem?
    private var quitMenuItem: NSMenuItem?
    private var templatesMenuController: TemplatesMenuController?
    private var savingMenuController: SavingMenuController?
    private var noteArchiver: NoteArchiver?
    private var noteMenuController: NoteMenuController?
    private let loginItemMenuController = LoginItemMenuController()
    /// 現在のタブを調べている間に，ショートカットを繰り返し受け付けないようにする．
    private var isHotkeyPending = false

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
        let isLoginLaunch = LoginItemMenuController.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)

        let controller = MemoWindowController { [weak self] in
            self?.updateTabTracking()
            self?.memoSaver?.scheduleSave()
            self?.refreshStatusMenuItems()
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

        controller.onSendToTerminalRequested = { [weak contextWatcher, weak controller] contextID, explicitHandle, text, submit in
            contextWatcher?.sendTextToTerminal(
                contextID: contextID,
                explicitTerminalHandle: explicitHandle,
                text: text,
                submit: submit
            ) { result in
                controller?.notifyTerminalSendCompleted(result)
            }
        }

        contextWatcher.onObservation = { [weak self] observation in
            guard let self, let controller = self.windowController else { return }
            switch observation {
            case .terminal(_, let contextID, let label, let windowFrame):
                self.automationWarningText = nil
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
                self.automationWarningText = L10n.tr(
                    ja: "\(appName) のタブ追従にオートメーション許可が必要です（クリックで設定を開く）",
                    en: "Allow Automation for \(appName) in System Settings (click to open)"
                )
                self.refreshStatusMenuItems()
            }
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
        hkManager.register(preset: AppPreferences.shared.hotkeyPreset)
        self.hotkeyManager = hkManager

        let saver = MemoSaver(controller: controller, watcher: contextWatcher)
        self.memoSaver = saver
        self.templatesMenuController = TemplatesMenuController(controller: controller)

        let archiver = NoteArchiver(controller: controller, watcher: contextWatcher)
        archiver.onMemoRemoved = { [weak saver] in
            saver?.saveNow()
        }
        controller.onFinishRequested = { [weak archiver] contextID in
            archiver?.archive(contextID) ?? .failure(NoteFolderNotSetError())
        }
        self.noteArchiver = archiver
        self.savingMenuController = SavingMenuController(controller: controller, saver: saver, archiver: archiver)
        self.noteMenuController = NoteMenuController(controller: controller, archiver: archiver)
        archiver.updateTimer()

        setupStatusItem()
        saver.restore()
        updateTabTracking()
        contextWatcher.start()

        let server = IPCServer { [weak self] request, reply in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else {
                        reply(IPCResponse(ok: false, message: "Application unavailable"))
                        return
                    }
                    self.handleIPCRequest(request, reply: reply)
                }
            }
        }
        do {
            try server.start()
            self.ipcServer = server
        } catch {
            fputs("QuickMemo failed to start IPC server: \(error.localizedDescription)\n", stderr)
        }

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

        let warnItem = NSMenuItem(
            title: "",
            action: #selector(openAutomationSettings),
            keyEquivalent: ""
        )
        warnItem.target = self
        warnItem.isHidden = true
        menu.addItem(warnItem)
        self.warningMenuItem = warnItem

        let toggleItem = NSMenuItem(
            title: L10n.tr(ja: "現在のタブのメモを表示", en: "Show Current Tab Memo"),
            action: #selector(menuToggleWindow),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)
        self.toggleMenuItem = toggleItem

        let privacyItem = NSMenuItem(
            title: L10n.tr(ja: "プライバシーモード（メモを隠す）", en: "Privacy Mode (Hide Memos)"),
            action: #selector(menuTogglePrivacyMode),
            keyEquivalent: ""
        )
        privacyItem.target = self
        menu.addItem(privacyItem)
        self.privacyMenuItem = privacyItem

        let captureItem = NSMenuItem(
            title: L10n.tr(ja: "画面共有・録画にメモを映さない", en: "Exclude Memos from Screen Sharing and Recording"),
            action: #selector(menuToggleCaptureExclusion),
            keyEquivalent: ""
        )
        captureItem.target = self
        menu.addItem(captureItem)
        self.captureMenuItem = captureItem

        let pinItem = NSMenuItem(
            title: L10n.tr(ja: "常に最前面に表示", en: "Always on Top"),
            action: #selector(menuTogglePin),
            keyEquivalent: ""
        )
        pinItem.target = self
        menu.addItem(pinItem)
        self.pinMenuItem = pinItem

        let colorMenu = NSMenu(title: L10n.tr(ja: "カラーラベル", en: "Color Tag"))
        for tag in MemoColorTag.allCases {
            let ci = NSMenuItem(title: tag.displayName, action: #selector(menuSelectColor(_:)), keyEquivalent: "")
            ci.target = self
            ci.representedObject = tag.rawValue
            colorMenu.addItem(ci)
        }
        let colorParent = NSMenuItem(title: L10n.tr(ja: "カラーラベル", en: "Color Tag"), action: nil, keyEquivalent: "")
        colorParent.submenu = colorMenu
        menu.addItem(colorParent)
        self.colorSubmenu = colorMenu

        menu.addItem(.separator())

        let copyItem = NSMenuItem(
            title: L10n.tr(ja: "全文をコピー", en: "Copy All"),
            action: #selector(menuCopyAll),
            keyEquivalent: ""
        )
        copyItem.target = self
        menu.addItem(copyItem)
        self.copyMenuItem = copyItem

        let saveAsItem = NSMenuItem(
            title: L10n.tr(ja: "Markdown として保存…", en: "Save as Markdown…"),
            action: #selector(menuExportSaveAs),
            keyEquivalent: ""
        )
        saveAsItem.target = self
        menu.addItem(saveAsItem)

        let quickSaveItem = NSMenuItem(
            title: L10n.tr(ja: "クイック保存 (Markdown)", en: "Quick Export (Markdown)"),
            action: #selector(menuQuickExport),
            keyEquivalent: ""
        )
        quickSaveItem.target = self
        menu.addItem(quickSaveItem)

        let clearItem = NSMenuItem(
            title: L10n.tr(ja: "このタブのメモをクリア", en: "Clear Current Tab Memo"),
            action: #selector(menuClearMemo),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)
        self.clearMenuItem = clearItem

        menu.addItem(.separator())

        if let templatesMenuController {
            menu.addItem(templatesMenuController.makeMenuItem())
        }

        let sessionsMenu = NSMenu(title: L10n.tr(ja: "タブ別メモ一覧", en: "Tab Memos"))
        let sessionsItem = NSMenuItem(title: L10n.tr(ja: "タブ別メモ一覧", en: "Tab Memos"), action: nil, keyEquivalent: "")
        sessionsItem.submenu = sessionsMenu
        menu.addItem(sessionsItem)
        self.sessionsSubmenu = sessionsMenu
        self.sessionsSubmenuItem = sessionsItem

        let clearAllItem = NSMenuItem(
            title: L10n.tr(ja: "すべてのタブのメモをクリア", en: "Clear All Tab Memos"),
            action: #selector(menuClearAllMemos),
            keyEquivalent: ""
        )
        clearAllItem.target = self
        menu.addItem(clearAllItem)

        menu.addItem(.separator())

        let hkMenu = NSMenu(title: L10n.tr(ja: "グローバルショートカット", en: "Global Shortcut"))
        for preset in GlobalHotkeyPreset.allCases {
            let hItem = NSMenuItem(title: preset.displayName, action: #selector(menuSelectHotkey(_:)), keyEquivalent: "")
            hItem.target = self
            hItem.representedObject = preset.rawValue
            hkMenu.addItem(hItem)
        }
        let hkParent = NSMenuItem(title: L10n.tr(ja: "グローバルショートカット", en: "Global Shortcut"), action: nil, keyEquivalent: "")
        hkParent.submenu = hkMenu
        menu.addItem(hkParent)
        self.hotkeySubmenu = hkMenu

        let opMenu = NSMenu(title: L10n.tr(ja: "ウインドウ不透明度", en: "Window Opacity"))
        for pct in [100, 92, 82, 70, 58] {
            let oItem = NSMenuItem(title: "\(pct)%", action: #selector(menuSelectOpacity(_:)), keyEquivalent: "")
            oItem.target = self
            oItem.tag = pct
            opMenu.addItem(oItem)
        }
        let opParent = NSMenuItem(title: L10n.tr(ja: "ウインドウ不透明度", en: "Window Opacity"), action: nil, keyEquivalent: "")
        opParent.submenu = opMenu
        menu.addItem(opParent)
        self.opacitySubmenu = opMenu

        let exportDirItem = NSMenuItem(
            title: L10n.tr(ja: "クイック保存先を変更…", en: "Choose Quick Export Folder…"),
            action: #selector(menuChooseExportDirectory),
            keyEquivalent: ""
        )
        exportDirItem.target = self
        if let savingMenuController {
            menu.addItem(savingMenuController.makeMenuItem())
        }
        if let noteMenuController {
            menu.addItem(noteMenuController.makeMenuItem())
        }
        menu.addItem(exportDirItem)
        self.exportDirMenuItem = exportDirItem

        menu.addItem(.separator())
        menu.addItem(loginItemMenuController.makeMenuItem())

        let quitItem = NSMenuItem(
            title: "",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)
        self.quitMenuItem = quitItem

        item.menu = menu
        self.statusItem = item
        refreshStatusMenuItems()
    }

    private func refreshStatusMenuItems() {
        guard let windowController else { return }

        if let warn = automationWarningText {
            warningMenuItem?.title = "⚠️ \(warn)"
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
        captureMenuItem?.state = AppPreferences.shared.isExcludedFromCapture ? .on : .off
        updateStatusIcon(isPrivacyModeOn: isPrivacyModeOn)
        pinMenuItem?.state = windowController.isPinned ? .on : .off
        copyMenuItem?.isEnabled = hasText
        clearMenuItem?.isEnabled = hasText

        quitMenuItem?.title = AppPreferences.shared.memoRetention.isEnabled
            ? L10n.tr(ja: "QuickMemo を終了", en: "Quit QuickMemo")
            : L10n.tr(ja: "QuickMemo を終了 (全メモ破棄)", en: "Quit QuickMemo (Discard All Memos)")

        let activePreset = AppPreferences.shared.hotkeyPreset
        hotkeySubmenu?.items.forEach { item in
            item.state = (item.representedObject as? String) == activePreset.rawValue ? .on : .off
        }

        let currentPct = Int((AppPreferences.shared.opacity * 100.0).rounded())
        opacitySubmenu?.items.forEach { item in
            item.state = abs(item.tag - currentPct) <= 4 ? .on : .off
        }

        let dirName = AppPreferences.shared.quickExportDirectory.lastPathComponent
        exportDirMenuItem?.title = L10n.tr(
            ja: "クイック保存先を変更… (\(dirName))",
            en: "Quick Export Folder… (\(dirName))"
        )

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
                    let colorBadge = summary.colorTag == .none ? "" : "[\(summary.colorTag.displayName)] "
                    let pageInfo = summary.pageCount > 1 ? " [P\(summary.activePageIndex + 1)/\(summary.pageCount)]" : ""
                    let item = NSMenuItem(
                        title: "\(prefix)\(colorBadge)\(summary.label)\(pageInfo) (\(L10n.charCount(summary.charCount)))",
                        action: #selector(menuSelectSession(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = summary.contextID
                    sessionsMenu.addItem(item)
                }
            }
            sessionsSubmenuItem?.title = L10n.tr(
                ja: "タブ別メモ一覧 (\(summaries.count))",
                en: "Tab Memos (\(summaries.count))"
            )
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

    func menuWillOpen(_ menu: NSMenu) {
        loginItemMenuController.refresh()
        withCurrentTab { [weak self] in
            self?.refreshStatusMenuItems()
        }
    }

    @objc private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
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

    @objc private func menuTogglePrivacyMode() {
        guard let windowController else { return }
        windowController.setPrivacyMode(!windowController.isPrivacyModeOn)
    }

    @objc private func menuToggleCaptureExclusion() {
        windowController?.setExcludedFromCapture(!AppPreferences.shared.isExcludedFromCapture)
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

    @objc private func menuClearMemo() {
        windowController?.clearMemo()
    }

    @objc private func menuClearAllMemos() {
        windowController?.clearAllSessions()
        memoSaver?.saveNow()
    }

    @objc private func menuSelectSession(_ sender: NSMenuItem) {
        guard let contextID = sender.representedObject as? String else { return }
        withCurrentTab { [weak self] in
            self?.openSession(contextID)
        }
    }

    private func openSession(_ contextID: String) {
        // 復元したメモはタブに結び付いていないため，現在のタブへ移して開く．
        if MemoArchiver.isDetached(contextID),
           let activeID = windowController?.activeContextID,
           !MemoArchiver.isDetached(activeID),
           windowController?.attachDetachedSession(contextID, to: activeID, label: nil, focus: true) == .attached
        {
            return
        }
        windowController?.activateSessionFromMenu(contextID: contextID)
    }

    @objc private func menuSelectHotkey(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = GlobalHotkeyPreset(rawValue: raw)
        else { return }
        AppPreferences.shared.hotkeyPreset = preset
        hotkeyManager?.register(preset: preset)
        refreshStatusMenuItems()
    }

    @objc private func menuSelectOpacity(_ sender: NSMenuItem) {
        windowController?.applyOpacity(Double(sender.tag) / 100.0)
    }

    @objc private func menuChooseExportDirectory() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.directoryURL = AppPreferences.shared.quickExportDirectory
        openPanel.prompt = L10n.tr(ja: "保存先に設定", en: "Choose Folder")

        activateCurrentApp()
        openPanel.begin { [weak self] response in
            guard response == .OK, let url = openPanel.url else { return }
            AppPreferences.shared.quickExportDirectory = url
            self?.refreshStatusMenuItems()
        }
    }

    private func handleIPCRequest(_ request: IPCRequest, reply sendReply: @escaping @Sendable (IPCResponse) -> Void) {
        let hiddenForPrivacy = AppPreferences.shared.isPrivacyModeOn ? true : nil
        let reply: @Sendable (IPCResponse) -> Void = { response in
            var response = response
            response.hiddenForPrivacy = hiddenForPrivacy
            sendReply(response)
        }
        guard let windowController, let watcher else {
            reply(IPCResponse(ok: false, message: "Application not ready"))
            return
        }

        if request.command != .ping {
            hasReceivedIPC = true
            fallbackShowWorkItem?.cancel()
            fallbackShowWorkItem = nil
        }

        switch request.command {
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
                windowController.allSessions(), query: request.text ?? "", updatedSince: request.updatedSince
            )
            reply(IPCResponse(ok: true, searchResults: results))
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

        let explicitHandle = request.context?.terminalHandle
        watcher.resolveCLIContext(request.context) { [weak self] contextID, label, _, termFrame in
            if let excluded = request.excludeFromSaving {
                windowController.setExcludedFromSaving(excluded, for: contextID)
                self?.memoSaver?.saveNow()
            }
            let effectiveHandle = explicitHandle ?? watcher.terminalHandle(for: contextID)

            switch request.command {
            case .open:
                windowController.openSession(
                    contextID: contextID,
                    label: label,
                    terminalHandle: effectiveHandle,
                    terminalWindowFrame: termFrame,
                    text: request.text,
                    replace: request.replace,
                    pin: request.pin,
                    pageIndexOneBased: request.pageIndex,
                    colorTag: request.color,
                    focus: request.focus
                )
                reply(
                    IPCResponse(
                        ok: true,
                        visible: windowController.isWindowVisible,
                        pinned: windowController.isPinned,
                        contextID: contextID,
                        label: label
                    )
                )

            case .toggle:
                windowController.toggleSession(
                    contextID: contextID,
                    label: label,
                    terminalHandle: effectiveHandle,
                    terminalWindowFrame: termFrame,
                    text: request.text,
                    replace: request.replace,
                    pin: request.pin,
                    pageIndexOneBased: request.pageIndex,
                    colorTag: request.color,
                    focus: request.focus
                )
                reply(
                    IPCResponse(
                        ok: true,
                        visible: windowController.isWindowVisible,
                        pinned: windowController.isPinned,
                        contextID: contextID,
                        label: label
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
                windowController.clearSession(
                    contextID: contextID,
                    pageIndexOneBased: request.pageIndex,
                    showWindow: request.show == true,
                    focus: request.focus,
                    label: label,
                    terminalWindowFrame: termFrame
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
                        label: label
                    )
                )

            case .copy:
                let copied = windowController.copySessionText(
                    contextID: contextID,
                    pageIndexOneBased: request.pageIndex
                )
                reply(
                    IPCResponse(
                        ok: true,
                        message: "Copied",
                        text: copied,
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
                switch windowController.exportSessionToPath(contextID: contextID, explicitPath: request.exportPath) {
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
                guard let archiver = self?.noteArchiver else {
                    reply(IPCResponse(ok: false, message: "Application not ready"))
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
                    to: contextID,
                    label: label,
                    terminalWindowFrame: termFrame,
                    focus: request.focus,
                    controller: windowController
                ))

            case .ping, .list, .search, .quit:
                break
            }
        }
    }
}

extension AppDelegate {
    private static var savingIsOffMessage: String {
        L10n.tr(
            ja: "メモの保存がオフのため検索できません．メニューバーの「メモの保存」で期間を選んでください",
            en: "Search needs saving to be on. Choose a period under \"Save Memos\" in the menu bar"
        )
    }

    private static func restore(
        id: String?,
        to contextID: String,
        label: String,
        terminalWindowFrame: NSRect?,
        focus: Bool,
        controller: MemoWindowController
    ) -> IPCResponse {
        let requestedID = id.map { MemoArchiver.isDetached($0) ? $0 : MemoArchiver.detachedPrefix + $0 }
        guard let sourceID = requestedID ?? controller.detachedSessions.first?.contextID else {
            return IPCResponse(ok: false, message: L10n.tr(ja: "復元できるメモはありません", en: "No memos to restore"))
        }
        switch controller.attachDetachedSession(
            sourceID, to: contextID, label: label, terminalWindowFrame: terminalWindowFrame, focus: focus
        ) {
        case .attached:
            return IPCResponse(ok: true, visible: controller.isWindowVisible, contextID: contextID, label: label)
        case .notFound:
            return IPCResponse(
                ok: false, message: L10n.tr(ja: "メモが見つかりません: \(sourceID)", en: "Memo not found: \(sourceID)")
            )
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
