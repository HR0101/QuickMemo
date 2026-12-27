import AppKit

/// 終わったメモをノートへ追記してから消す．追記に失敗したメモは消さない．
@MainActor
final class NoteArchiver {
    /// 閉じられたタブを調べる間隔（秒）．
    private static let checkInterval: TimeInterval = 5

    private weak var controller: MemoWindowController?
    private weak var watcher: TerminalContextWatcher?
    private var timer: Timer?
    private var detector = ClosedTabDetector()
    private var pendingTerminals: Set<String> = []
    private(set) var lastErrorMessage: String?

    var onArchived: (() -> Void)?

    init(controller: MemoWindowController, watcher: TerminalContextWatcher) {
        self.controller = controller
        self.watcher = watcher
    }

    var folder: URL? {
        AppPreferences.shared.noteFolder
    }

    var isAutomatic: Bool {
        folder != nil && AppPreferences.shared.archivesClosedTabs
    }

    func setFolder(_ url: URL?) {
        AppPreferences.shared.noteFolder = url
        if url == nil {
            // 次に選んだフォルダへ，確認なしに自動で追記し始めないようにする．
            AppPreferences.shared.archivesClosedTabs = false
        }
        lastErrorMessage = nil
        updateTimer()
    }

    func setAutomatic(_ isOn: Bool) {
        AppPreferences.shared.archivesClosedTabs = isOn
        lastErrorMessage = nil
        updateTimer()
    }

    func updateTimer() {
        timer?.invalidate()
        timer = nil
        detector = ClosedTabDetector()
        guard isAutomatic else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkClosedTabs()
            }
        }
    }

    @discardableResult
    func archive(_ contextID: String, isTabClosed: Bool = false) -> Result<URL, Error> {
        guard let controller, let session = controller.sessionSnapshot(for: contextID) else {
            return .failure(NoteArchiveError.emptyMemo)
        }
        guard let folder else {
            return .failure(NoteFolderNotSetError())
        }
        do {
            let note = try NoteArchive(folder: folder).append(session)
            controller.discardFinishedMemo(contextID, isTabClosed: isTabClosed)
            detector.forget(contextID)
            lastErrorMessage = nil
            onArchived?()
            return .success(note)
        } catch {
            lastErrorMessage = error.localizedDescription
            return .failure(error)
        }
    }

    private func checkClosedTabs() {
        guard let controller, let watcher else { return }
        // 「保存しない」と指定されたメモは，自動ではファイルに残さない．
        let candidates = controller.allSessions().filter(\.isSavable).map(\.contextID)
        let byTerminal = Dictionary(grouping: candidates) { contextID in
            watcher.terminalOwner(for: contextID).flatMap { $0.isStillRunning ? $0.bundleID : nil }
        }
        for (bundleID, contextIDs) in byTerminal {
            guard let bundleID, pendingTerminals.insert(bundleID).inserted else { continue }
            watcher.listOpenTabs(bundleID: bundleID) { [weak self] openTabs in
                guard let self else { return }
                self.pendingTerminals.remove(bundleID)
                // 一覧を取得できなかったときは，閉じたかどうかを判断しない．
                guard self.isAutomatic, let openTabs else { return }
                for contextID in self.detector.closedTabs(among: Set(contextIDs), open: openTabs)
                where self.controller?.sessionSnapshot(for: contextID)?.isSavable == true {
                    self.archive(contextID, isTabClosed: true)
                }
            }
        }
    }
}

struct NoteFolderNotSetError: LocalizedError {
    var errorDescription: String? {
        L10n.tr(
            ja: "追記先が未設定です．メニューバーの「ノートへの追記」で選んでください",
            en: "No note folder is set. Choose one under \"Append to Notes\" in the menu bar"
        )
    }
}

/// メニューバーの「ノートへの追記」．
@MainActor
final class NoteMenuController: NSObject, NSMenuDelegate {
    private let controller: MemoWindowController
    private let archiver: NoteArchiver

    init(controller: MemoWindowController, archiver: NoteArchiver) {
        self.controller = controller
        self.archiver = archiver
    }

    func makeMenuItem() -> NSMenuItem {
        let title = L10n.tr(ja: "ノートへの追記", en: "Append to Notes")
        let menu = NSMenu(title: title)
        menu.delegate = self
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let folder = archiver.folder
        let hasText = controller.activeContextID.flatMap(controller.sessionSnapshot(for:))?.hasText == true
        func add(_ title: String, _ action: Selector?) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }

        _ = add(
            L10n.tr(ja: "完了：このメモを追記してクリア", en: "Done: Append This Memo and Clear"),
            folder != nil && hasText ? #selector(finishMemo) : nil
        )
        let automatic = add(
            L10n.tr(ja: "タブを閉じたら自動で追記してクリア", en: "Append and Clear When a Tab Closes"),
            folder == nil ? nil : #selector(toggleAutomatic)
        )
        automatic.state = archiver.isAutomatic ? .on : .off

        menu.addItem(.separator())
        _ = add(
            folder.map { L10n.tr(ja: "追記先を変更…（\($0.lastPathComponent)）", en: "Change Folder… (\($0.lastPathComponent))") }
                ?? L10n.tr(ja: "追記先を選ぶ…（Obsidian の Vault またはフォルダ）", en: "Choose Folder… (Obsidian Vault or Any Folder)"),
            #selector(chooseFolder)
        )
        if folder != nil {
            _ = add(L10n.tr(ja: "追記先を解除", en: "Remove Folder"), #selector(removeFolder))
        }

        menu.addItem(.separator())
        let note = archiver.lastErrorMessage.map { L10n.tr(ja: "追記に失敗しました: \($0)", en: "Could not append: \($0)") }
            ?? L10n.tr(ja: "暗号化せずに追記します", en: "Notes are written without encryption")
        _ = add(note, nil)
    }

    @objc private func finishMemo() {
        controller.finishMemo()
    }

    @objc private func toggleAutomatic() {
        archiver.setAutomatic(!archiver.isAutomatic)
    }

    @objc private func removeFolder() {
        archiver.setFolder(nil)
        controller.updateFinishButton()
    }

    @objc private func chooseFolder() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        openPanel.directoryURL = archiver.folder
        openPanel.message = L10n.tr(
            ja: "Obsidian の Vault を選ぶとデイリーノートへ，それ以外のフォルダを選ぶと日付ごとのファイルへ追記します",
            en: "Choose an Obsidian vault to use its daily notes, or any other folder to use one file per day"
        )
        openPanel.prompt = L10n.tr(ja: "追記先に設定", en: "Choose")
        activateCurrentApp()
        openPanel.begin { [weak self] response in
            guard response == .OK, let url = openPanel.url else { return }
            self?.archiver.setFolder(url)
            self?.controller.updateFinishButton()
        }
    }
}
