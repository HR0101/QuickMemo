import AppKit
import Carbon

// MARK: - 表示とキーボードの配列

@MainActor
enum KeyboardLayout {
    private static let maxLength = 4

    /// キーを押したときの文字．日本語を入力していても英字を返すよう，英字用の配列で調べる．
    static func character(for keyCode: UInt16, shift: Bool = false) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var units = [UniChar](repeating: 0, count: maxLength)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return OSStatus(paramErr) }
            return UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), shift ? UInt32(shiftKey >> 8) : 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState, units.count, &length, &units
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: units, count: length)
    }
}

extension GlobalHotkey.Modifiers {
    private static let symbols: [(GlobalHotkey.Modifiers, NSEvent.ModifierFlags, carbon: Int, String)] = [
        (.control, .control, controlKey, "⌃"), (.option, .option, optionKey, "⌥"),
        (.shift, .shift, shiftKey, "⇧"), (.command, .command, cmdKey, "⌘"),
    ]

    init(_ flags: NSEvent.ModifierFlags) {
        self = Self.symbols.reduce(into: []) { if flags.contains($1.1) { $0.insert($1.0) } }
    }

    init(carbonFlags: Int) {
        self = Self.symbols.reduce(into: []) { if carbonFlags & $1.carbon != 0 { $0.insert($1.0) } }
    }

    var carbonFlags: UInt32 {
        Self.symbols.reduce(0) { contains($1.0) ? $0 | UInt32($1.carbon) : $0 }
    }

    var displayName: String {
        Self.symbols.filter { contains($0.0) }.map(\.3).joined()
    }
}

@MainActor
extension GlobalHotkey {
    /// 文字のないキーの名前．
    private static let keyNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Help: "Help",
        kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadClear: "⌧", kVK_JIS_Eisu: "英数", kVK_JIS_Kana: "かな",
    ]

    var displayName: String {
        modifiers.displayName + keyName
    }

    private var keyName: String {
        if let number = functionKeyNumber { return "F\(number)" }
        if let name = Self.keyNames[Int(keyCode)] { return name }
        let character = KeyboardLayout.character(for: keyCode)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return character.isEmpty ? L10n.tr(ja: "キー\(keyCode)", en: "Key \(keyCode)") : character.uppercased()
    }

    // MARK: - ほかの操作との重なり

    /// 同じキーを使う，メモの操作の名前．
    func menuItemTitle(in menu: NSMenu?) -> String? {
        /// このキーで働く，メニューのショートカットの書き方．「⇧=」と「+」のように，2 通りあることがある．
        var equivalents: [(key: String, modifiers: Modifiers)] = []
        let character = KeyboardLayout.character(for: keyCode)?.lowercased()
        if let character {
            equivalents.append((character, modifiers))
        }
        if modifiers.contains(.shift),
           let shifted = KeyboardLayout.character(for: keyCode, shift: true)?.lowercased(), shifted != character
        {
            equivalents.append((shifted, modifiers.subtracting(.shift)))
        }

        func search(_ menu: NSMenu) -> String? {
            for item in menu.items {
                if let submenu = item.submenu, let title = search(submenu) { return title }
                let key = item.keyEquivalent
                guard !key.isEmpty else { continue }
                var itemModifiers = Modifiers(item.keyEquivalentModifierMask)
                // 大文字のキーは，⇧ を含む．
                if key != key.lowercased() { itemModifiers.insert(.shift) }
                if equivalents.contains(where: { $0.key == key.lowercased() && $0.modifiers == itemModifiers }) {
                    return item.title
                }
            }
            return nil
        }
        return menu.flatMap(search)
    }

    /// システム設定で有効になっている，macOS のショートカットと同じか．
    var isUsedByMacOS: Bool {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr,
              let hotkeys = unmanaged?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        return hotkeys.contains { entry in
            guard entry[kHISymbolicHotKeyEnabled] as? Bool == true,
                  entry[kHISymbolicHotKeyCode] as? Int == Int(keyCode),
                  let flags = entry[kHISymbolicHotKeyModifiers] as? Int
            else { return false }
            // 矢印や F1 などには，fn を押さなくても fn の印が付く．ほかのキーでは，fn も押す別の組み合わせになる．
            let needsFn = flags & Int(kEventKeyModifierFnMask) != 0 && !hasImplicitFn
            return !needsFn && Modifiers(carbonFlags: flags) == modifiers
        }
    }

    private static let implicitFnKeyCodes: Set<Int> = [
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
        kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help,
    ]

    private var hasImplicitFn: Bool {
        functionKeyNumber != nil || Self.implicitFnKeyCodes.contains(Int(keyCode))
    }

    /// ⌃C や ⌃R など，ターミナルで使う操作と重なるか．
    var isTerminalControl: Bool {
        guard modifiers == .control, let character = KeyboardLayout.character(for: keyCode)?.unicodeScalars.first else {
            return false
        }
        return ("a"..."z").contains(character)
    }
}

