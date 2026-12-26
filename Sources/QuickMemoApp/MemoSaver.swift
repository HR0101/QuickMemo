import AppKit
import Foundation

/// メモの保存と復元を担当する．保存がオフの間はディスクに何も書かない．
@MainActor
final class MemoSaver {
    /// 入力のたびに書き込まないよう，変更をまとめる時間（秒）．
    private static let saveDelay: TimeInterval = 2.0

    private let file: MemoArchiveFile
    private weak var controller: MemoWindowController?
    private weak var watcher: TerminalContextWatcher?
    private var pendingSave: DispatchWorkItem?
    private var lastSaved: [SavedMemo]?
    private(set) var lastErrorMessage: String?

    init(controller: MemoWindowController, watcher: TerminalContextWatcher, file: MemoArchiveFile = MemoArchiveFile()) {
        self.controller = controller
        self.watcher = watcher
        self.file = file
    }

    var retention: MemoRetention {
        AppPreferences.shared.memoRetention
    }

    func restore() {
        guard retention.isEnabled else { return }
        let restored = MemoArchiver.restoredMemos(from: file.load(), retention: retention, now: Date())
        for memo in restored {
            guard let bundleID = memo.terminalBundleID else { continue }
            watcher?.registerTerminal(bundleID: bundleID, for: memo.session.contextID)
        }
        controller?.addRestoredSessions(restored.map(\.session))
    }

    func scheduleSave() {
        guard retention.isEnabled, pendingSave == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: item)
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard retention.isEnabled, let controller else { return }

        let memos = MemoArchiver.savedMemos(
            from: controller.allSessions(),
            retention: retention,
            now: Date(),
            terminal: { [weak watcher] in watcher?.terminalOwner(for: $0) }
        )
        guard memos != lastSaved else { return }
        do {
            try file.save(memos)
            lastSaved = memos
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
            fputs("QuickMemo failed to save memos: \(error.localizedDescription)\n", stderr)
        }
    }

    func setRetention(_ newValue: MemoRetention) {
        AppPreferences.shared.memoRetention = newValue
        lastSaved = nil
        lastErrorMessage = nil
        if newValue.isEnabled {
            saveNow()
            return
        }
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try file.deleteAll()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
