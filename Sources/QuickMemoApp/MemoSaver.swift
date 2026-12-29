import AppKit
import Foundation

/// メモの保存と復元を担当する．保存がオフの間はディスクに何も書かない．
@MainActor
final class MemoSaver {
    /// 入力のたびに書き込まないよう，変更をまとめる時間（秒）．
    private static let saveDelay: TimeInterval = 2.0

    let cloud: CloudMemoSaver
    private let file: MemoArchiveFile
    private let historyFile: SendHistoryFile
    private weak var controller: MemoWindowController?
    private weak var watcher: TerminalContextWatcher?
    private var pendingSave: DispatchWorkItem?
    private var lastSaved: [SavedMemo]?
    /// ターミナルへ送った文章．保存がオフの間は空にする．
    private(set) var history = SendHistory()
    /// 「保存しない」にしたメモのうち，送った文章を履歴から消し終えたもの．
    private var excludedContextIDs: Set<String> = []
    private var memoErrorMessage: String? {
        didSet { if memoErrorMessage != oldValue { onErrorChanged?() } }
    }
    private(set) var historyErrorMessage: String? {
        didSet { if historyErrorMessage != oldValue { onErrorChanged?() } }
    }
    var lastErrorMessage: String? {
        memoErrorMessage ?? historyErrorMessage
    }
    /// 失敗した理由が変わったときに呼ぶ．
    var onErrorChanged: (() -> Void)?

    init(
        controller: MemoWindowController,
        watcher: TerminalContextWatcher,
        file: MemoArchiveFile = MemoArchiveFile(),
        historyFile: SendHistoryFile = SendHistoryFile()
    ) {
        self.controller = controller
        self.watcher = watcher
        self.file = file
        self.historyFile = historyFile
        cloud = CloudMemoSaver(controller: controller)
        cloud.onRecordsChanged = { [weak self] in
            self?.saveToDisk()
        }
        cloud.onErrorChanged = { [weak self] in
            self?.onErrorChanged?()
        }
    }

    var retention: MemoRetention {
        AppPreferences.shared.memoRetention
    }

    func restore() {
        guard retention.isEnabled else { return }
        history = historyFile.load()
        updateHistory { $0.removeExpired(retention: retention, now: Date()) }
        let restored = MemoArchiver.restoredMemos(from: file.load(), retention: retention, now: Date())
        for memo in restored {
            guard let terminal = memo.terminal else { continue }
            watcher?.registerOwner(terminal, for: memo.session.contextID)
        }
        let sessions = restored.map(\.session)
        cloud.adopt(sessions)
        controller?.addRestoredSessions(sessions)
    }

    func scheduleSave() {
        cloud.scheduleSync()
        guard retention.isEnabled, pendingSave == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.saveToDisk()
        }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: item)
    }

    func saveNow() {
        cloud.syncNow()
        saveToDisk()
    }

    /// iCloud の応答を待つ前に，Mac への保存を済ませる．
    func saveBeforeQuit() {
        saveToDisk()
        cloud.finishBeforeQuit()
        saveToDisk()
    }

    private func saveToDisk() {
        pendingSave?.cancel()
        pendingSave = nil
        guard retention.isEnabled, let controller else { return }

        let sessions = controller.allSessions()
        pruneHistory(for: sessions)
        let memos = MemoArchiver.savedMemos(
            from: sessions,
            retention: retention,
            now: Date(),
            terminal: { [weak watcher] in watcher?.terminalOwner(for: $0) }
        )
        guard memos != lastSaved else { return }
        do {
            try file.save(memos)
            lastSaved = memos
            memoErrorMessage = nil
        } catch {
            memoErrorMessage = error.localizedDescription
            fputs("QuickMemo failed to save memos: \(error.localizedDescription)\n", stderr)
        }
    }

    func setRetention(_ newValue: MemoRetention) {
        AppPreferences.shared.memoRetention = newValue
        lastSaved = nil
        memoErrorMessage = nil
        historyErrorMessage = nil
        if newValue.isEnabled {
            saveNow()
            return
        }
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try file.deleteAll()
        } catch {
            memoErrorMessage = error.localizedDescription
        }
        deleteHistory()
    }

    // MARK: - 送信履歴

    /// 送った文章を，メモと同じ設定で残す．
    func recordSent(_ item: SentText) {
        guard retention.isEnabled else { return }
        updateHistory { history in
            history.add(item)
            history.removeExpired(retention: retention, now: Date())
        }
    }

    func deleteHistory() {
        history = SendHistory()
        do {
            try historyFile.delete()
            historyErrorMessage = nil
        } catch {
            historyErrorMessage = error.localizedDescription
        }
    }

    /// 期限が切れた文章と，「保存しない」に変えたメモの文章を消す．
    private func pruneHistory(for sessions: [MemoSession]) {
        let excluded = sessions.filter(\.isExcludedFromSaving)
        updateHistory { history in
            history.removeExpired(retention: retention, now: Date())
            for session in excluded where !excludedContextIDs.contains(session.contextID) {
                history.removeAll(from: session)
            }
        }
        excludedContextIDs = Set(excluded.map(\.contextID))
    }

    private func updateHistory(_ change: (inout SendHistory) -> Void) {
        var updated = history
        change(&updated)
        guard updated != history else { return }
        history = updated
        do {
            try historyFile.save(updated)
            historyErrorMessage = nil
        } catch {
            historyErrorMessage = error.localizedDescription
            fputs("QuickMemo failed to save the send history: \(error.localizedDescription)\n", stderr)
        }
    }
}

