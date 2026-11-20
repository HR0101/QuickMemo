import Carbon
import Foundation

@MainActor
final class GlobalHotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    var onHotKeyPressed: (() -> Void)?

    func register(preset: GlobalHotkeyPreset) {
        unregisterHotKey()
        guard preset != .disabled else { return }

        installHandlerIfNeeded()

        let keyCode: UInt32
        let modifiers: UInt32
        switch preset {
        case .ctrlOptM:
            keyCode = UInt32(kVK_ANSI_M)
            modifiers = UInt32(controlKey | optionKey)
        case .optSpace:
            keyCode = UInt32(kVK_Space)
            modifiers = UInt32(optionKey)
        case .ctrlSpace:
            keyCode = UInt32(kVK_Space)
            modifiers = UInt32(controlKey)
        case .cmdShiftM:
            keyCode = UInt32(kVK_ANSI_M)
            modifiers = UInt32(cmdKey | shiftKey)
        case .disabled:
            return
        }

        let hotKeyID = EventHotKeyID(signature: 0x514D_454D, id: 1) // 'QMEM'
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newRef
        )
        if status == noErr {
            hotKeyRef = newRef
        }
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
