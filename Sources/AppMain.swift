import AppKit
import QuartzCore
import SwiftUI

/// Hosting view that accepts the very first click even when PromptEN is not the active app.
/// Without this, clicking a button / drag grip in an inactive panel is swallowed by activation
/// (users had to click 2-3 times before the control reacted).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FloatingTranslatorPanel: NSPanel {
    /// Only the expanded window takes keyboard focus. The capsule never does: a click on 秒译 / 🎙
    /// must leave the user's terminal or editor as the key window, or the ⌘V that replaces the
    /// original (or types the dictated text) would land in the capsule.
    var acceptsKeyFocus = true
    override var canBecomeKey: Bool { acceptsKeyFocus }
    override var canBecomeMain: Bool { acceptsKeyFocus }

    /// Where a press that may turn into a window drag started (screen point, window origin), and
    /// how far the pointer has to travel before that press moves the panel.
    private var dragStart: (mouse: NSPoint, origin: NSPoint, threshold: CGFloat)?
    private var isDraggingWindow = false

    /// The panel moves itself: a press anywhere but text, controls and scroll views drags
    /// the panel once the pointer has travelled a few points, so moving it no longer depends on
    /// hitting the small grip, and a plain click still reaches the SwiftUI button under it.
    /// Moving by hand rather than with `performDrag` also keeps an app activation that lands
    /// mid-gesture from cancelling the drag.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            isDraggingWindow = false
            dragStart = nil
            if let threshold = windowDragThreshold(for: event) {
                dragStart = (mouse: NSEvent.mouseLocation, origin: frame.origin, threshold: threshold)
            }
        case .leftMouseDragged:
            if let start = dragStart {
                let mouse = NSEvent.mouseLocation
                if !isDraggingWindow && hypot(mouse.x - start.mouse.x, mouse.y - start.mouse.y) >= start.threshold {
                    isDraggingWindow = true
                }
                if isDraggingWindow {
                    setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                           y: start.origin.y + mouse.y - start.mouse.y))
                    return
                }
            }
        case .leftMouseUp:
            dragStart = nil
            if isDraggingWindow {
                isDraggingWindow = false
                // Release the press SwiftUI saw on mouse-down far from every control, so the
                // button the drag started on does not fire once the panel is dropped.
                if let release = NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: NSPoint(x: -10_000, y: -10_000),
                    modifierFlags: event.modifierFlags,
                    timestamp: event.timestamp,
                    windowNumber: windowNumber,
                    context: nil,
                    eventNumber: event.eventNumber,
                    clickCount: 1,
                    pressure: 0
                ) {
                    super.sendEvent(release)
                }
                return
            }
        default:
            break
        }
        super.sendEvent(event)
    }

    /// How far a press has to travel before it moves the panel, or nil when it never should:
    /// presses on text, AppKit controls, scroll views and SwiftUI controls marked `panelControl()`
    /// (SwiftUI buttons are not NSControls). A slightly shaky click on a button therefore still
    /// clicks it instead of nudging the panel a few points.
    private func windowDragThreshold(for event: NSEvent) -> CGFloat? {
        guard let content = contentView, let root = content.superview else { return nil }
        var view = content.hitTest(root.convert(event.locationInWindow, from: nil))
        guard view != nil else { return nil }
        while let current = view, current !== content {
            if current is DragGripNSView { return Self.backgroundDragThreshold }
            if current is NSText || current is NSControl || current is NSScrollView { return nil }
            view = current.superview
        }
        var point = content.convert(event.locationInWindow, from: nil)
        if !content.isFlipped { point.y = content.bounds.height - point.y }
        let hits = PanelControlZones.shared.current.filter { $0.rect.contains(point) }
        if let zone = hits.min(by: { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }) {
            return zone.dragThreshold
        }
        return Self.backgroundDragThreshold
    }

    private static let backgroundDragThreshold: CGFloat = 3

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        minSize = NSSize(width: 170, height: 38)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var contextMenu: NSMenu!
    private var panel: FloatingTranslatorPanel!
    private let settings = AppSettings.shared
    private var viewModel: TranslatorViewModel!
    private var lastExternalApp: NSRunningApplication?
    private var isResizingProgrammatically = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenuForEditShortcuts()

        viewModel = TranslatorViewModel()
        viewModel.onRequestReturnToPreviousApp = { [weak self] in
            self?.syncActivationStyleForMode()
            self?.returnFocusToPreviousApp()
        }
        viewModel.onRequestHideCompletely = { [weak self] in
            self?.hidePanelCompletely()
        }
        viewModel.onRequestExpandAndFocus = { [weak self] in
            self?.activateAndFocusPanel()
        }
        viewModel.onRequestScreenshot = { [weak self] in
            self?.startScreenshotTranslation()
        }
        viewModel.onLayoutSizeChanged = { [weak self] targetSize in
            self?.syncActivationStyleForMode()
            self?.syncKeyFocusForMode()
            self?.applyPanelSizeAtomically(to: targetSize)
        }

        viewModel.onVoiceSessionEnded = { [weak self] in
            self?.voiceSessionEnded()
        }

        observeFrontmostExternalApp()
        setupFloatingPanel()
        setupStatusBarItem()
        setupGlobalHotkey()
        ensureAccessibilityForInputFeatures()

        syncActivationStyleForMode()
        panel.orderFrontRegardless()
        if viewModel.surfaceMode == .compactWindow {
            activateAndFocusPanel()
        }
        UpdateManager.shared.autoCheckIfNeeded(settings: settings)
    }

    // MARK: - Edit & Window Menu (Cmd+C / Cmd+V / Cmd+A / Cmd+Z / Cmd+W Hide / Cmd+Q Quit)

    private func setupMainMenuForEditShortcuts() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "彻底隐藏窗口", action: #selector(hideCompletelyFromMenu), keyEquivalent: "w")
        appMenu.addItem(withTitle: "缩为迷你灵动岛", action: #selector(collapseToCapsuleAction), keyEquivalent: "m")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出 PromptEN", action: #selector(quitApp), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Activation Style (the panel stays non-activating in every mode)

    /// `.nonactivatingPanel` used to be removed at runtime for the expanded window. Flipping that
    /// bit once the panel exists leaves the WindowServer's activation state out of step with
    /// AppKit: a click on the inactive panel then sometimes waited for a full app activation
    /// (buttons felt sticky) and sometimes cancelled the window drag. The bit never changes now;
    /// the expanded window activates PromptEN right after it becomes key (`windowDidBecomeKey`).
    private func syncActivationStyleForMode() {
        guard let panel = panel, !panel.styleMask.contains(.nonactivatingPanel) else { return }
        panel.styleMask.insert(.nonactivatingPanel)
    }

    private func syncKeyFocusForMode() {
        guard let panel = panel else { return }
        let expanded = viewModel.surfaceMode == .compactWindow
        panel.acceptsKeyFocus = expanded
        if !expanded && panel.isKeyWindow { returnFocusToPreviousApp() }
    }

    // MARK: - Track Previous Active Application

    private func observeFrontmostExternalApp() {
        if let current = NSWorkspace.shared.frontmostApplication,
           current.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = current
            FrontmostAppTracker.shared.noteActivated(current)
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                Task { @MainActor in
                    self?.lastExternalApp = app
                    FrontmostAppTracker.shared.noteActivated(app)
                }
            }
        }
    }

    // MARK: - Floating Panel & Zero-Flicker Atomic Resize

    private func setupFloatingPanel() {
        let size = viewModel.desiredPanelSize
        let initialRect = NSRect(origin: .zero, size: size)
        panel = FloatingTranslatorPanel(contentRect: initialRect)
        panel.acceptsKeyFocus = viewModel.surfaceMode == .compactWindow
        panel.delegate = self

        let rootView = FloatingMainView(
            viewModel: viewModel,
            settings: settings,
            onHideCompletely: { [weak self] in
                self?.hidePanelCompletely()
            }
        )
        let hosting = FirstMouseHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        restoreOrPositionTopRight(for: size)
    }

    private func restoreOrPositionTopRight(for size: NSSize) {
        let defaults = UserDefaults.standard
        let fallbackScreen = NSScreen.main ?? NSScreen.screens.first
        let fallbackVisible = fallbackScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        if defaults.object(forKey: "savedAnchorTopY") != nil {
            let savedRightX = defaults.double(forKey: "savedAnchorRightX")
            let savedTopY = defaults.double(forKey: "savedAnchorTopY")
            // Multi-monitor safe: pick the screen whose visible frame contains the saved anchor
            // instead of always clamping onto NSScreen.main.
            let anchor = NSPoint(x: savedRightX, y: savedTopY)
            let targetScreen = NSScreen.screens.first(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(anchor) }) ?? fallbackScreen
            let visible = targetScreen?.visibleFrame ?? fallbackVisible
            var originX = savedRightX - size.width
            var originY = savedTopY - size.height
            originX = min(max(visible.minX + 4, originX), visible.maxX - size.width - 4)
            originY = min(max(visible.minY + 4, originY), visible.maxY - size.height - 4)
            isResizingProgrammatically = true
            panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: size), display: true)
            isResizingProgrammatically = false
        } else {
            let x = fallbackVisible.maxX - size.width - 14
            let y = fallbackVisible.maxY - size.height - 10
            panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
            savePanelAnchor()
        }
    }

    private func savePanelAnchor() {
        guard let panel = panel, !isResizingProgrammatically else { return }
        let defaults = UserDefaults.standard
        defaults.set(panel.frame.maxX, forKey: "savedAnchorRightX")
        defaults.set(panel.frame.maxY, forKey: "savedAnchorTopY")
    }

    func windowDidMove(_ notification: Notification) {
        savePanelAnchor()
    }

    func windowDidResignKey(_ notification: Notification) {
        if settings.autoHideOnBlur && viewModel.surfaceMode == .compactWindow {
            panel.orderOut(nil)
        }
    }

    /// The expanded window takes typing, the Edit menu and copy-and-return like a normal window,
    /// which needs PromptEN to be the active app. Activate after the click that made the panel
    /// key has been handled, not before it, so the click itself never waits for the app switch.
    func windowDidBecomeKey(_ notification: Notification) {
        guard viewModel.surfaceMode == .compactWindow, !NSApp.isActive else { return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Atomic synchronous frame resize (disables implicit CA buffer stretch -> 0ms switch, ZERO black screen flash!)
    private func applyPanelSizeAtomically(to newSize: NSSize) {
        guard let panel = panel else { return }
        let oldFrame = panel.frame
        if abs(oldFrame.width - newSize.width) < 1 && abs(oldFrame.height - newSize.height) < 1 {
            return
        }

        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let anchorRightSide = oldFrame.midX >= visible.midX

        let topY = oldFrame.maxY
        var newX = anchorRightSide ? (oldFrame.maxX - newSize.width) : oldFrame.minX
        var newY = topY - newSize.height

        newX = min(max(visible.minX + 4, newX), visible.maxX - newSize.width - 4)
        newY = min(max(visible.minY + 4, newY), visible.maxY - newSize.height - 4)

        let targetFrame = NSRect(origin: NSPoint(x: newX, y: newY), size: newSize)
        isResizingProgrammatically = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(targetFrame, display: true, animate: false)
        panel.invalidateShadow()
        CATransaction.commit()
        isResizingProgrammatically = false
        savePanelAnchor()
    }

    private func activateAndFocusPanel() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = front
        }
        syncActivationStyleForMode()
        panel.acceptsKeyFocus = viewModel.surfaceMode == .compactWindow
        applyPanelSizeAtomically(to: viewModel.desiredPanelSize)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func toggleInputBarViaHotkey() {
        if !panel.isVisible {
            viewModel.activeTab = .translator
            viewModel.surfaceMode = .compactWindow
            activateAndFocusPanel()
            viewModel.maybeGrabClipboardOnHotkey()
        } else if viewModel.surfaceMode == .miniCapsule {
            viewModel.activeTab = .translator
            viewModel.surfaceMode = .compactWindow
            activateAndFocusPanel()
            viewModel.maybeGrabClipboardOnHotkey()
        } else if panel.isKeyWindow {
            if settings.autoCollapseToCapsule {
                viewModel.collapseToCapsule()
                lastExternalApp?.activate()
            } else {
                hidePanelCompletely()
            }
        } else {
            activateAndFocusPanel()
            viewModel.maybeGrabClipboardOnHotkey()
        }
    }

    private func hidePanelCompletely() {
        panel.orderOut(nil)
        lastExternalApp?.activate()
    }

    private func returnFocusToPreviousApp() {
        lastExternalApp?.activate()
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = PromptENBrand.menuBarTemplateImage()
            button.imagePosition = .imageOnly
            button.toolTip = "PromptEN · 左键一键显示/隐藏窗口 · 右键更多功能"
            button.target = self
            button.action = #selector(statusBarClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        contextMenu = NSMenu()
        contextMenu.addItem(withTitle: "展开输入互译小框", action: #selector(openExpandedFromMenu), keyEquivalent: "")
        contextMenu.addItem(withTitle: "显示为迷你灵动岛胶囊", action: #selector(showMiniCapsuleFromMenu), keyEquivalent: "")
        contextMenu.addItem(withTitle: "秒译剪贴板 · 替换原文", action: #selector(silentTranslateFromMenu), keyEquivalent: "")
        contextMenu.addItem(withTitle: "语音输入：说中文直接输入译文", action: #selector(voiceFromMenu), keyEquivalent: "")
        contextMenu.addItem(withTitle: "截图翻译：框选屏幕文字", action: #selector(screenshotFromMenu), keyEquivalent: "")
        contextMenu.addItem(NSMenuItem.separator())
        contextMenu.addItem(withTitle: "检查更新...", action: #selector(checkUpdatesFromMenu), keyEquivalent: "")
        contextMenu.addItem(withTitle: "接口与快捷键设置...", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        contextMenu.addItem(withTitle: "彻底隐藏窗口 (⌘W)", action: #selector(hideCompletelyFromMenu), keyEquivalent: "")
        contextMenu.addItem(NSMenuItem.separator())
        contextMenu.addItem(withTitle: "退出 PromptEN", action: #selector(quitApp), keyEquivalent: "q")
        updateContextMenuTitles()
    }

    /// Keeps the shortcut badges in the menu-bar menu in step with settings.
    private func updateContextMenuTitles() {
        guard contextMenu.items.count >= 5 else { return }
        contextMenu.items[0].title = "展开输入互译小框 (\(settings.hotkeyPreset.shortBadge))"
        contextMenu.items[2].title = "秒译剪贴板 · 替换原文 (\(settings.quickHotkey.shortBadge))"
        contextMenu.items[3].title = "语音输入：说中文直接输入译文 (\(settings.voiceHotkey.shortBadge))"
        contextMenu.items[4].title = "截图翻译：框选屏幕文字 (\(settings.screenshotHotkey.shortBadge))"
    }

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleVisibilityFromStatusBar()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            statusItem.menu = contextMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            toggleVisibilityFromStatusBar()
        }
    }

    /// Standard intuitive macOS Menu Bar click: visible -> hide completely; hidden -> show!
    private func toggleVisibilityFromStatusBar() {
        if panel.isVisible {
            hidePanelCompletely()
        } else {
            viewModel.activeTab = .translator
            viewModel.surfaceMode = .compactWindow
            activateAndFocusPanel()
        }
    }

    @objc private func showMiniCapsuleFromMenu() {
        viewModel.surfaceMode = .miniCapsule
        syncActivationStyleForMode()
        applyPanelSizeAtomically(to: viewModel.desiredPanelSize)
        panel.orderFrontRegardless()
    }

    @objc private func openExpandedFromMenu() {
        viewModel.expandToInput()
    }

    @objc private func silentTranslateFromMenu() {
        if !panel.isVisible {
            viewModel.surfaceMode = .miniCapsule
            syncActivationStyleForMode()
            panel.orderFrontRegardless()
        }
        viewModel.silentTranslateClipboard()
    }

    @objc private func openSettingsFromMenu() {
        viewModel.activeTab = .settings
        viewModel.surfaceMode = .compactWindow
        activateAndFocusPanel()
    }

    @objc private func checkUpdatesFromMenu() {
        openSettingsFromMenu()
        UpdateManager.shared.check(manual: true)
    }

    @objc private func hideCompletelyFromMenu() {
        hidePanelCompletely()
    }

    @objc private func collapseToCapsuleAction() {
        viewModel.collapseToCapsule()
        lastExternalApp?.activate()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Voice Input

    private var panelHiddenBeforeVoice = false

    @objc private func voiceFromMenu() {
        showCapsuleIfHiddenForVoice()
        viewModel.toggleVoice(intoPanel: false)
    }

    // MARK: - Screenshot Translation (截图翻译)

    private var isCapturingScreenshot = false

    @objc private func screenshotFromMenu() {
        startScreenshotTranslation()
    }

    /// Hides PromptEN, runs the native region selector, OCRs the selection with Vision, then shows
    /// the recognised text in the translator and translates it like typed input.
    private func startScreenshotTranslation() {
        guard !isCapturingScreenshot else { return }
        isCapturingScreenshot = true
        let wasVisible = panel.isVisible
        let wasCapsule = viewModel.surfaceMode == .miniCapsule

        // Get PromptEN out of the way and bring back the app the user was looking at.
        if wasVisible { panel.orderOut(nil) }
        if let external = FrontmostAppTracker.shared.liveExternalApp() ?? lastExternalApp, !external.isTerminated,
           NSWorkspace.shared.frontmostApplication?.processIdentifier != external.processIdentifier {
            external.activate(options: [.activateAllWindows])
        }

        Task { @MainActor in
            defer { self.isCapturingScreenshot = false }
            // Let the panel disappear and the other app come forward before the screen freezes.
            try? await Task.sleep(nanoseconds: 180_000_000)
            do {
                let text = try await ScreenshotOCR.captureAndRecognize()
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    if wasVisible { self.restorePanelAfterScreenshot(wasCapsule: wasCapsule) }
                    self.presentScreenshotError("没有识别到文字。请框选包含清晰文字的屏幕区域再试一次。")
                } else {
                    self.viewModel.handleScreenshotText(trimmed)
                }
            } catch ScreenshotOCRError.cancelled {
                if wasVisible { self.restorePanelAfterScreenshot(wasCapsule: wasCapsule) }
            } catch ScreenshotOCRError.permissionDenied {
                if wasVisible { self.restorePanelAfterScreenshot(wasCapsule: wasCapsule) }
                self.presentScreenshotError(ScreenshotOCRError.permissionDenied.localizedDescription, openSettings: true)
            } catch {
                if wasVisible { self.restorePanelAfterScreenshot(wasCapsule: wasCapsule) }
                self.presentScreenshotError("截图识别失败：\(error.localizedDescription)")
            }
        }
    }

    private func restorePanelAfterScreenshot(wasCapsule: Bool) {
        viewModel.surfaceMode = wasCapsule ? .miniCapsule : .compactWindow
        applyPanelSizeAtomically(to: viewModel.desiredPanelSize)
        if wasCapsule {
            panel.orderFrontRegardless()
        } else {
            activateAndFocusPanel()
        }
    }

    private func presentScreenshotError(_ message: String, openSettings: Bool = false) {
        let alert = NSAlert()
        alert.messageText = "截图翻译"
        alert.informativeText = message
        if openSettings {
            alert.addButton(withTitle: "打开系统设置")
            alert.addButton(withTitle: "取消")
        } else {
            alert.addButton(withTitle: "好")
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if openSettings, response == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func showCapsuleIfHiddenForVoice() {
        guard !viewModel.voice.isActive, !panel.isVisible else { return }
        panelHiddenBeforeVoice = true
        viewModel.surfaceMode = .miniCapsule
        syncActivationStyleForMode()
        applyPanelSizeAtomically(to: viewModel.desiredPanelSize)
        panel.orderFrontRegardless()
    }

    private func handleVoiceHotkey(pressed: Bool) {
        guard pressed else {
            viewModel.voiceHotkeyReleased()
            return
        }
        let intoPanel = voiceGoesIntoPanel
        showCapsuleIfHiddenForVoice()
        viewModel.voiceHotkeyPressed(intoPanel: intoPanel)
    }

    /// Voice started while the user types in the expanded window fills that window instead.
    private var voiceGoesIntoPanel: Bool {
        panel.isVisible && panel.isKeyWindow
            && viewModel.surfaceMode == .compactWindow && viewModel.activeTab == .translator
    }

    private func configureVoiceTrigger() {
        let trigger = RightOptionTrigger.shared
        trigger.onPress = { [weak self] in self?.handleVoiceHotkey(pressed: true) }
        trigger.onRelease = { [weak self] in self?.handleVoiceHotkey(pressed: false) }
        trigger.onSpoiled = { [weak self] in self?.viewModel.cancelVoiceFromSpoiledPress() }
        trigger.onTap = { [weak self] in
            guard let self else { return }
            let intoPanel = self.voiceGoesIntoPanel
            self.showCapsuleIfHiddenForVoice()
            self.viewModel.toggleVoice(intoPanel: intoPanel)
        }
        trigger.setEnabled(settings.voiceHotkey == .rightOption)
    }

    /// A capsule shown only for a voice session goes away again once the text is delivered.
    private func voiceSessionEnded() {
        guard panelHiddenBeforeVoice else { return }
        panelHiddenBeforeVoice = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { [weak self] in
            guard let self, self.viewModel.surfaceMode == .miniCapsule,
                  !self.viewModel.isTranslating, !self.viewModel.voice.isActive else { return }
            self.panel.orderOut(nil)
        }
    }

    // MARK: - Accessibility (typing into other apps, the right ⌥ voice key)

    private var trustPollTimer: Timer?

    /// Replace-in-place, voice typing and the right ⌥ key all need Accessibility. Ask once (the
    /// first launch only); then notice the grant without a restart: global key monitors installed
    /// before the grant never receive events, so the voice key is set up again once it lands.
    private func ensureAccessibilityForInputFeatures() {
        guard !TextInjector.isTrusted else { return }
        let askedKey = "askedAccessibilityV1"
        if !UserDefaults.standard.bool(forKey: askedKey) {
            UserDefaults.standard.set(true, forKey: askedKey)
            TextInjector.requestTrust()
        }
        trustPollTimer?.invalidate()
        trustPollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard TextInjector.isTrusted else { return }
                timer.invalidate()
                self?.trustPollTimer = nil
                self?.configureVoiceTrigger()
            }
        }
    }

    // MARK: - Global Hotkeys

    private func setupGlobalHotkey() {
        HotkeyManager.shared.onTogglePanel = { [weak self] in
            Task { @MainActor in
                self?.toggleInputBarViaHotkey()
            }
        }
        HotkeyManager.shared.onQuickTranslateClipboard = { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }
                if !self.panel.isVisible {
                    self.viewModel.surfaceMode = .miniCapsule
                    self.syncActivationStyleForMode()
                    self.panel.orderFrontRegardless()
                }
                self.viewModel.silentTranslateClipboard()
            }
        }

        HotkeyManager.shared.onVoicePressed = { [weak self] in
            Task { @MainActor in
                self?.handleVoiceHotkey(pressed: true)
            }
        }
        HotkeyManager.shared.onVoiceReleased = { [weak self] in
            Task { @MainActor in
                self?.handleVoiceHotkey(pressed: false)
            }
        }
        HotkeyManager.shared.onScreenshot = { [weak self] in
            Task { @MainActor in
                self?.startScreenshotTranslation()
            }
        }
        HotkeyManager.shared.register(
            preset: settings.hotkeyPreset,
            quick: settings.quickHotkey,
            voice: settings.voiceHotkey,
            screenshot: settings.screenshotHotkey
        )

        configureVoiceTrigger()
        settings.onHotkeyChanged = { [weak self] in
            guard let self = self else { return }
            HotkeyManager.shared.register(
                preset: self.settings.hotkeyPreset,
                quick: self.settings.quickHotkey,
                voice: self.settings.voiceHotkey,
                screenshot: self.settings.screenshotHotkey
            )
            self.configureVoiceTrigger()
            self.updateContextMenuTitles()
        }
    }
}

@main
struct PromptENMain {
    static func main() {
        // Dev hook: PROMPTEN_SPEECH_TEST=/path/audio.aiff runs the speech recogniser on that file
        // with a few configurations, logs the outcome and exits (no UI, no microphone).
        if let path = ProcessInfo.processInfo.environment["PROMPTEN_SPEECH_TEST"], !path.isEmpty {
            SpeechSelfTest.run(path: path)
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
