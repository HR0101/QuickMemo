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

@MainActor
final class AppPreferences {
    static let shared = AppPreferences()
    /// これより薄いと，メモを読めなくなる．
    static let opacityRange = SettingDefaults.opacityRange

    private typealias Keys = SettingKeys

    private let defaults = UserDefaults.standard

    var opacity: Double {
        get {
            let val = defaults.double(forKey: Keys.opacity)
            return val == 0 ? 1.0 : Self.clampedOpacity(val)
        }
        set {
            defaults.set(Self.clampedOpacity(newValue), forKey: Keys.opacity)
        }
    }

    static func clampedOpacity(_ value: Double) -> Double {
        min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }

    /// 最後に使った文字の大きさ．
    var fontSize: Double {
        get {
            guard let value = defaults.object(forKey: Keys.fontSize) as? Double, value.isFinite else {
                return SettingDefaults.fontSize
            }
            return Self.clampedFontSize(value)
        }
        set { defaults.set(Self.clampedFontSize(newValue), forKey: Keys.fontSize) }
    }

    private static func clampedFontSize(_ value: Double) -> Double {
        min(max(value, SettingDefaults.fontSizeRange.lowerBound), SettingDefaults.fontSizeRange.upperBound)
    }

    /// 利用者が最後に変えた，メモのウインドウの大きさ．
    var memoSize: CGSize {
        get {
            guard let lengths = defaults.array(forKey: Keys.memoSize) as? [Double], lengths.count == 2,
                  lengths.allSatisfy(SettingDefaults.memoLengthRange.contains)
            else { return SettingDefaults.memoSize }
            return CGSize(width: lengths[0], height: lengths[1])
        }
        set { defaults.set([Double(newValue.width), Double(newValue.height)], forKey: Keys.memoSize) }
    }

    /// すべてのメモに使うテーマ．
    var theme: MemoTheme {
        get { defaults.string(forKey: Keys.theme).flatMap(MemoTheme.init(rawValue:)) ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: Keys.theme) }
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

    /// 画面のロックやスリープのときに，プライバシーモードをオンにする．
    var hidesOnLock: Bool {
        get { defaults.bool(forKey: Keys.hidesOnLock) }
        set { defaults.set(newValue, forKey: Keys.hidesOnLock) }
    }

    /// 自分の画面には表示したまま，画面共有や録画には映さない．
    var isExcludedFromCapture: Bool {
        get { defaults.bool(forKey: Keys.excludeFromCapture) }
        set { defaults.set(newValue, forKey: Keys.excludeFromCapture) }
    }

    /// 元に戻しにくい操作をターミナルで実行する前に，確認を出す．
    var confirmsRiskySend: Bool {
        get { defaults.object(forKey: Keys.confirmsRiskySend) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.confirmsRiskySend) }
    }

    /// 送ったときの Git の状態を記録し，変わっていたらメモに表示する．
    var showsSentState: Bool {
        get { defaults.object(forKey: Keys.showsSentState) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.showsSentState) }
    }

    /// メモから文章を送ったことがあるか．初めて送るまで，空のメモに使い方を表示する．
    var hasSentText: Bool {
        get { defaults.bool(forKey: Keys.hasSentText) }
        set { defaults.set(newValue, forKey: Keys.hasSentText) }
    }

    /// Claude Code で送信に使うキー．
    var submitKey: SubmitKey {
        get { defaults.string(forKey: Keys.submitKey).flatMap(SubmitKey.init(rawValue:)) ?? .automatic }
        set { defaults.set(newValue.rawValue, forKey: Keys.submitKey) }
    }

    /// 終わったメモの追記先．Obsidian の Vault または任意のフォルダ．
    var noteFolder: URL? {
        get {
            guard let path = defaults.string(forKey: Keys.noteFolder), !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set { defaults.set(newValue?.path, forKey: Keys.noteFolder) }
    }

    /// 追記するノートの選び方．
    var noteDestination: NoteDestination {
        get { defaults.string(forKey: Keys.noteDestination).flatMap(NoteDestination.init(rawValue:)) ?? .daily }
        set { defaults.set(newValue.rawValue, forKey: Keys.noteDestination) }
    }

    /// 追記するときに，リポジトリとブランチの名前，タグを書き加える．
    var addsNoteMetadata: Bool {
        get { defaults.bool(forKey: Keys.addsNoteMetadata) }
        set { defaults.set(newValue, forKey: Keys.addsNoteMetadata) }
    }

    /// メモを iCloud Drive にも書き出す．暗号化されないため，既定はオフ．
    var copiesToCloud: Bool {
        get { defaults.bool(forKey: Keys.copiesToCloud) }
        set { defaults.set(newValue, forKey: Keys.copiesToCloud) }
    }

    /// Mac に保存するメモと送信履歴を暗号化する．更新のたびにキーチェーンの許可が必要になるため，既定はオフ．
    var encryptsMemos: Bool {
        get { defaults.bool(forKey: Keys.encryptsMemos) }
        set { defaults.set(newValue, forKey: Keys.encryptsMemos) }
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

    /// メモの右上に出す項目．
    var headerItems: Set<HeaderItem> {
        get {
            guard let names = defaults.stringArray(forKey: Keys.headerItems) else { return HeaderItem.defaultItems }
            return Set(names.compactMap(HeaderItem.init(rawValue:)))
        }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Keys.headerItems) }
    }

    /// 右上のボタンを，メモにマウスを乗せている間だけ出す．
    var showsHeaderOnHover: Bool {
        get { defaults.bool(forKey: Keys.showsHeaderOnHover) }
        set { defaults.set(newValue, forKey: Keys.showsHeaderOnHover) }
    }

    /// nil なら，ショートカットを使わない．
    var hotkey: GlobalHotkey? {
        get {
            GlobalHotkey.load(
                stored: defaults.string(forKey: Keys.hotkey),
                legacyPreset: defaults.string(forKey: Keys.legacyHotkeyPreset)
            )
        }
        set { defaults.set(GlobalHotkey.storedValue(for: newValue), forKey: Keys.hotkey) }
    }

    var quickExportDirectory: URL {
        get {
            if let raw = defaults.string(forKey: Keys.quickExportDirectory), !raw.isEmpty {
                return URL(fileURLWithPath: raw, isDirectory: true)
            }
            return SettingDefaults.exportDirectory
        }
        set {
            defaults.set(newValue.path, forKey: Keys.quickExportDirectory)
        }
    }
}
