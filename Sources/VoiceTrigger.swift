import AppKit

/// Voice key "右 ⌥": the right Option key on its own.
/// - held alone past 0.18 s: push-to-talk (`onPress`, then `onRelease` when it is let go)
/// - a quick tap: hands-free (`onTap`; stops by itself after a pause, or tap again)
/// - pressed together with any other key: it was a shortcut, nothing starts (or `onSpoiled`).
/// The short wait keeps ⌥-shortcuts from flashing the microphone indicator. No hotkey registration
/// is involved, so it cannot collide with ⌥Space (Claude / ChatGPT Quick Entry, Raycast, Alfred).
/// Global key monitors need the Accessibility permission, which typing the text needs anyway.
@MainActor
final class RightOptionTrigger {
    static let shared = RightOptionTrigger()

    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onTap: (() -> Void)?
    var onSpoiled: (() -> Void)?

    private var monitors: [Any] = []
    private var isDown = false
    private var spoiled = false
    private var fired = false
    private var pressTask: Task<Void, Never>?

    private static let rightOptionKeyCode: UInt16 = 61
    private static let holdDelay: UInt64 = 180_000_000

    func setEnabled(_ enabled: Bool) {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        reset()
        guard enabled else { return }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func reset() {
        pressTask?.cancel()
        pressTask = nil
        isDown = false
        spoiled = false
        fired = false
    }

    private func handle(_ event: NSEvent) {
        if event.type == .keyDown {
            if isDown { spoil() }
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard event.keyCode == Self.rightOptionKeyCode else {
            if isDown { spoil() }
            return
        }
        if flags.contains(.option) {
            guard !isDown else { return }
            reset()
            isDown = true
            // Alone means no ⌘ ⇧ ⌃ held with it.
            guard flags.subtracting([.option, .capsLock, .function, .numericPad]).isEmpty else {
                spoiled = true
                return
            }
            pressTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: Self.holdDelay)
                guard let self, !Task.isCancelled, self.isDown, !self.spoiled else { return }
                self.fired = true
                self.onPress?()
            }
        } else if isDown {
            let wasFired = fired
            let wasSpoiled = spoiled
            reset()
            guard !wasSpoiled else { return }
            if wasFired { onRelease?() } else { onTap?() }
        }
    }

    private func spoil() {
        guard !spoiled else { return }
        spoiled = true
        pressTask?.cancel()
        if fired { onSpoiled?() }
    }
}
