import Foundation
import Carbon

final class HotkeyManager {
    static let shared = HotkeyManager()

    private var toggleHotKeyRef: EventHotKeyRef?
    private var quickClipboardHotKeyRef: EventHotKeyRef?
    private var voiceHotKeyRef: EventHotKeyRef?
    private var screenshotHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    var onTogglePanel: (() -> Void)?
    var onQuickTranslateClipboard: (() -> Void)?
    /// Fixed shortcut ⌃⌥S: screenshot a region and translate the recognised text.
    var onScreenshot: (() -> Void)?
    /// The voice key reports both edges: a short tap = hands-free, holding it = push-to-talk.
    var onVoicePressed: (() -> Void)?
    var onVoiceReleased: (() -> Void)?
    /// False when the chosen voice combo is already taken by another app.
    private(set) var voiceHotkeyRegistered = false

    private init() {
        installHandlerIfNeeded()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]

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
            guard status == noErr else { return noErr }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let id = hotKeyID.id
            DebugLog.log("hotkey event id=\(id) pressed=\(pressed)")
            DispatchQueue.main.async {
                let manager = HotkeyManager.shared
                switch (id, pressed) {
                case (1, true): manager.onTogglePanel?()
                case (2, true): manager.onQuickTranslateClipboard?()
                case (3, true): manager.onVoicePressed?()
                case (3, false): manager.onVoiceReleased?()
                case (4, true): manager.onScreenshot?()
                default: break
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            2,
            &eventTypes,
            nil,
            &eventHandlerRef
        )
    }

    func register(
        preset: HotkeyPreset,
        enableQuickClipboardHotkey: Bool,
        voice: VoiceHotkeyPreset = AppSettings.shared.voiceHotkey
    ) {
        unregisterAll()

        if let combo = preset.carbonKeyAndModifiers {
            toggleHotKeyRef = registerCombo(combo, id: 1)
        }
        if enableQuickClipboardHotkey {
            // Cmd + Shift + R: 秒译 — translate the clipboard and replace the original in place
            quickClipboardHotKeyRef = registerCombo((UInt32(kVK_ANSI_R), UInt32(cmdKey | shiftKey)), id: 2)
        }
        if let combo = voice.carbonKeyAndModifiers {
            voiceHotKeyRef = registerCombo(combo, id: 3)
            voiceHotkeyRegistered = voiceHotKeyRef != nil
        } else {
            voiceHotkeyRegistered = false
        }
        // Ctrl + Option + S: 截图翻译
        screenshotHotKeyRef = registerCombo((UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey)), id: 4)
    }

    private func registerCombo(_ combo: (keyCode: UInt32, modifiers: UInt32), id: UInt32) -> EventHotKeyRef? {
        let hotKeyID = EventHotKeyID(signature: OSType(0x5052454E), id: id) // 'PREN'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        DebugLog.log("hotkey id=\(id) key=\(combo.keyCode) mods=\(combo.modifiers) status=\(status)")
        return status == noErr ? ref : nil
    }

    func unregisterAll() {
        for ref in [toggleHotKeyRef, quickClipboardHotKeyRef, voiceHotKeyRef, screenshotHotKeyRef] {
            if let ref { UnregisterEventHotKey(ref) }
        }
        toggleHotKeyRef = nil
        quickClipboardHotKeyRef = nil
        voiceHotKeyRef = nil
        screenshotHotKeyRef = nil
    }
}
