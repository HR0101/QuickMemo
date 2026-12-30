import AppKit

/// 送信して実行する前に，元に戻しにくい操作かどうかを確かめる．
struct SendWarning: Equatable {
    enum Choice {
        case submit
        case paste
        case cancel
    }

    private static let commandLimit = 80

    /// 文章の中で見つかった，送ると危険な情報．
    let secret: SecretKind?
    /// 文章の中で見つかった，元に戻しにくいコマンド．
    let command: String?
    /// 管理者や本番環境，別のコンピュータにつながっていそうなタブの名前．
    let tabLabel: String?

    /// 確認が必要なければ nil．
    init?(text: String, tabLabels: [String]) {
        secret = SecretDetector.find(in: text)
        command = RiskyCommand.find(in: text)
        tabLabel = tabLabels.first(where: RiskyCommand.isSensitiveTab)
        if secret == nil && command == nil && tabLabel == nil {
            return nil
        }
    }

    var explanation: String {
        var lines: [String] = []
        if let secret {
            lines.append(L10n.tr(
                ja: "秘密の情報（\(secret.displayName)）が含まれています．AI のサービスや履歴に残ることがあります．",
                en: "It contains a secret (\(secret.displayName)). It may be kept by the AI service or in a history."
            ))
        }
        if let command {
            // 秘密の情報は，確認の画面にも表示しない．
            let shown = SecretDetector.find(in: command) != nil
                ? L10n.tr(ja: "（秘密の情報を含むため，表示しません）", en: "(not shown because it contains a secret)")
                : command.count > Self.commandLimit ? command.prefix(Self.commandLimit) + "…" : command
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
