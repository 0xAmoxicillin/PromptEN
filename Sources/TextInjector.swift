import AppKit
import ApplicationServices
import Carbon

// MARK: - 替换原文 / 语音直输：把文字送进当前输入框

/// `PROMPTEN_DEBUG=1` prints delivery decisions to stderr (never the text itself).
/// `PROMPTEN_LOG_FILE=/path` appends them to that file instead (for an app launched via `open`).
enum DebugLog {
    static let enabled = ProcessInfo.processInfo.environment["PROMPTEN_DEBUG"] == "1"
    private static let logFile: URL? = ProcessInfo.processInfo.environment["PROMPTEN_LOG_FILE"]
        .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }

    static func log(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let line = "[PromptEN] " + message() + "\n"
        if let url = logFile {
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
            } else {
                try? Data(line.utf8).write(to: url)
            }
        } else {
            FileHandle.standardError.write(Data(line.utf8))
        }
    }
}

/// The frontmost external app plus the pasteboard change count when it came to the front. Tells
/// "copied inside this terminal" (safe to delete the original) from "copied somewhere else".
@MainActor
final class FrontmostAppTracker {
    static let shared = FrontmostAppTracker()

    private(set) var currentApp: NSRunningApplication?
    private var changeCountAtActivation = NSPasteboard.general.changeCount
    private var ownChangeCounts: [Int] = []

    func noteActivated(_ app: NSRunningApplication) {
        currentApp = app
        changeCountAtActivation = NSPasteboard.general.changeCount
    }

    /// Call right after PromptEN itself writes the pasteboard.
    func noteOwnWrite() {
        ownChangeCounts.append(NSPasteboard.general.changeCount)
        if ownChangeCounts.count > 12 { ownChangeCounts.removeFirst(ownChangeCounts.count - 12) }
    }

    /// The external app the user is in right now: the live frontmost app when it is not PromptEN,
    /// otherwise the last external app we saw. Call at delivery time so switching apps while a
    /// dictation is still being recognised or translated does not paste into the old app.
    func liveExternalApp() -> NSRunningApplication? {
        let me = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != me, !front.isTerminated {
            noteActivated(front)
            return front
        }
        if let current = currentApp, !current.isTerminated { return current }
        return nil
    }

    func clipboardWasCopied(inside app: NSRunningApplication?) -> Bool {
        guard let app, let current = currentApp, current.processIdentifier == app.processIdentifier else { return false }
        let now = NSPasteboard.general.changeCount
        return now != changeCountAtActivation && !ownChangeCounts.contains(now)
    }
}

enum ReplacePlan: Equatable {
    /// Terminal input: Backspace x n, then paste.
    case deleteThenPaste(Int)
    /// An editable field selects the original (still, or after we selected it): paste over it.
    case pasteOverSelection
    /// No idea where the original is, but the user is typing here: insert only.
    case pasteAtCaret
    /// Leave the translation on the clipboard (the 1.0 behaviour).
    case copyOnly
}