// MARK: - 記録

/// 設定画面で，新しいショートカットのキー入力を受け取る．
@MainActor
final class HotkeyRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    /// 押している途中の ⌃ や ⌥．
    @Published private(set) var heldModifiers: GlobalHotkey.Modifiers = []
    /// 直前に押したキーを使えない理由．
    @Published private(set) var problem: String?

    /// 記録の間は，今のショートカットを止める．やめたときも，終えたときも，必ず false で呼ぶ．
    var onRecordingChanged: ((Bool) -> Void)?
    var onRecorded: ((GlobalHotkey) -> Void)?
    private var monitor: Any?

    func start() {
        guard !isRecording else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            // ⌘Q や ⌘W も記録の対象にし，メニューの操作として働かせない．
            return nil
        }
        guard monitor != nil else { return }
        problem = nil
        heldModifiers = []
        isRecording = true
        onRecordingChanged?(true)
    }

    func stop() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        problem = nil
        heldModifiers = []
        isRecording = false
        onRecordingChanged?(false)
    }

    private func handle(_ event: NSEvent) {
        let modifiers = GlobalHotkey.Modifiers(event.modifierFlags)
        guard event.type == .keyDown else {
            heldModifiers = modifiers
            return
        }
        guard !event.isARepeat else { return }
        if event.keyCode == UInt16(kVK_Escape), modifiers.isEmpty {
            stop()
            return
        }
        let hotkey = GlobalHotkey(keyCode: event.keyCode, modifiers: modifiers)
        problem = Self.problem(with: hotkey)
        guard problem == nil else { return }
        stop()
        onRecorded?(hotkey)
    }

    private static func problem(with hotkey: GlobalHotkey) -> String? {
        let name = hotkey.displayName
        switch hotkey.problem {
        case .needsModifier:
            return L10n.tr(
                ja: "\(name) は使えません．⌃，⌥，⌘ のどれかと組み合わせてください．",
                en: "\(name) can't be used. Combine a key with ⌃, ⌥, or ⌘."
            )
        case .commandOnly:
            return L10n.tr(
                ja: "\(name) は使えません．ほかのアプリの操作と重なるため，⌃，⌥，⇧ も加えてください．",
                en: "\(name) can't be used because apps rely on it. Add ⌃, ⌥, or ⇧."
            )
        case .textEditing:
            return L10n.tr(
                ja: "\(name) は，文字を編集するときに使うため登録できません．", en: "\(name) can't be used because it edits text."
            )
        case .sending:
            return L10n.tr(ja: "\(name) は，メモの送信に使います．", en: "\(name) is used to send a memo.")
        case nil:
            return hotkey.menuItemTitle(in: NSApp.mainMenu).map { title in
                L10n.tr(ja: "\(name) は，メモの「\(title)」で使っています．", en: "\(name) is already used for \(title) in a memo.")
            }
        }
    }
}
