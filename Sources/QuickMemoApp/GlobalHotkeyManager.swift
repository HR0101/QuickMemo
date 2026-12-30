import Carbon
import Foundation

@MainActor
protocol HotkeyRegistering: AnyObject {
    /// 指定したショートカットを登録できず，使えない状態か．
    var isUnavailable: Bool { get }

    @discardableResult
    func register(_ hotkey: GlobalHotkey?) -> Bool
}

@MainActor
final class GlobalHotkeyManager: HotkeyRegistering {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private(set) var isUnavailable = false
    var onHotKeyPressed: (() -> Void)?

    /// 今のショートカットを，新しいものに入れ替える．nil なら無効にする．
    /// - Returns: 登録できたか．ほかのアプリが同じキーを使っていても，macOS は成功を返す．
    @discardableResult
    func register(_ hotkey: GlobalHotkey?) -> Bool {
        unregisterHotKey()
        isUnavailable = false
        guard let hotkey else { return true }
        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: 0x514D_454D, id: 1) // 'QMEM'
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(hotkey.keyCode),
            hotkey.modifiers.carbonFlags,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newRef
        )
        guard status == noErr else {
            isUnavailable = true
            return false
        }
        hotKeyRef = newRef
        return true
    }

    func unregisterAll() {
        unregisterHotKey()
        if let handler = handlerRef {
            RemoveEventHandler(handler)
            handlerRef = nil
        }
    }

    private func unregisterHotKey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        var ref: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, hotKeyID.id == 1 else {
                    return OSStatus(eventNotHandledErr)
                }
                let rawAddress = UInt(bitPattern: userData)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let ptr = UnsafeMutableRawPointer(bitPattern: rawAddress) else { return }
                        let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(ptr).takeUnretainedValue()
                        manager.onHotKeyPressed?()
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &ref
        )
        if status == noErr {
            handlerRef = ref
        }
    }
}
