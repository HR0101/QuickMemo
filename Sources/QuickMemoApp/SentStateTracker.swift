import AppKit

/// 送ったときの Git の状態を記録し，今の状態と比べる．Git は，画面を止めないように裏で動かす．
@MainActor
final class SentStateTracker {
    typealias Capture = Task<GitState?, Never>

    /// フォルダの状態を調べる方法．Git で管理していないフォルダでは nil を返す．
    var readState: @Sendable (String) -> GitState? = { GitReader().state(in: $0) }

    private var sendCount = 0
    /// タブごとの，最後に送った番号．先に送った分の結果が後から届いても，上書きしないために使う．
    private var latestSends: [String: Int] = [:]
    private var comparingContextIDs: Set<String> = []

    /// 送るのと同時に調べ始める．送り終えたら `record` に渡す．
    func capture(in folder: String?) -> Capture {
        let readState = readState
        return Task {
            guard let folder else { return nil }
            return await Self.runInBackground { readState(folder) }
        }
    }

    /// 送れたときだけ呼ぶ．
    func record(_ capture: Capture, for contextID: String, completion: @escaping @MainActor (GitState?) -> Void) {
        sendCount += 1
        let number = sendCount
        latestSends[contextID] = number
        Task {
            let state = await capture.value
            guard latestSends[contextID] == number else { return }
            completion(state)
        }
    }

    /// メモを消したときなど，調べている途中の結果を使わないようにする．
    func discardCapture(for contextID: String) {
        latestSends[contextID] = nil
    }

    /// 今の状態を調べる．同じタブについて調べている間は，重ねて調べない．
    func readCurrentState(in folder: String, for contextID: String, completion: @escaping @MainActor (GitState?) -> Void) {
        guard comparingContextIDs.insert(contextID).inserted else { return }
        let readState = readState
        Task {
            let state = await Self.runInBackground { readState(folder) }
            comparingContextIDs.remove(contextID)
            completion(state)
        }
    }

    private static func runInBackground(_ work: @escaping @Sendable () -> GitState?) async -> GitState? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: work())
            }
        }
    }
}

/// 送ったときからの変化を表す，メモの下端の 1 行．文字の位置が動かないように，上ではなく下に出す．
@MainActor
final class SentStateBar: NSView {
    private static let shownHeight: CGFloat = 22
    private static let sideInset: CGFloat = 14
    private static let buttonSize: CGFloat = 16

    var onDismiss: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private lazy var heightConstraint = heightAnchor.constraint(equalToConstant: 0)

    var text: String? {
        didSet {
            label.stringValue = text ?? ""
            label.toolTip = text.map {
                $0 + "\n" + L10n.tr(ja: "最後に送ったときと，今の Git の状態の違いです", en: "What changed in Git since you last sent text")
            }
            updateVisibility()
        }
    }

    /// 折りたたんでいる間は表示しない．
    var isCollapsed = false {
        didSet { updateVisibility() }
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        let title = L10n.tr(ja: "次に送るまで表示しない", en: "Hide Until You Send Again")
        closeButton.isBordered = false
        closeButton.imagePosition = .imageOnly
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: title)
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .medium)
        closeButton.toolTip = title
        closeButton.target = self
        closeButton.action = #selector(dismiss)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        addSubview(closeButton)
        NSLayoutConstraint.activate([
            heightConstraint,
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.sideInset),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 6),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            closeButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
        ])
        updateVisibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ style: MemoStyle) {
        label.textColor = style.secondaryInk
        closeButton.contentTintColor = style.faintInk
    }

    private func updateVisibility() {
        isHidden = text == nil || isCollapsed
        heightConstraint.constant = isHidden ? 0 : Self.shownHeight
    }

    @objc private func dismiss() {
        onDismiss?()
    }
}
