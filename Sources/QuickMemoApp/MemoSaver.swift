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
    private let keyStore: any MemoKeyStore
    private weak var controller: MemoWindowController?
    private weak var watcher: TerminalContextWatcher?
    private var pendingSave: DispatchWorkItem?
    private var lastSaved: [SavedMemo]?
    /// ターミナルへ送った文章．保存がオフの間は空にする．
    private(set) var history = SendHistory()
    /// 「保存しない」にしたメモのうち，送った文章を履歴から消し終えたもの．
    private var excludedContextIDs: Set<String> = []
    /// 暗号化しないとき，または鍵をまだ読んでいないときは nil．
    private var cipher: MemoCipher?
    /// 保存したファイルを開けない理由．あるときは，読めない内容を上書きしないように，何も保存しない．
    private var lockError: Error? {
        didSet { onErrorChanged?() }
    }
    /// 送信履歴を開けないか．メモは使えるようにし，開けない履歴だけは上書きしない．
    private(set) var isHistoryLocked = false
    /// 起動してから，壊れたファイルを見つけたか．
    private(set) var hasFoundDamagedFile = false {
        didSet { if hasFoundDamagedFile != oldValue { onErrorChanged?() } }
    }
    /// 暗号化の設定を変えられなかった理由．
    private(set) var encryptionErrorMessage: String?
    private var memoErrorMessage: String? {
        didSet { if memoErrorMessage != oldValue { onErrorChanged?() } }
    }
    private(set) var historyErrorMessage: String? {
        didSet { if historyErrorMessage != oldValue { onErrorChanged?() } }
    }
    /// メモを保存できない理由．
    var memoFailure: String? {
        lockError?.localizedDescription ?? memoErrorMessage
    }
    /// 送信履歴を保存できない理由．
    var historyFailure: String? { historyErrorMessage }
    var lastErrorMessage: String? { memoFailure ?? historyFailure }
    /// 壊れていたため，別の名前で残してあるファイル．次に起動した後も分かるように，フォルダを調べる．
    var damagedFileURLs: [URL] { file.corruptURLs + historyFile.corruptURLs }
    /// 失敗した理由が変わったときに呼ぶ．
    var onErrorChanged: (() -> Void)?

    init(
        controller: MemoWindowController,
        watcher: TerminalContextWatcher,
        file: MemoArchiveFile = MemoArchiveFile(),
        historyFile: SendHistoryFile = SendHistoryFile(),
        keyStore: any MemoKeyStore = KeychainMemoKeyStore()
    ) {
        self.controller = controller
        self.watcher = watcher
        self.file = file
        self.historyFile = historyFile
        self.keyStore = keyStore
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

    /// 保存したファイルを開けず，保存を止めているか．
    var isLocked: Bool { lockError != nil }

    /// メモが Mac に残る状態か．
    var isSaving: Bool { retention.isEnabled && !isLocked }

    /// 鍵の使用を許可する画面が出ている間は，利用者が答えるまで戻らない．
    /// 先にタブのメモを作ると，保存したメモを戻せなくなるため，操作を受け付ける前に終える．
    func restore() {
        guard retention.isEnabled else { return }
        let memos: [SavedMemo]
        do {
            try unlock()
            let contents = try file.loadContents(cipher: cipher)
            memos = contents.memos
            if contents.setAsideURL != nil { hasFoundDamagedFile = true }
            restoreHistory()
        } catch {
            lockError = error
            fputs("QuickMemo could not open the saved memos: \(error.localizedDescription)\n", stderr)
            return
        }
        let occupied = Set(controller?.allSessions().map(\.contextID) ?? [])
        let restored = MemoArchiver.restoredMemos(from: memos, retention: retention, now: Date(), occupied: occupied)
        for memo in restored {
            guard let terminal = memo.terminal else { continue }
            watcher?.registerOwner(terminal, for: memo.session.contextID)
        }
        let sessions = restored.map(\.session)
        cloud.adopt(sessions)
        controller?.addRestoredSessions(sessions)
        encryptPlainFiles()
    }

    private func restoreHistory() {
        do {
            let contents = try historyFile.loadContents(cipher: cipher)
            if contents.setAsideURL != nil { hasFoundDamagedFile = true }
            isHistoryLocked = false
            historyErrorMessage = nil
            let current = history.items.reversed()
            history = contents.history
            updateHistory { history in
                current.forEach { history.add($0) }
                history.removeExpired(retention: retention, now: Date())
            }
        } catch {
            isHistoryLocked = true
            historyErrorMessage = error.localizedDescription
            fputs("QuickMemo could not open the send history: \(error.localizedDescription)\n", stderr)
        }
    }

    /// 設定だけを別の Mac から移したときや，書き直しの途中で終わったときに，読める形のファイルを残さない．
    private func encryptPlainFiles() {
        let hasPlainFile = ([file.url, historyFile.url] + file.corruptURLs).contains {
            FileManager.default.fileExists(atPath: $0.path) && !MemoCipher.isSealedFile(at: $0)
        }
        guard let cipher, hasPlainFile, !isHistoryLocked else { return }
        do {
            try rewriteFiles(from: nil, to: cipher)
        } catch {
            encryptionErrorMessage = error.localizedDescription
        }
    }

    func scheduleSave() {
        cloud.scheduleSync()
        guard isSaving, pendingSave == nil else { return }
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
        guard isSaving, let controller else { return }

        controller.extendShownMemo(retention: retention)
        pruneHistory(for: controller.allSessions())
        let memos = savableMemos()
        guard memos != lastSaved else { return }
        do {
            try file.save(memos, cipher: cipher)
            lastSaved = memos
            memoErrorMessage = nil
        } catch {
            memoErrorMessage = error.localizedDescription
            fputs("QuickMemo failed to save memos: \(error.localizedDescription)\n", stderr)
        }
    }

    private func savableMemos() -> [SavedMemo] {
        MemoArchiver.savedMemos(
            from: controller?.allSessions() ?? [],
            retention: retention,
            now: Date(),
            terminal: { [weak watcher] in watcher?.terminalOwner(for: $0) }
        )
    }

    /// 「保存しない」にすると消える，メモや送信履歴のファイルがあるか．
    var hasSavedFiles: Bool {
        !damagedFileURLs.isEmpty
            || [file.url, historyFile.url].contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    func setRetention(_ newValue: MemoRetention) {
        AppPreferences.shared.memoRetention = newValue
        lastSaved = nil
        memoErrorMessage = nil
        if !isHistoryLocked { historyErrorMessage = nil }
        if newValue.isEnabled {
            if !isLocked {
                do {
                    try unlock()
                } catch {
                    lockError = error
                }
            }
            saveNow()
            return
        }
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try file.deleteAll()
            lockError = nil
        } catch {
            memoErrorMessage = error.localizedDescription
        }
        deleteHistory()
    }

    // MARK: - 暗号化

    /// 鍵を読む．暗号化したファイルがあるのに鍵がないときは，新しい鍵を作らずに失敗する．
    private func unlock() throws {
        let hasSealedFile = [file.url, historyFile.url].contains(where: MemoCipher.isSealedFile)
        if hasSealedFile { AppPreferences.shared.encryptsMemos = true }
        guard AppPreferences.shared.encryptsMemos, cipher == nil else { return }
        cipher = try makeCipher(allowsNewKey: !hasSealedFile)
    }

    private func makeCipher(allowsNewKey: Bool) throws -> MemoCipher {
        if let key = try keyStore.load() { return MemoCipher(key: key) }
        guard allowsNewKey else { throw MemoKeyError.missing }
        let key = MemoCipher.makeKey()
        try keyStore.save(key)
        // 次の起動で開けなくならないように，読み戻せることを確かめてから使う．
        guard try keyStore.load() == key else { throw MemoKeyError.missing }
        return MemoCipher(key: key)
    }

    /// ファイルを開けずに止めた保存を，やり直す．
    func retryUnlocking() {
        if isLocked {
            lockError = nil
            restore()
            saveNow()
        } else if isHistoryLocked {
            restoreHistory()
            encryptPlainFiles()
        }
    }

    /// 保存済みのファイルも書き直す．途中で失敗したときは，元の状態に戻す．
    func setEncryption(_ isOn: Bool) {
        guard isSaving, isOn != AppPreferences.shared.encryptsMemos else { return }
        if isHistoryLocked {
            // 開けない履歴を，空の内容で書き直さない．
            encryptionErrorMessage = historyErrorMessage
            return
        }
        saveNow()
        let previous = cipher
        do {
            let new = isOn ? try makeCipher(allowsNewKey: true) : nil
            do {
                try rewriteFiles(from: previous, to: new)
            } catch {
                try? rewriteFiles(from: new, to: previous)
                throw error
            }
            cipher = new
            AppPreferences.shared.encryptsMemos = isOn
            encryptionErrorMessage = nil
            if !isOn, !(file.corruptURLs + historyFile.corruptURLs).contains(where: MemoCipher.isSealedFile) {
                // 残っても害はなく，次にオンにしたときに使う．
                try? keyStore.delete()
            }
        } catch {
            encryptionErrorMessage = error.localizedDescription
        }
    }

    private func rewriteFiles(from current: MemoCipher?, to new: MemoCipher?) throws {
        let memos = savableMemos()
        try file.save(memos, cipher: new)
        try historyFile.save(history, cipher: new)
        try file.convertCorruptFiles(from: current, to: new)
        // 日時は書き出すと端数が変わることがあるため，文章だけを比べる．
        guard try file.load(cipher: new).map(\.pages) == memos.map(\.pages),
              try historyFile.load(cipher: new).items.map(\.text) == history.items.map(\.text)
        else { throw CocoaError(.fileWriteUnknown) }
        lastSaved = memos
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
            try historyFile.deleteAll()
            isHistoryLocked = false
            historyErrorMessage = nil
            if damagedFileURLs.isEmpty { hasFoundDamagedFile = false }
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
        guard !isLocked, !isHistoryLocked else { return }
        do {
            try historyFile.save(updated, cipher: cipher)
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
