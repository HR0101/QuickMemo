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
    func makeAlert() -> (alert: NSAlert, list: BroadcastTabList) {
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "複数のタブへ送る", en: "Send to Several Tabs")
        alert.informativeText = L10n.tr(
            ja: "「\(preview)」（\(L10n.charCount(text.count))）を，選んだタブの入力欄に入れます．",
            en: "Puts “\(preview)” (\(L10n.charCount(text.count))) into the input box of each selected tab."
        )
        let pasteButton = alert.addButton(withTitle: L10n.tr(ja: "貼り付けだけ", en: "Paste Only"))
        let submitButton = alert.addButton(withTitle: L10n.tr(ja: "送信して実行", en: "Send and Run"))
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        let list = BroadcastTabList(tabs: tabs) { count in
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
    let tabNames: [String]
    let sentCount: Int

    @MainActor
    func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr(ja: "送れなかったタブがあります", en: "Some tabs did not receive the text")
        let names = tabNames.map { "・\($0)" }.joined(separator: "\n")
        alert.informativeText = names + "\n\n" + L10n.tr(
            ja: "ほかの\(sentCount)個のタブには送りました．クリップボードは変えていません．",
            en: "Sent to \(sentCount) other \(sentCount == 1 ? "tab" : "tabs"). The clipboard was not changed."
        )
        return alert
    }
}

/// タブを選ぶチェックボックスの一覧．
@MainActor
final class BroadcastTabList: NSView {
    private static let width: CGFloat = 360
    private static let rowHeight: CGFloat = 22
    private static let maxVisibleRows = 8
    private static let indent: CGFloat = 16

    private let allButton: NSButton
    private let buttons: [NSButton]
    private let contextIDs: [String]
    private let onSelectionChanged: (Int) -> Void

    /// - Parameter onSelectionChanged: 選んだタブの数が変わったときと，表示する前に呼ぶ．
    init(tabs: [BroadcastPrompt.Tab], onSelectionChanged: @escaping (Int) -> Void) {
        allButton = NSButton(checkboxWithTitle: L10n.tr(ja: "すべて", en: "All"), target: nil, action: nil)
        buttons = tabs.map { tab in
            let button = NSButton(checkboxWithTitle: tab.title, target: nil, action: nil)
            button.lineBreakMode = .byTruncatingMiddle
            button.toolTip = tab.title
            return button
        }
        contextIDs = tabs.map(\.contextID)
        self.onSelectionChanged = onSelectionChanged
        let visibleRows = CGFloat(min(tabs.count, Self.maxVisibleRows))
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.rowHeight * (visibleRows + 1)))
        layOut()
        updateSelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) は使わない")
    }

    var selectedIDs: [String] {
        zip(contextIDs, buttons).filter { $0.1.state == .on }.map(\.0)
    }

    private func layOut() {
        allButton.target = self
        allButton.action = #selector(toggleAll)
        allButton.allowsMixedState = true
        allButton.frame = NSRect(x: 0, y: frame.height - Self.rowHeight, width: Self.width, height: Self.rowHeight)
        addSubview(allButton)

        let list = FlippedView(
            frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.rowHeight * CGFloat(buttons.count))
        )
        for (index, button) in buttons.enumerated() {
            button.target = self
            button.action = #selector(updateSelection)
            button.frame = NSRect(
                x: Self.indent, y: Self.rowHeight * CGFloat(index), width: Self.width - Self.indent * 2, height: Self.rowHeight
            )
            list.addSubview(button)
        }
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: Self.width, height: frame.height - Self.rowHeight))
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = buttons.count > Self.maxVisibleRows
        scrollView.documentView = list
        addSubview(scrollView)
    }

    @objc private func toggleAll() {
        // 一部だけを選んでいるときは，残りも選ぶ．
        let selectsAll = selectedIDs.count < buttons.count
        for button in buttons {
            button.state = selectsAll ? .on : .off
        }
        updateSelection()
    }

    @objc private func updateSelection() {
        let count = selectedIDs.count
        allButton.state = count == 0 ? .off : (count == buttons.count ? .on : .mixed)
        onSelectionChanged(count)
    }
}

/// 上から順に並べるための座標系．
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
