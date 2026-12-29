import AppKit

/// 閲覧モードに表示する，1 つのコードブロック．文字列の属性として，コードの範囲に付ける．
@MainActor
final class RenderedCodeBlock: NSObject {
    let language: String?
    let code: String
    /// コードを囲む枠．上側に，言語名とコピーボタンを置く余白がある．
    let box: NSTextBlock

    init(language: String?, lines: [String], box: NSTextBlock) {
        self.language = language
        code = lines.joined(separator: "\n")
        self.box = box
    }

    var canCopy: Bool { !code.allSatisfy(\.isWhitespace) }
    var needsHeader: Bool { canCopy || language != nil }
}

/// コードの右上に重ねる，言語名とコピーボタン．
@MainActor
final class CodeBlockHeader: NSView {
    private static let edgeInset: CGFloat = 6
    private static let spacing: CGFloat = 4
    private static let symbolScale: CGFloat = 0.8
    private static let labelScale: CGFloat = 0.8
    private static let feedbackDuration: TimeInterval = 1.2

    /// コードの枠の上側に必要な高さ．
    static func height(fontSize: CGFloat) -> CGFloat {
        max(18, (fontSize * 1.5).rounded())
    }

    let block: RenderedCodeBlock
    private let style: MemoStyle
    private let pasteboard: NSPasteboard
    private let languageLabel = NSTextField(labelWithString: "")
    private let copyButton = NSButton()
    private var feedbackWorkItem: DispatchWorkItem?

    init(block: RenderedCodeBlock, style: MemoStyle, fontSize: CGFloat, pasteboard: NSPasteboard) {
        self.block = block
        self.style = style
        self.pasteboard = pasteboard
        super.init(frame: .zero)

        languageLabel.stringValue = block.language ?? ""
        languageLabel.font = .monospacedSystemFont(ofSize: max(9, fontSize * Self.labelScale), weight: .regular)
        languageLabel.textColor = style.secondaryInk
        languageLabel.alignment = .right
        languageLabel.lineBreakMode = .byTruncatingTail
        languageLabel.isHidden = block.language == nil
        addSubview(languageLabel)

        copyButton.isBordered = false
        copyButton.imagePosition = .imageOnly
        copyButton.symbolConfiguration = NSImage.SymbolConfiguration(
            pointSize: max(9, fontSize * Self.symbolScale), weight: .regular
        )
        copyButton.target = self
        copyButton.action = #selector(copyCode)
        copyButton.isHidden = !block.canCopy
        addSubview(copyButton)
        showCopyIcon()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        var right = bounds.width - Self.edgeInset
        if !copyButton.isHidden {
            let side = bounds.height
            copyButton.frame = NSRect(x: right - side, y: 0, width: side, height: side)
            right -= side + Self.spacing
        }
        let size = languageLabel.fittingSize
        let width = min(size.width, max(0, right - Self.edgeInset))
        languageLabel.frame = NSRect(
            x: right - width, y: ((bounds.height - size.height) / 2).rounded(), width: width, height: size.height
        )
    }

    /// ボタン以外の場所では，下にある文字を選択できるようにする．
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view === copyButton ? view : nil
    }

    @objc private func copyCode() {
        pasteboard.clearContents()
        guard pasteboard.setString(block.code, forType: .string) else {
            NSSound.beep()
            return
        }
        let title = L10n.tr(ja: "コピーしました", en: "Copied")
        copyButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: title)
        copyButton.contentTintColor = style.done
        NSAccessibility.post(element: copyButton, notification: .announcementRequested, userInfo: [
            .announcement: title, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])

        feedbackWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.showCopyIcon() }
        feedbackWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.feedbackDuration, execute: item)
    }

    private func showCopyIcon() {
        let title = L10n.tr(ja: "コードをコピー", en: "Copy Code")
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: title)
        copyButton.contentTintColor = style.secondaryInk
        copyButton.toolTip = title
    }
}
