import AppKit

/// オートメーションの許可を調べ，許可がないときの直し方を案内する．
@MainActor
enum AutomationAccess {
    /// AppleScript で操作するターミナル．
    static let terminals = [
        (bundleID: TerminalBundleID.ghostty, name: "Ghostty"),
        (bundleID: TerminalBundleID.iTerm2, name: "iTerm2"),
        (bundleID: TerminalBundleID.terminalApp, name: "Terminal"),
    ]

    private static let settingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"

    /// 確認の画面を出さずに調べる．相手のアプリの応答を待つことがあるため，メインスレッドでは呼ばない．
    nonisolated static func permission(for bundleID: String) -> AutomationPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let address = target.aeDesc else { return .unknown }
        let status = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false)
        return permission(status: status)
    }

    nonisolated static func permission(status: OSStatus) -> AutomationPermission {
        switch Int(status) {
        case Int(noErr): return .allowed
        case errAEEventNotPermitted: return .denied
        case errAEEventWouldRequireUserConsent: return .notAsked
        case procNotFound: return .notRunning
        default: return .unknown
        }
    }

    static func diagnose(completion: @escaping @Sendable (AppDiagnostics) -> Void) {
        let savesMemos = AppPreferences.shared.memoRetention.isEnabled
        let terminals = terminals
        DispatchQueue.global(qos: .userInitiated).async {
            completion(AppDiagnostics(
                version: CLIParser.versionString,
                savesMemos: savesMemos,
                terminals: terminals.map {
                    AppDiagnostics.Terminal(bundleID: $0.bundleID, name: $0.name, permission: permission(for: $0.bundleID))
                }
            ))
        }
    }

    /// 送れなかった理由が許可かどうかを調べ，そうであれば知らせる．
    static func checkDenial(bundleID: String, onDenied: @escaping @MainActor (String) -> Void) {
        guard let terminal = terminals.first(where: { $0.bundleID == bundleID }) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard permission(for: bundleID) == .denied else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { onDenied(terminal.name) }
            }
        }
    }

    static func makeAlert(appName: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L10n.tr(
            ja: "\(appName) を操作する許可がありません", en: "QuickMemo is not allowed to control \(appName)"
        )
        let reason = L10n.tr(
            ja: "タブを見分けて文章を送るために，オートメーションの許可を使います．",
            en: "QuickMemo uses Automation to identify tabs and send text."
        )
        alert.informativeText = reason + "\n\n" + AutomationPermission.recoverySteps(appName: appName)
        alert.addButton(withTitle: L10n.tr(ja: "システム設定を開く", en: "Open System Settings"))
        alert.addButton(withTitle: L10n.tr(ja: "コマンドをコピー", en: "Copy Command"))
        alert.addButton(withTitle: L10n.tr(ja: "閉じる", en: "Close")).keyEquivalent = "\u{1b}"
        return alert
    }

    static func showHelp(appName: String) {
        activateCurrentApp()
        switch makeAlert(appName: appName).runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: settingsURL) { NSWorkspace.shared.open(url) }
        case .alertSecondButtonReturn:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(AutomationPermission.resetCommand, forType: .string)
        default:
            break
        }
    }
}
