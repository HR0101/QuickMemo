import Foundation

extension MemoPage {
    public var isBlank: Bool {
        text.allSatisfy(\.isWhitespace)
    }

    /// 別の文章を，空行を挟んで末尾に加える．
    public mutating func append(_ addition: String) {
        guard !isBlank else {
            text = addition
            return
        }
        let head = text.replacingOccurrences(of: "\\n+$", with: "", options: .regularExpression)
        let tail = addition.replacingOccurrences(of: "^\\n+", with: "", options: .regularExpression)
        text = head + "\n\n" + tail
    }
}

extension MemoSession {
    /// 新しく加えられるページの数．空のページは，置き換えられるため空きとして数える．
    public var freePageCount: Int {
        Self.maxPages - pages.filter { !$0.isBlank }.count
    }

    /// 文字のあるページを後ろに加え，最初に加えたページを表示する．`freePageCount` までの数を渡す．
    fileprivate mutating func appendPages(_ added: [MemoPage]) {
        // ページの番号をなるべく変えないよう，足りないときだけ空のページを取り除く．
        for index in pages.indices.reversed() where pages.count + added.count > Self.maxPages && pages[index].isBlank {
            pages.remove(at: index)
        }
        activePageIndex = added.isEmpty ? min(activePageIndex, pages.count - 1) : pages.count
        pages += added
    }

    /// 最後のページの末尾に加え，そのページを表示する．
    fileprivate mutating func appendToLastPage(_ added: [MemoPage]) {
        activePageIndex = pages.count - 1
        added.forEach { currentPage.append($0.text) }
    }

    /// 「保存しない」と「AI に見せない」の指定と，秘密の情報を保存してよいかを，加えるページと一緒に引き継ぐ．
    /// ページを加える前に呼ぶ．
    fileprivate mutating func inheritRules(from source: MemoSession, for added: [MemoPage]) {
        var moved = source
        moved.pages = added
        combineSecretPermission(with: moved)
        isExcludedFromSaving = isExcludedFromSaving || source.isExcludedFromSaving
        isHiddenFromAI = isHiddenFromAI || source.isHiddenFromAI
    }

    /// ページを取り除く．ページがなくならないよう，最後の 1 ページは空のページに置き換える．
    fileprivate mutating func takePage(_ pageID: UUID) -> MemoPage? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        let page = pages.remove(at: index)
        if pages.isEmpty {
            pages = [MemoPage()]
            isViewMode = false
        }
        if index < activePageIndex {
            activePageIndex -= 1
        }
        activePageIndex = min(activePageIndex, pages.count - 1)
        return page
    }

    /// 表示中のページを左右のページと入れ替える．端のページは動かさない．
    @discardableResult
    public mutating func moveCurrentPage(by offset: Int) -> Bool {
        let destination = activePageIndex + offset
        guard offset != 0, pages.indices.contains(destination) else { return false }
        pages.insert(pages.remove(at: activePageIndex), at: destination)
        activePageIndex = destination
        updatedAt = Date()
        return true
    }

    /// 表示中のページを前のページの末尾に加え，前のページを表示する．
    /// - Returns: 取り除いたページ．前のページがなければ nil．
    public mutating func mergeCurrentPageIntoPrevious() -> MemoPage? {
        guard activePageIndex > 0 else { return nil }
        let removed = pages.remove(at: activePageIndex)
        activePageIndex -= 1
        if !removed.isBlank {
            currentPage.append(removed.text)
        }
        updatedAt = Date()
        return removed
    }
}

extension MemoSessionStore {
    public enum PageMoveResult: Sendable, Equatable {
        case moved
        /// 空きがないため，最後のページの末尾に加えた．
        case merged
        case notFound
    }

    /// タブから切り離されたメモを指定したタブへ移す．既にメモがあるタブでは，後ろのページとして加える．
    /// - Parameter overflow: 合わせて最大のページ数を超えるときの扱い．
    public mutating func attachDetachedSession(
        _ detachedID: String, to contextID: String, overflow: PageOverflow = .refuse
    ) -> AttachResult {
        guard MemoArchiver.isDetached(detachedID), var source = session(for: detachedID) else { return .notFound }
        guard detachedID != contextID else { return .attached }

        var target = ensureSession(contextID: contextID)
        guard target.hasText else {
            target.inheritRules(from: source, for: source.pages)
            target.pages = source.pages
            target.activePageIndex = source.activePageIndex
            target.colorTag = source.colorTag
            target.isViewMode = source.isViewMode
            target.customName = target.customName ?? source.customName
            if source.cloudFileName != nil {
                target.cloudFileName = source.cloudFileName
                target.cloudDigest = source.cloudDigest
            }
            target.updatedAt = Date()
            updateSession(target)
            removeSession(detachedID)
            return .attached
        }

        let incoming = source.pages.filter { !$0.isBlank }
        let fitting = Array(incoming.prefix(target.freePageCount))
        let rest = Array(incoming.dropFirst(fitting.count))
        switch overflow {
        case .refuse where !rest.isEmpty, .keepRest where fitting.isEmpty:
            return .tooManyPages
        case .refuse, .merge, .keepRest:
            break
        }

        target.inheritRules(from: source, for: overflow == .merge ? incoming : fitting)
        target.appendPages(fitting)
        if overflow == .merge && !rest.isEmpty {
            target.appendToLastPage(rest)
        } else if let index = target.pages.firstIndex(where: { $0.id == source.currentPage.id }) {
            target.activePageIndex = index
        }
        target.updatedAt = Date()
        updateSession(target)

        guard overflow == .keepRest, !rest.isEmpty else {
            removeSession(detachedID)
            return .attached
        }
        // 移していないページは，更新した日時も変えずに残す．
        source.pages = rest
        source.activePageIndex = 0
        source.resetSecretPermission()
        updateSession(source)
        return .partlyAttached(remaining: rest.count)
    }

    /// ページを別のメモへ移す．移す先に空きがなければ，最後のページの末尾に加える．
    public mutating func movePage(_ pageID: UUID, from sourceID: String, to targetID: String) -> PageMoveResult {
        guard sourceID != targetID, var source = session(for: sourceID), var target = session(for: targetID),
              let page = source.takePage(pageID), !page.isBlank
        else { return .notFound }

        target.inheritRules(from: source, for: [page])
        var result = PageMoveResult.moved
        if !target.hasText {
            target.pages = [page]
            target.activePageIndex = 0
        } else if target.freePageCount > 0 {
            target.appendPages([page])
        } else {
            target.appendToLastPage([page])
            result = .merged
        }

        source.resetSecretPermission()
        source.updatedAt = Date()
        target.updatedAt = Date()
        updateSession(source)
        updateSession(target)
        return result
    }
}
