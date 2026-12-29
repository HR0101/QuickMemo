import AppKit

/// 復元するメモが現在のタブに入り切らないときに，どうするかを確かめる．
struct PageOverflowPrompt: Equatable {
    enum Choice {
        case merge
        /// 入る分だけを移し，残りは復元前のメモに残す．
        case keepRest
        /// 移さずに，復元前のメモのまま開く．
        case openSeparately
        case cancel
    }

    /// 現在のタブに加えられるページの数．
    let freePageCount: Int

    @MainActor
    func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "メモが現在のタブに入り切りません", en: "The memo does not fit in this tab")
        alert.informativeText = L10n.tr(
            ja: "1つのタブに入るのは\(MemoSession.maxPages)ページまでです．どの方法でも，文章は消えません．",
            en: "A tab holds up to \(MemoSession.maxPages) pages. No text is lost whichever you choose."
        )
        alert.addButton(withTitle: L10n.tr(ja: "最後のページに追記", en: "Append to the Last Page"))
        alert.addButton(withTitle: secondTitle)
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        return alert
    }

    private var secondTitle: String {
        guard freePageCount > 0 else { return L10n.tr(ja: "移さずに開く", en: "Open Without Moving") }
        return L10n.tr(
            ja: "\(freePageCount)ページだけ移す", en: freePageCount == 1 ? "Move Only 1 Page" : "Move Only \(freePageCount) Pages"
        )
    }

    @MainActor
    func ask() -> Choice {
        activateCurrentApp()
        switch makeAlert().runModal() {
        case .alertFirstButtonReturn: return .merge
        case .alertSecondButtonReturn: return freePageCount > 0 ? .keepRest : .openSeparately
        default: return .cancel
        }
    }
}