private struct CloudMemoResults: Sendable {
    /// 書き出せたファイルの名前と，その内容のダイジェスト．
    var digests: [String: String] = [:]
    var failedNames: Set<String> = []
    var errorMessage: String?
}

/// iCloud Drive の操作を，1 つのキューで順に行う．
private final class CloudMemoWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.hr0101.quickmemo.icloud", qos: .utility)
    /// キューの中だけで使う．
    private var folder = CloudMemoFolder()
    private let lock = NSLock()
    private var results: CloudMemoResults?

    func perform(_ operations: [CloudMemoOperation], completion: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            for operation in operations {
                let outcome = Result { try folder.perform(operation) }
                record(operation, outcome)
            }
            completion()
        }
    }

    /// 終わった操作の結果を取り出す．終了時にはメインスレッドで待つため，通知に頼らず受け取れるようにする．
    func takeResults() -> CloudMemoResults? {
        lock.withLock {
            defer { results = nil }
            return results
        }
    }

    func waitUntilIdle(timeout: TimeInterval) {
        let group = DispatchGroup()
        queue.async(group: group) {}
        _ = group.wait(timeout: .now() + timeout)
    }

    private func record(_ operation: CloudMemoOperation, _ outcome: Result<Void, Error>) {
        lock.withLock {
            var updated = results ?? CloudMemoResults()
            switch (operation, outcome) {
            case (.write(let name, let text), .success):
                updated.digests[name] = CloudMemoFolder.digest(of: text)
                updated.failedNames.remove(name)
            case (.adopt, .success), (.remove, .success):
                break
            case (.adopt(let name, _), .failure(let error)),
                 (.write(let name, _), .failure(let error)),
                 (.remove(let name), .failure(let error)):
                updated.failedNames.insert(name)
                updated.errorMessage = error.localizedDescription
            }
            results = updated
        }
    }
}

/// メモを Markdown ファイルとして iCloud Drive へ書き出す．読み戻しはしない．
@MainActor
final class CloudMemoSaver {
    /// 入力のたびにアップロードしないよう，変更をまとめる時間（秒）．
    private static let syncDelay: TimeInterval = 10
    /// 終了時に書き込みを待つ上限（秒）．iCloud が応答しなくても終了できるようにする．
    private static let quitTimeout: TimeInterval = 3

    private weak var controller: MemoWindowController?
    private let worker = CloudMemoWorker()
    private var tracker = CloudMemoTracker()
    private var pendingSync: DispatchWorkItem?
    private(set) var lastErrorMessage: String? {
        didSet { if lastErrorMessage != oldValue { onErrorChanged?() } }
    }
    /// 失敗した理由が変わったときに呼ぶ．
    var onErrorChanged: (() -> Void)?
    /// ファイル名や書き出しの結果が変わったときに呼ぶ．次の起動で同じファイルを使えるよう，保存するために使う．
    var onRecordsChanged: (() -> Void)?

    init(controller: MemoWindowController) {
        self.controller = controller
    }

    var isEnabled: Bool {
        AppPreferences.shared.copiesToCloud
    }

    var isAvailable: Bool {
        CloudMemoFolder().isAvailable
    }

    var folderURL: URL {
        CloudMemoFolder().url
    }

    /// オフにしても，書き出したファイルは残す．
    func setEnabled(_ isOn: Bool) {
        AppPreferences.shared.copiesToCloud = isOn
        lastErrorMessage = nil
        syncNow()
    }

    func adopt(_ sessions: [MemoSession]) {
        worker.perform(tracker.adopt(sessions)) {}
    }

    func scheduleSync() {
        guard isEnabled, pendingSync == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.syncNow()
        }
        pendingSync = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.syncDelay, execute: item)
    }

    func syncNow() {
        pendingSync?.cancel()
        pendingSync = nil
        guard isEnabled, let controller else { return }
        let changes = tracker.changes(for: controller.allSessions())
        for (contextID, name) in changes.names {
            controller.setCloudFileName(name, for: contextID)
        }
        guard !changes.operations.isEmpty else { return }
        worker.perform(changes.operations) { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.collectResults()
                }
            }
        }
    }

    /// 書き込みを終えてから戻る．iCloud が応答しないときは，途中でも戻る．
    func finishBeforeQuit() {
        guard isEnabled else { return }
        syncNow()
        worker.waitUntilIdle(timeout: Self.quitTimeout)
        collectResults()
    }

    private func collectResults() {
        guard let results = worker.takeResults() else { return }
        results.failedNames.forEach { tracker.markFailed($0) }
        for (name, digest) in results.digests {
            controller?.setCloudDigest(digest, forFile: name)
        }
        lastErrorMessage = results.errorMessage
        onRecordsChanged?()
    }
}
