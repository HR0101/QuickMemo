import AppKit

/// 終わったメモをノートへ追記してから消す．追記に失敗したメモは消さない．
/// タブが閉じられたメモを，設定に従って追記または削除する役割も持つ．
@MainActor
final class NoteArchiver {
    /// 閉じられたタブを調べる間隔（秒）．
    private static let checkInterval: TimeInterval = 5

    private weak var controller: MemoWindowController?
    private weak var watcher: TerminalContextWatcher?
    private var timer: Timer?
    private var detector = ClosedTabDetector()
    private var pendingTerminals: Set<String> = []
    private(set) var lastErrorMessage: String? {
        didSet { if lastErrorMessage != oldValue { onErrorChanged?() } }
    }
    /// ノートを開く方法．
    var open: (URL) -> Void = { link in
        // Obsidian がなければ，既定のアプリで開く．
        let file = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "path" }?.value
        if let file, NSWorkspace.shared.urlForApplication(toOpen: link) == nil {
            NSWorkspace.shared.open(URL(fileURLWithPath: file))
        } else {
            NSWorkspace.shared.open(link)
        }
    }
    /// 失敗した理由が変わったときに呼ぶ．
    var onErrorChanged: (() -> Void)?

    /// メモを消した後に呼ぶ．保存ファイルからも消すために使う．
    var onMemoRemoved: (() -> Void)?

    init(controller: MemoWindowController, watcher: TerminalContextWatcher) {
        self.controller = controller
        self.watcher = watcher
    }

    var folder: URL? {
        AppPreferences.shared.noteFolder
    }

    /// 追記先がないときは，追記の設定が残っていてもメモを残す．
    var tabCloseAction: TabCloseAction {
        let action = AppPreferences.shared.tabCloseAction
        return action == .archive && folder == nil ? .keep : action
    }

    func setFolder(_ url: URL?) {
        AppPreferences.shared.noteFolder = url
        if url == nil, AppPreferences.shared.tabCloseAction == .archive {
            // 次に選んだフォルダへ，確認なしに自動で追記し始めないようにする．
            AppPreferences.shared.tabCloseAction = .keep
        }
        lastErrorMessage = nil
        updateTimer()
    }

    private func noteArchive(in folder: URL) -> NoteArchive {
        NoteArchive(
            folder: folder,
            destination: AppPreferences.shared.noteDestination,
            addsMetadata: AppPreferences.shared.addsNoteMetadata
        )
    }

    /// 名前を使う設定のときだけ調べる．書類フォルダなどを読むと，macOS が許可を求めることがある．
    private func location(of contextID: String, isTabClosed: Bool) -> GitLocation? {
        guard AppPreferences.shared.noteDestination != .daily || AppPreferences.shared.addsNoteMetadata else { return nil }
        return watcher?.workingFolder(for: contextID, isTabClosed: isTabClosed).flatMap(GitLocation.init(folder:))
    }

    /// 表示中のメモを追記するノートを開く．
    /// - Returns: ノートがまだなければ false．
    func openNote(for contextID: String) -> Result<Bool, Error> {
        guard let folder else { return .failure(NoteFolderNotSetError()) }
        return Result {
            let note = try noteArchive(in: folder).note(at: location(of: contextID, isTabClosed: false))
            guard FileManager.default.fileExists(atPath: note.path) else { return false }
            open(NoteArchive.link(to: note))
            return true
        }
    }

    func setTabCloseAction(_ action: TabCloseAction) {
        AppPreferences.shared.tabCloseAction = action
        lastErrorMessage = nil
        updateTimer()
    }

    func updateTimer() {
        timer?.invalidate()
        timer = nil
        detector = ClosedTabDetector()
        guard tabCloseAction != .keep else { return }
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
        if session.isBlockedBySecret, let secret = session.detectedSecret {
            return .failure(SecretInMemoError(secret: secret))
        }
        do {
            let note = try noteArchive(in: folder).append(
                session, at: location(of: contextID, isTabClosed: isTabClosed)
            )
            controller.discardFinishedMemo(contextID, isTabClosed: isTabClosed, isRecoverable: false)
            detector.forget(contextID)
            lastErrorMessage = nil
            onMemoRemoved?()
            return .success(note)
        } catch {
            lastErrorMessage = error.localizedDescription
            return .failure(error)
        }
    }

    private func checkClosedTabs() {
        guard let controller, let watcher else { return }
        let action = tabCloseAction
        let candidates = controller.allSessions().filter(action.applies(to:)).map(\.contextID)
        let byTerminal = Dictionary(grouping: candidates) { contextID in
            watcher.terminalOwner(for: contextID).flatMap { $0.isStillRunning ? $0.bundleID : nil }
        }
        for (bundleID, contextIDs) in byTerminal {
            guard let bundleID, pendingTerminals.insert(bundleID).inserted else { continue }
            watcher.listOpenTabs(bundleID: bundleID) { [weak self] openTabs in
                guard let self else { return }
                self.pendingTerminals.remove(bundleID)
                // 一覧を取得できなかったときは，閉じたかどうかを判断しない．
                guard let openTabs else { return }
                for contextID in self.detector.closedTabs(among: Set(contextIDs), open: openTabs) {
                    self.finishClosedTab(contextID)
                }
            }
        }
    }

    /// 問い合わせの間に設定やメモが変わることがあるため，処理する直前の状態で判断する．
    private func finishClosedTab(_ contextID: String) {
        let action = tabCloseAction
        guard let controller, let session = controller.sessionSnapshot(for: contextID), action.applies(to: session) else {
            return
        }
        switch action {
        case .keep:
            break
        case .delete:
            controller.discardFinishedMemo(contextID, isTabClosed: true, isRecoverable: true)
            detector.forget(contextID)
            onMemoRemoved?()
        case .archive:
            archive(contextID, isTabClosed: true)
        }
    }
}

struct SecretInMemoError: LocalizedError {
    let secret: SecretKind

    var errorDescription: String? {
        L10n.tr(
            ja: "\(secret.displayName)が含まれています．追記するには，メモの右上の盾の印から「このメモを保存する」を選ぶか，"
                + "!m --allow-save を実行してください",
            en: "It contains a \(secret.displayName). To append it anyway, click the shield at the top right of the memo "
                + "and choose Save This Memo Anyway, or run !m --allow-save"
        )
    }
}

struct NoteFolderNotSetError: LocalizedError {
    var errorDescription: String? {
        L10n.tr(
            ja: "追記先が未設定です．設定の「保存」にある「ノートの追記先」で選んでください",
            en: "No note folder is set. Choose one under Settings > Saving > Notes Folder"
        )
    }
}
