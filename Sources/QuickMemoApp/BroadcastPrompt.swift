import AppKit

/// 同じ文章を送るタブを選ぶ．
struct BroadcastPrompt {
    enum Choice: Equatable {
        case paste([String])
        case submit([String])
        case cancel
    }

    struct Tab: Equatable {
        var contextID: String
        var name: String
        /// 表示中のメモのタブか．
        var isCurrent = false
        var progress: PromptProgress?

        var title: String {
            let shownName = isCurrent ? name + L10n.tr(ja: "（このタブ）", en: " (this tab)") : name
            return [shownName, progress?.text()].compactMap { $0 }.joined(separator: L10n.tr(ja: "：", en: ": "))
        }
    }

    private static let previewLimit = 40

    let text: String
    let tabs: [Tab]

    var preview: String {
        let line = text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        return line.count > Self.previewLimit ? line.prefix(Self.previewLimit) + "…" : String(line)
    }

    /// Return キーだけでは実行されないよう，貼り付けを最初の選択肢にする．
    @MainActor
    func makeAlert() -> (alert: NSAlert, list: CheckboxList) {
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "複数のタブへ送る", en: "Send to Several Tabs")
        alert.informativeText = L10n.tr(
            ja: "「\(preview)」（\(L10n.charCount(text.count))）を，選んだタブの入力欄に入れます．",
            en: "Puts “\(preview)” (\(L10n.charCount(text.count))) into the input box of each selected tab."
        )
        let pasteButton = alert.addButton(withTitle: L10n.tr(ja: "貼り付けだけ", en: "Paste Only"))
        let submitButton = alert.addButton(withTitle: L10n.tr(ja: "送信して実行", en: "Send and Run"))
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        let list = CheckboxList(
            items: tabs.map { CheckboxList.Item(id: $0.contextID, title: $0.title) }, isSelected: false
        ) { count in
            pasteButton.isEnabled = count > 0
            submitButton.isEnabled = count > 0
        }
        alert.accessoryView = list
        return (alert, list)
    }

    @MainActor
    func ask() -> Choice {
        activateCurrentApp()
        let (alert, list) = makeAlert()
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .paste(list.selectedIDs)
        case .alertSecondButtonReturn: return .submit(list.selectedIDs)
        default: return .cancel
        }
    }
}

/// 送れなかったタブを知らせる．
struct BroadcastFailure: Equatable {
    struct Tab: Equatable {
        var name: String
        /// 貼り付けまでは済んだか．もう一度送ると，二重に入る．
        var isPasted = false
    }

    let tabs: [Tab]
    let sentCount: Int

    @MainActor
    func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr(ja: "送れなかったタブがあります", en: "Not Sent to Some Tabs")
        let names = tabs.map { tab in
            "・\(tab.name)" + (tab.isPasted ? L10n.tr(ja: "（貼り付け済み．実行していません）", en: " (pasted, but not submitted)") : "")
        }.joined(separator: "\n")
        alert.informativeText = names + "\n\n" + L10n.tr(
            ja: "ほかの\(sentCount)個のタブには送りました．クリップボードは変えていません．",
            en: "Sent to \(sentCount) other \(sentCount == 1 ? "tab" : "tabs"). The clipboard was not changed."
        )
        return alert
    }
}
