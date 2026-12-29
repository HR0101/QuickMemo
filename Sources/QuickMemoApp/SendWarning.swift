import AppKit

/// 送信して実行する前に，元に戻しにくい操作かどうかを確かめる．
struct SendWarning: Equatable {
    enum Choice {
        case submit
        case paste
        case cancel
    }

    private static let commandLimit = 80

    /// 文章の中で見つかった，元に戻しにくいコマンド．
    let command: String?
    /// 管理者や本番環境，別のコンピュータにつながっていそうなタブの名前．
    let tabLabel: String?

    /// 確認が必要なければ nil．
    init?(text: String, tabLabel: String?) {
        command = RiskyCommand.find(in: text)
        self.tabLabel = tabLabel.flatMap { RiskyCommand.isSensitiveTab(label: $0) ? $0 : nil }
        if command == nil && self.tabLabel == nil {
            return nil
        }
    }

    var explanation: String {
        var lines: [String] = []
        if let command {
            let shown = command.count > Self.commandLimit ? command.prefix(Self.commandLimit) + "…" : command
            lines.append(L10n.tr(ja: "元に戻しにくい操作が含まれています：\n\(shown)", en: "It contains a command that is hard to undo:\n\(shown)"))
        }
        if let tabLabel {
            lines.append(L10n.tr(
                ja: "管理者や本番環境，別のコンピュータのタブかもしれません：\n\(tabLabel)",
                en: "This tab may be a root, production, or remote session:\n\(tabLabel)"
            ))
        }
        return lines.joined(separator: "\n\n")
    }

    /// Return キーだけでは実行されないよう，貼り付けを最初の選択肢にする．
    @MainActor
    func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr(ja: "ターミナルへ送信して実行しますか？", en: "Send to the terminal and run?")
        alert.informativeText = explanation
        alert.addButton(withTitle: L10n.tr(ja: "貼り付けだけ", en: "Paste Only"))
        alert.addButton(withTitle: L10n.tr(ja: "送信して実行", en: "Send and Run"))
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        return alert
    }

    @MainActor
    func ask() -> Choice {
        activateCurrentApp()
        switch makeAlert().runModal() {
        case .alertFirstButtonReturn: return .paste
        case .alertSecondButtonReturn: return .submit
        default: return .cancel
        }
    }
}
