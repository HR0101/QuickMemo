import Foundation

/// 消したメモの控え．ディスクには書かず，QuickMemo を終了すると消える．
public struct DeletedMemo: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// 消したページだけを持つ，消す直前のメモ．
    public let session: MemoSession
    public let deletedAt: Date

    init(session: MemoSession, deletedAt: Date) {
        id = UUID()
        self.session = session
        self.deletedAt = deletedAt
    }
}

public struct DeletedMemoHistory: Sendable {
    public static let limit = 10

    /// 新しい順．
    public private(set) var items: [DeletedMemo] = []

    public init() {}

    /// 文字のあるページだけを控える．
    /// - Parameter pageIDs: 消したページ．指定しなければ，すべてのページ．
    public mutating func record(_ session: MemoSession, pageIDs: Set<UUID>? = nil, now: Date = Date()) {
        var copy = session
        copy.pages = session.pages.filter { page in
            pageIDs?.contains(page.id) != false && !page.text.allSatisfy(\.isWhitespace)
        }
        guard !copy.pages.isEmpty else { return }
        copy.activePageIndex = 0
        // iCloud Drive のファイルも一緒に消えるため，戻したメモには新しいファイルを作る．
        copy.cloudFileName = nil
        copy.cloudDigest = nil
        items.insert(DeletedMemo(session: copy, deletedAt: now), at: 0)
        items = Array(items.prefix(Self.limit))
    }

    public mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }
}

extension MemoSessionStore {
    /// 消したメモを，指定したタブへ戻す．今ある文章は消さない．
    public mutating func restoreDeletedMemo(_ memo: DeletedMemo, to contextID: String) -> AttachResult {
        // 取り消しの履歴が，消す前のページと混ざらないようにする．
        let pages = memo.session.pages.map { MemoPage(text: $0.text) }
        var target = ensureSession(contextID: contextID)
        target.combineSecretPermission(with: memo.session)
        if !target.hasText {
            target.pages = pages
            target.activePageIndex = 0
            target.colorTag = memo.session.colorTag
            target.isViewMode = memo.session.isViewMode
            target.customName = target.customName ?? memo.session.customName
        } else if pages.count == 1, target.currentPage.text.allSatisfy(\.isWhitespace) {
            target.currentPage = pages[0]
        } else {
            guard target.pages.count + pages.count <= MemoSession.maxPages else { return .tooManyPages }
            target.activePageIndex = target.pages.count
            target.pages += pages
        }
        target.isExcludedFromSaving = target.isExcludedFromSaving || memo.session.isExcludedFromSaving
        target.isHiddenFromAI = target.isHiddenFromAI || memo.session.isHiddenFromAI
        target.updatedAt = Date()
        updateSession(target)
        return .attached
    }
}
