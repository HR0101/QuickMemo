import AppKit
import Foundation

@MainActor
func activateCurrentApp() {
    if #available(macOS 14.0, *) {
        NSApp.activate()
    } else {
        NSApp.activate(ignoringOtherApps: true)
    }
}

enum GlobalHotkeyPreset: String, CaseIterable, Sendable {
    case ctrlOptM = "ctrl_opt_m"
    case optSpace = "opt_space"
    case ctrlSpace = "ctrl_space"
    case cmdShiftM = "cmd_shift_m"
    case disabled = "disabled"

    var displayName: String {
        switch self {
        case .ctrlOptM: return "⌃⌥M"
        case .optSpace: return "⌥Space"
        case .ctrlSpace: return "⌃Space"
        case .cmdShiftM: return "⌘⇧M"
        case .disabled: return L10n.tr(ja: "無効", en: "Disabled")
        }
    }
}

@MainActor
final class AppPreferences {
    static let shared = AppPreferences()

    private enum Keys {
        static let opacity = "QuickMemo.opacity"
        static let hotkeyPreset = "QuickMemo.hotkeyPreset"
        static let quickExportDirectory = "QuickMemo.quickExportDirectory"
        static let memoRetentionDays = "QuickMemo.memoRetentionDays"
        static let privacyMode = "QuickMemo.privacyMode"
        static let excludeFromCapture = "QuickMemo.excludeFromCapture"
        static let noteFolder = "QuickMemo.noteFolder"
        /// v0.7.0 以前の「タブを閉じたら自動で追記」の設定．
        static let archivesClosedTabs = "QuickMemo.archivesClosedTabs"
        static let copiesToCloud = "QuickMemo.copiesToCloud"
        static let tabCloseAction = "QuickMemo.tabCloseAction"
    }

    private let defaults = UserDefaults.standard

    var opacity: Double {
        get {
            let val = defaults.double(forKey: Keys.opacity)
            return val == 0 ? 1.0 : min(max(val, 0.45), 1.0)
        }
        set {
            let clamped = min(max(newValue, 0.45), 1.0)
            defaults.set(clamped, forKey: Keys.opacity)
        }
    }

    var memoRetention: MemoRetention {
        get { MemoRetention(rawValue: defaults.integer(forKey: Keys.memoRetentionDays)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: Keys.memoRetentionDays) }
    }

    /// メモを画面に一切出さない．画面共有中に再起動しても表示されないよう，終了後も引き継ぐ．
    var isPrivacyModeOn: Bool {
        get { defaults.bool(forKey: Keys.privacyMode) }
        set { defaults.set(newValue, forKey: Keys.privacyMode) }
    }

    /// 自分の画面には表示したまま，画面共有や録画には映さない．
    var isExcludedFromCapture: Bool {
        get { defaults.bool(forKey: Keys.excludeFromCapture) }
        set { defaults.set(newValue, forKey: Keys.excludeFromCapture) }
    }

    /// 終わったメモの追記先．Obsidian の Vault または任意のフォルダ．
    var noteFolder: URL? {
        get {
            guard let path = defaults.string(forKey: Keys.noteFolder), !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set { defaults.set(newValue?.path, forKey: Keys.noteFolder) }
    }

    /// メモを iCloud Drive にも書き出す．暗号化されないため，既定はオフ．
    var copiesToCloud: Bool {
        get { defaults.bool(forKey: Keys.copiesToCloud) }
        set { defaults.set(newValue, forKey: Keys.copiesToCloud) }
    }

    /// タブが閉じられたときのメモの扱い．未設定なら以前の設定を引き継ぐ．
    var tabCloseAction: TabCloseAction {
        get {
            if let raw = defaults.string(forKey: Keys.tabCloseAction) {
                return TabCloseAction(rawValue: raw) ?? .keep
            }
            return defaults.bool(forKey: Keys.archivesClosedTabs) ? .archive : .keep
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.tabCloseAction)
            defaults.removeObject(forKey: Keys.archivesClosedTabs)
        }
    }

    var hotkeyPreset: GlobalHotkeyPreset {
        get {
            if let raw = defaults.string(forKey: Keys.hotkeyPreset),
               let preset = GlobalHotkeyPreset(rawValue: raw)
            {
                return preset
            }
            return .ctrlOptM
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.hotkeyPreset)
        }
    }

    var quickExportDirectory: URL {
        get {
            if let raw = defaults.string(forKey: Keys.quickExportDirectory), !raw.isEmpty {
                return URL(fileURLWithPath: raw, isDirectory: true)
            }
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("QuickMemo/exports", isDirectory: true)
        }
        set {
            defaults.set(newValue.path, forKey: Keys.quickExportDirectory)
        }
    }
}