/// Pure helpers, kept free of AppKit state so they are unit-testable.
enum ReplaceLogic {
    static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "dev.warp.Warp",
        "dev.warp.Warp-Preview", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty",
        "io.alacritty", "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio",
        "com.termius-dmg.mac"
    ]

    /// Editors with a built-in terminal (where Claude Code / Codex often run).
    static let codeEditorBundleIDs: Set<String> = [
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
        "com.exafunction.windsurf", "com.vscodium", "dev.zed.Zed", "cn.trae.app", "cn.trae.solo.app",
        "dev.kiro.desktop", "com.qoder.ide", "com.google.antigravity-ide", "com.google.antigravity",
        "com.tencent.codebuddycn"
    ]

    /// Every VS Code fork (Cursor, Trae, Kiro, Qoder, Antigravity, CodeBuddy …) keeps the workbench
    /// here inside its app bundle, so forks missing from the list above are still recognised.
    static let vsCodeWorkbenchPath = "Contents/Resources/app/out/vs/workbench"

    static func isTerminal(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return terminalBundleIDs.contains(bundleID)
    }

    static func isCodeEditor(bundleID: String?, bundleURL: URL? = nil) -> Bool {
        if let bundleID, codeEditorBundleIDs.contains(bundleID) { return true }
        guard let bundleURL else { return false }
        return FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent(vsCodeWorkbenchPath).path)
    }

    /// Characters to erase in a terminal input. Counting what was copied over-counts box padding and
    /// soft-wrap breaks, which is harmless: extra Backspaces at the start of an input do nothing.
    static func deleteCount(for original: String) -> Int {
        original.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    /// Strips what a terminal selection drags along from a TUI input box: box-drawing borders,
    /// the prompt marker (Claude Code `>`, Codex `›`, `❯`) and pad spaces.
    static func cleanTerminalSelection(_ raw: String) -> String {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var kept: [String] = []
        for line in lines {
            var scalars = String.UnicodeScalarView()
            var hadBorder = false
            for scalar in line.unicodeScalars {
                if (0x2500...0x257F).contains(scalar.value) { hadBorder = true } else { scalars.append(scalar) }
            }
            let cleaned = String(scalars).trimmingCharacters(in: .whitespaces)
            if cleaned.isEmpty && hadBorder { continue }
            kept.append(cleaned)
        }
        if let first = kept.first {
            for marker in ["> ", "❯ ", "› "] where first.hasPrefix(marker) {
                kept[0] = String(first.dropFirst(marker.count))
                break
            }
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalized(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Every item and type on the pasteboard, so a temporary paste can put the user's clipboard back.
struct PasteboardSnapshot {
    private let items: [[(NSPasteboard.PasteboardType, Data)]]

    @MainActor static func capture(_ pb: NSPasteboard) -> PasteboardSnapshot {
        let items = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        return PasteboardSnapshot(items: items)
    }

    @MainActor func restore(_ pb: NSPasteboard) {
        pb.clearContents()
        let restored = items.compactMap { pairs -> NSPasteboardItem? in
            guard !pairs.isEmpty else { return nil }
            let item = NSPasteboardItem()
            for (type, data) in pairs { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pb.writeObjects(restored) }
    }
}

@MainActor
enum TextInjector {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    private static var askedForTrust = false

    @discardableResult
    static func requestTrust() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Shows the system prompt at most once per launch.
    static func requestTrustOnce() {
        guard !isTrusted, !askedForTrust else { return }
        askedForTrust = true
        requestTrust()
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Accessibility probing

    static func focusedElement(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? String
    }

    /// xterm.js in VS Code / Cursor labels its input "Terminal 1, zsh …".
    static func looksLikeTerminal(_ element: AXUIElement) -> Bool {
        let names = [kAXDescriptionAttribute, kAXTitleAttribute, kAXRoleDescriptionAttribute, kAXHelpAttribute]
        let hay = names.compactMap { stringAttribute(element, $0 as String) }.joined(separator: " ").lowercased()
        return hay.contains("terminal") || hay.contains("终端")
    }

    static func selectLastOccurrence(of text: String, in element: AXUIElement) -> Bool {
        guard let value = stringAttribute(element, kAXValueAttribute as String) else { return false }
        let found = (value as NSString).range(of: text, options: .backwards)
        guard found.location != NSNotFound else { return false }
        var range = CFRange(location: found.location, length: found.length)
        guard let axRange = AXValueCreate(.cfRange, &range),
              AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, axRange) == .success else {
            return false
        }
        let selected = stringAttribute(element, kAXSelectedTextAttribute as String) ?? ""
        return ReplaceLogic.normalized(selected) == ReplaceLogic.normalized(text)
    }

    /// Electron apps build their accessibility tree only when asked.
    static func enableElectronAccessibility(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    static func planReplace(original: String, app: NSRunningApplication?, copiedInside: Bool) -> ReplacePlan {
        guard let app, !app.isTerminated, isTrusted else { return .copyOnly }
        let bundleID = app.bundleIdentifier
        if ReplaceLogic.isTerminal(bundleID: bundleID) {
            return copiedInside ? .deleteThenPaste(ReplaceLogic.deleteCount(for: original)) : .pasteAtCaret
        }
        let isEditor = ReplaceLogic.isCodeEditor(bundleID: bundleID, bundleURL: app.bundleURL)
        // Electron apps (the VS Code family, Claude, Cherry Studio …) only build their accessibility
        // tree when an assistive client asks for it. Without this their input is invisible to us.
        enableElectronAccessibility(pid: app.processIdentifier)
        guard let element = focusedElement(pid: app.processIdentifier) else {
            // Nothing readable through Accessibility. The user has just copied inside this app, so the
            // original is normally still selected: a plain ⌘V replaces it and never deletes anything.
            return copiedInside ? .pasteAtCaret : .copyOnly
        }
        if isEditor, looksLikeTerminal(element) {
            return copiedInside ? .deleteThenPaste(ReplaceLogic.deleteCount(for: original)) : .pasteAtCaret
        }
        let target = ReplaceLogic.normalized(original)
        guard !target.isEmpty else { return .copyOnly }
        guard stringAttribute(element, kAXValueAttribute as String) != nil else {
            // The focused control does not expose its text (custom UI, web view, canvas): best effort.
            return copiedInside ? .pasteAtCaret : .copyOnly
        }
        if let selected = stringAttribute(element, kAXSelectedTextAttribute as String),
           ReplaceLogic.normalized(selected) == target {
            return .pasteOverSelection
        }
        return selectLastOccurrence(of: target, in: element) ? .pasteOverSelection : .copyOnly
    }

    // MARK: Synthetic keys

    private static let modifierKeys: [(CGEventFlags, CGKeyCode)] = [
        (.maskCommand, CGKeyCode(kVK_Command)), (.maskShift, CGKeyCode(kVK_Shift)),
        (.maskAlternate, CGKeyCode(kVK_Option)), (.maskControl, CGKeyCode(kVK_Control))
    ]
    private static let modifierMask: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]

    private static func postModifier(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, source: CGEventSource?) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        event.type = .flagsChanged
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    /// Presses `key` the way a person does: modifier down, key down/up, modifier up. A lone flagged
    /// key event leaves the modifier "held" in the session state, and that poisons every later key.
    static func tap(_ key: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let wanted = flags.intersection(modifierMask)
        var held: CGEventFlags = []
        for (flag, code) in modifierKeys where wanted.contains(flag) {
            held.insert(flag)
            postModifier(code, down: true, flags: held, source: source)
        }
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
        for (flag, code) in modifierKeys.reversed() where wanted.contains(flag) {
            held.remove(flag)
            postModifier(code, down: false, flags: held, source: source)
        }
    }

    /// Releases modifiers the session still believes are down (left behind by other automation).
    static func releaseStuckModifiers() {
        let source = CGEventSource(stateID: .combinedSessionState)
        var remaining = CGEventSource.flagsState(.combinedSessionState).intersection(modifierMask)
        for (flag, code) in modifierKeys where remaining.contains(flag) {
            remaining.remove(flag)
            postModifier(code, down: false, flags: remaining, source: source)
        }
    }

    /// A hotkey's modifiers may still be held (⌘⇧R, ⌥Space): wait for the user to let go. Whatever is
    /// still "down" after the timeout is stale state, and it would merge into our keys: release it.
    static func waitForModifiersReleased(timeout: TimeInterval = 1.0) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if CGEventSource.flagsState(.combinedSessionState).intersection(modifierMask).isEmpty { return }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        releaseStuckModifiers()
        try? await Task.sleep(nanoseconds: 30_000_000)
    }

    static func bringToFront(_ app: NSRunningApplication) async -> Bool {
        if app.isTerminated { return false }
        let pid = app.processIdentifier
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { return true }
        if app.isHidden { app.unhide() }
        // Re-activate while waiting: a single activate() can be dropped while another app is
        // mid-switch or still animating into full screen.
        for attempt in 0..<40 {
            if attempt % 8 == 0 { app.activate(options: [.activateAllWindows]) }
            try? await Task.sleep(nanoseconds: 40_000_000)
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                try? await Task.sleep(nanoseconds: 160_000_000)
                return true
            }
        }
        return false
    }

    /// Puts `text` into `app`'s focused input: Backspace x deleteCount first (if any), then ⌘V.
    /// Without Accessibility permission, or when the app can't be focused, it changes nothing and
    /// returns false. The pasted text stays on the clipboard, so the user can paste it again later;
    /// `restoreClipboard: true` puts the previous clipboard back afterwards (temporary paste).
    static func deliver(_ text: String, to app: NSRunningApplication?, deleteCount: Int = 0, restoreClipboard: Bool) async -> Bool {
        guard isTrusted else { return false }
        if let app {
            guard await bringToFront(app) else { return false }
        }
        await waitForModifiersReleased()
        let pb = NSPasteboard.general
        let snapshot = restoreClipboard ? PasteboardSnapshot.capture(pb) : nil
        if deleteCount > 0 {
            for i in 0..<deleteCount {
                tap(CGKeyCode(kVK_Delete))
                // TUI inputs (Claude Code, Codex) may read a burst of DEL bytes as one key: pace them.
                try? await Task.sleep(nanoseconds: i % 10 == 9 ? 14_000_000 : 6_000_000)
            }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        pb.clearContents()
        pb.setString(text, forType: .string)
        if restoreClipboard {
            // Clipboard managers skip transient items, so a voice paste leaves no history entry.
            pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        }
        FrontmostAppTracker.shared.noteOwnWrite()
        let written = pb.changeCount
        tap(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
        if let snapshot {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if pb.changeCount == written {
                snapshot.restore(pb)
                FrontmostAppTracker.shared.noteOwnWrite()
            }
        }
        return true
    }
}
