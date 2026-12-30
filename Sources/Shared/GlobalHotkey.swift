import Foundation

/// どのアプリを使っていても，メモを開けるキー．
public struct GlobalHotkey: Sendable, Equatable {
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        fileprivate static let all: Modifiers = [.control, .option, .shift, .command]
    }

    /// 登録できない理由．
    public enum Problem: Sendable, Equatable {
        /// 文字の入力ができなくなる．
        case needsModifier
        /// ⌘C など，どのアプリでも使う操作ができなくなる．
        case commandOnly
        /// ⌥← や ⇧⌘← など，文字を編集するときの操作ができなくなる．
        case textEditing
        /// メモを送る ⇧⌘↩ などと重なる．
        case sending
    }

    /// 刻印ではなく，キーの位置を表す番号．
    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let standard = GlobalHotkey(keyCode: 46, modifiers: [.control, .option])

    /// F1〜F20 の番号．
    public var functionKeyNumber: Int? {
        Self.functionKeyCodes.firstIndex(of: keyCode).map { $0 + 1 }
    }

    private static let functionKeyCodes: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    private static let returnKeyCodes: Set<UInt16> = [36, 76]
    /// Return，Tab，Delete，Home，End，Page Up，Page Down，矢印．
    private static let editingKeyCodes = returnKeyCodes.union([48, 51, 115, 116, 117, 119, 121, 123, 124, 125, 126])

    public var problem: Problem? {
        guard functionKeyNumber == nil else { return nil }
        if modifiers.contains(.command), Self.returnKeyCodes.contains(keyCode) { return .sending }
        switch modifiers.subtracting(.shift) {
        case []: return .needsModifier
        case .command where !modifiers.contains(.shift): return .commandOnly
        case .option, .command:
            return Self.editingKeyCodes.contains(keyCode) ? .textEditing : nil
        default: return nil
        }
    }

    /// 刻印はキーボードの配列で変わるため，標準以外のキーは番号で表す．
    public var positionText: String {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let prefix = symbols.filter { modifiers.contains($0.0) }.map(\.1).joined()
        if let number = functionKeyNumber { return "\(prefix)F\(number)" }
        if self == Self.standard { return "\(prefix)M" }
        return prefix + L10n.tr(ja: "（キーの番号 \(keyCode)）", en: " (key code \(keyCode))")
    }

    // MARK: - 保存

    /// 「無効」を選んだことを表す値．
    private static let disabledValue = "disabled"

    public static func storedValue(for hotkey: GlobalHotkey?) -> String {
        hotkey.map { "\($0.keyCode):\($0.modifiers.rawValue)" } ?? disabledValue
    }

    /// 保存した値を読む．新しい形式の値がなければ，以前の選択肢から読み替える．無効のときは nil．
    public static func load(stored: String?, legacyPreset: String?) -> GlobalHotkey? {
        guard let stored else {
            guard legacyPreset != disabledValue else { return nil }
            return legacyPreset.flatMap { legacyPresets[$0] } ?? standard
        }
        guard stored != disabledValue else { return nil }
        // 壊れた値や，登録できない組み合わせは使わない．
        let parts = stored.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let keyCode = UInt16(parts[0]), let rawModifiers = Int(parts[1]) else { return standard }
        let hotkey = GlobalHotkey(keyCode: keyCode, modifiers: Modifiers(rawValue: rawModifiers).intersection(.all))
        return hotkey.problem == nil ? hotkey : standard
    }

    private static let spaceKeyCode: UInt16 = 49
    private static let legacyPresets: [String: GlobalHotkey] = [
        "ctrl_opt_m": standard,
        "opt_space": GlobalHotkey(keyCode: spaceKeyCode, modifiers: .option),
        "ctrl_space": GlobalHotkey(keyCode: spaceKeyCode, modifiers: .control),
        "cmd_shift_m": GlobalHotkey(keyCode: standard.keyCode, modifiers: [.command, .shift]),
    ]
}
