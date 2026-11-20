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

    private var automationWarningText: String?

    private var warningMenuItem: NSMenuItem?
    private var toggleMenuItem: NSMenuItem?
    private var pinMenuItem: NSMenuItem?
    private var copyMenuItem: NSMenuItem?
    private var clearMenuItem: NSMenuItem?
    private var sessionsSubmenuItem: NSMenuItem?
    private var sessionsSubmenu: NSMenu?
    private var hotkeySubmenu: NSMenu?
    private var opacitySubmenu: NSMenu?
    private var colorSubmenu: NSMenu?
    private var exportDirMenuItem: NSMenuItem?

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

        let controller = MemoWindowController { [weak self] in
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

        let hkManager = GlobalHotkeyManager()
        hkManager.onHotKeyPressed = { [weak controller] in
            controller?.handleGlobalHotkey()
        }
        hkManager.register(preset: AppPreferences.shared.hotkeyPreset)
        self.hotkeyManager = hkManager

        setupStatusItem()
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
        } else {
            controller.reopenLastActiveOrDefault()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController?.reopenLastActiveOrDefault()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager?.unregisterAll()
        watcher?.stop()
        ipcServer?.stop()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "QuickMemo")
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
        menu.addItem(exportDirItem)
        self.exportDirMenuItem = exportDirItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.tr(ja: "QuickMemo を終了 (全メモ破棄)", en: "Quit QuickMemo (Discard All Memos)"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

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
        pinMenuItem?.state = windowController.isPinned ? .on : .off
        copyMenuItem?.isEnabled = hasText
        clearMenuItem?.isEnabled = hasText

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

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshStatusMenuItems()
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
            windowController.reopenLastActiveOrDefault()
        }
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
    }

    @objc private func menuSelectSession(_ sender: NSMenuItem) {
        guard let contextID = sender.representedObject as? String else { return }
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

    private func handleIPCRequest(_ request: IPCRequest, reply: @escaping @Sendable (IPCResponse) -> Void) {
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

        case .clear where request.all == true:
            windowController.clearAllSessions()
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
        watcher.resolveCLIContext(request.context) { contextID, label, _, termFrame in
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

            case .ping, .list, .quit:
                break
            }
        }
    }
}

let waitForIPC = CommandLine.arguments.contains("--wait-ipc")
let app = NSApplication.shared
let delegate = AppDelegate(waitForIPC: waitForIPC)
app.delegate = delegate
app.run()
