import AppKit

/// 確認画面に置く，項目を選ぶチェックボックスの一覧．先頭の「すべて」で，まとめて選べる．
@MainActor
final class CheckboxList: NSView {
    struct Item {
        var id: String
        var title: String
    }

    private static let width: CGFloat = 360
    private static let rowHeight: CGFloat = 22
    private static let maxVisibleRows = 8
    private static let indent: CGFloat = 16

    private let allButton: NSButton
    private let buttons: [NSButton]
    private let items: [Item]
    private let onSelectionChanged: (Int) -> Void

    /// - Parameters:
    ///   - isSelected: 最初から，すべてを選んでおくか．
    ///   - onSelectionChanged: 選んだ数が変わったときと，表示する前に呼ぶ．
    init(items: [Item], isSelected: Bool, onSelectionChanged: @escaping (Int) -> Void) {
        allButton = NSButton(checkboxWithTitle: L10n.tr(ja: "すべて", en: "All"), target: nil, action: nil)
        buttons = items.map { item in
            let button = NSButton(checkboxWithTitle: item.title, target: nil, action: nil)
            button.lineBreakMode = .byTruncatingMiddle
            button.toolTip = item.title
            button.state = isSelected ? .on : .off
            return button
        }
        self.items = items
        self.onSelectionChanged = onSelectionChanged
        let visibleRows = CGFloat(min(items.count, Self.maxVisibleRows))
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.rowHeight * (visibleRows + 1)))
        layOut()
        updateSelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) は使わない")
    }

    var selectedIDs: [String] {
        zip(items, buttons).filter { $0.1.state == .on }.map(\.0.id)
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
