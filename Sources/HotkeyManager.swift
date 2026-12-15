import Foundation
import Carbon

final class HotkeyManager {
    static let shared = HotkeyManager()

    private var toggleHotKeyRef: EventHotKeyRef?
    private var quickClipboardHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    var onTogglePanel: (() -> Void)?
    var onQuickTranslateClipboard: (() -> Void)?

    private init() {
        installHandlerIfNeeded()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            guard let event = event else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr {
                if hotKeyID.id == 1 {
                    DispatchQueue.main.async {
                        HotkeyManager.shared.onTogglePanel?()
                    }
                } else if hotKeyID.id == 2 {
                    DispatchQueue.main.async {
                        HotkeyManager.shared.onQuickTranslateClipboard?()
                    }
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }

    func register(preset: HotkeyPreset, enableQuickClipboardHotkey: Bool) {
        unregisterAll()

        if let combo = preset.carbonKeyAndModifiers {
            let hotKeyID = EventHotKeyID(signature: OSType(0x5052454E), id: 1) // 'PREN' #1
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref) == noErr {
                toggleHotKeyRef = ref
            }
        }

        if enableQuickClipboardHotkey {
            // Cmd + Shift + R: Zero-popup silent clipboard translation
            let quickID = EventHotKeyID(signature: OSType(0x5052454E), id: 2) // 'PREN' #2
            var qRef: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(cmdKey | shiftKey), quickID, GetApplicationEventTarget(), 0, &qRef) == noErr {
                quickClipboardHotKeyRef = qRef
            }
        }
    }

    func unregisterAll() {
        if let ref = toggleHotKeyRef {
            UnregisterEventHotKey(ref)
            toggleHotKeyRef = nil
        }
        if let qRef = quickClipboardHotKeyRef {
            UnregisterEventHotKey(qRef)
            quickClipboardHotKeyRef = nil
        }
    }
}
