import AppKit
import SwiftUI

// MARK: - Skins (换肤)

enum AppSkin: String, CaseIterable, Identifiable {
    case obsidian
    case ember
    case aurora
    case neon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidian: return "黑曜石"
        case .ember: return "熔金"
        case .aurora: return "极光"
        case .neon: return "霓虹"
        }
    }

    var bgTop: Color {
        switch self {
        case .obsidian: return Color(red: 0.082, green: 0.088, blue: 0.122)
        case .ember: return Color(red: 0.145, green: 0.088, blue: 0.062)
        case .aurora: return Color(red: 0.050, green: 0.105, blue: 0.145)
        case .neon: return Color(red: 0.105, green: 0.055, blue: 0.155)
        }
    }

    var bgBottom: Color {
        switch self {
        case .obsidian: return Color(red: 0.048, green: 0.051, blue: 0.072)
        case .ember: return Color(red: 0.050, green: 0.030, blue: 0.025)
        case .aurora: return Color(red: 0.018, green: 0.038, blue: 0.065)
        case .neon: return Color(red: 0.040, green: 0.020, blue: 0.075)
        }
    }

    var accentStart: Color {
        switch self {
        case .obsidian: return Color(red: 0.40, green: 0.42, blue: 0.96)
        case .ember: return Color(red: 1.00, green: 0.45, blue: 0.16)
        case .aurora: return Color(red: 0.10, green: 0.64, blue: 0.86)
        case .neon: return Color(red: 0.95, green: 0.20, blue: 0.70)
        }
    }

    var accentEnd: Color {
        switch self {
        case .obsidian: return Color(red: 0.56, green: 0.35, blue: 0.96)
        case .ember: return Color(red: 1.00, green: 0.24, blue: 0.36)
        case .aurora: return Color(red: 0.16, green: 0.80, blue: 0.60)
        case .neon: return Color(red: 0.45, green: 0.30, blue: 1.00)
        }
    }

    var amber: Color {
        switch self {
        case .obsidian: return Color(red: 0.96, green: 0.68, blue: 0.22)
        case .ember: return Color(red: 1.00, green: 0.76, blue: 0.30)
        case .aurora: return Color(red: 0.55, green: 0.90, blue: 0.75)
        case .neon: return Color(red: 0.30, green: 0.92, blue: 1.00)
        }
    }

    var rimIdleColors: [Color] {
        switch self {
        case .obsidian:
            return [Color.white.opacity(0.36), Color(red: 0.88, green: 0.50, blue: 0.38).opacity(0.38),
                    Color(red: 0.44, green: 0.46, blue: 0.96).opacity(0.35), Color.white.opacity(0.14)]
        case .ember:
            return [Color(red: 1.00, green: 0.88, blue: 0.55).opacity(0.50), Color(red: 1.00, green: 0.55, blue: 0.22).opacity(0.42),
                    Color(red: 1.00, green: 0.24, blue: 0.38).opacity(0.34), Color.white.opacity(0.14)]
        case .aurora:
            return [Color(red: 0.55, green: 0.95, blue: 0.98).opacity(0.45), Color(red: 0.25, green: 0.90, blue: 0.70).opacity(0.36),
                    Color(red: 0.30, green: 0.50, blue: 1.00).opacity(0.40), Color.white.opacity(0.14)]
        case .neon:
            return [Color(red: 1.00, green: 0.35, blue: 0.80).opacity(0.48), Color(red: 0.25, green: 0.90, blue: 1.00).opacity(0.40),
                    Color(red: 0.62, green: 0.32, blue: 1.00).opacity(0.40), Color.white.opacity(0.14)]
        }
    }

    var workingColors: [Color] {
        switch self {
        case .obsidian:
            return [Color(red: 0.92, green: 0.48, blue: 0.35), Color(red: 0.62, green: 0.38, blue: 0.98),
                    Color(red: 0.24, green: 0.78, blue: 0.98), Color(red: 0.98, green: 0.74, blue: 0.28),
                    Color(red: 0.92, green: 0.48, blue: 0.35)]
        case .ember:
            return [Color(red: 1.00, green: 0.45, blue: 0.16), Color(red: 1.00, green: 0.24, blue: 0.36),
                    Color(red: 1.00, green: 0.84, blue: 0.40), Color(red: 1.00, green: 0.55, blue: 0.20),
                    Color(red: 1.00, green: 0.45, blue: 0.16)]
        case .aurora:
            return [Color(red: 0.25, green: 0.90, blue: 0.70), Color(red: 0.20, green: 0.75, blue: 0.95),
                    Color(red: 0.30, green: 0.50, blue: 1.00), Color(red: 0.55, green: 0.95, blue: 0.98),
                    Color(red: 0.25, green: 0.90, blue: 0.70)]
        case .neon:
            return [Color(red: 1.00, green: 0.25, blue: 0.75), Color(red: 0.25, green: 0.90, blue: 1.00),
                    Color(red: 0.62, green: 0.32, blue: 1.00), Color(red: 1.00, green: 0.90, blue: 0.30),
                    Color(red: 1.00, green: 0.25, blue: 0.75)]
        }
    }

    var workingGlow: Color {
        switch self {
        case .obsidian: return Color(red: 0.52, green: 0.38, blue: 0.96)
        case .ember: return Color(red: 1.00, green: 0.40, blue: 0.20)
        case .aurora: return Color(red: 0.20, green: 0.80, blue: 0.85)
        case .neon: return Color(red: 0.95, green: 0.25, blue: 0.80)
        }
    }
}

// MARK: - Design Tokens (skin-aware)

enum ObsidianTheme {
    static var skin: AppSkin { AppSettings.shared.skin }
    static var accentStart: Color { skin.accentStart }
    static var accentEnd: Color { skin.accentEnd }
    static let emerald = Color(red: 0.18, green: 0.82, blue: 0.58)
    static var amber: Color { skin.amber }
    static let coral = Color(red: 0.96, green: 0.38, blue: 0.40)

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentStart, accentEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var glassBorder: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(0.20), Color.white.opacity(0.06)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Native IME-safe Input TextView

final class IMETextView: NSTextView {
    var placeholderString: String = ""
    var onEnterSubmit: (() -> Void)?
    var onDidPaste: (() -> Void)?
    var onEscapePressed: (() -> Void)?

    /// Let the first click focus the editor even when PromptEN is inactive.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.makeKey()
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if event.keyCode == 53 {
            onEscapePressed?()
            return
        }

        if event.keyCode == 36 || event.keyCode == 76 {
            if flags.contains(.shift) || flags.contains(.option) {
                super.insertNewlineIgnoringFieldEditor(nil)
                return
            } else {
                onEnterSubmit?()
                return
            }
        }

        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        super.pasteAsPlainText(sender)
        DispatchQueue.main.async { [weak self] in
            self?.onDidPaste?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !hasMarkedText() && !placeholderString.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(0.34)
            ]
            let inset = textContainerInset
            let rect = NSRect(
                x: inset.width + 5,
                y: inset.height,
                width: bounds.width - inset.width * 2 - 34,
                height: bounds.height - inset.height * 2
            )
            (placeholderString as NSString).draw(in: rect, withAttributes: attrs)
        }
    }
}

struct SourceInputEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void
    var onPasteTrigger: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = IMETextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        textView.textColor = NSColor.white.withAlphaComponent(0.94)
        textView.insertionPointColor = NSColor(calibratedRed: 0.52, green: 0.54, blue: 1.0, alpha: 1.0)
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: .greatestFiniteMagnitude)

        textView.placeholderString = placeholder
        textView.onEnterSubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }
        textView.onDidPaste = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onPasteTrigger()
        }
        textView.onEscapePressed = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onEscape()
        }

        scrollView.documentView = textView
        context.coordinator.textView = textView

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            textView.window?.makeFirstResponder(textView)
        }

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.placeholderString = placeholder
        if !textView.hasMarkedText() && textView.string != text {
            textView.string = text
            textView.needsDisplay = true
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SourceInputEditor
        weak var textView: IMETextView?

        init(_ parent: SourceInputEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
            tv.needsDisplay = true
        }
    }
}

// MARK: - Root Morphing View

struct FloatingMainView: View {
    @ObservedObject var viewModel: TranslatorViewModel
    @ObservedObject var settings: AppSettings
    var onHideCompletely: () -> Void

    private var activePair: ResolvedLanguagePair {
        if !viewModel.translatedText.isEmpty || viewModel.isTranslating {
            return viewModel.lastResolvedPair
        }
        return viewModel.liveResolvedPair
    }

    private var islandGlowMood: IslandGlowMood {
        if viewModel.isVoiceActive { return .listening }
        if viewModel.isTranslating { return .working }
        switch viewModel.capsuleState {
        case .working: return .working
        case .success: return .success
        case .error: return .error
        case .listening: return .listening
        case .idle: break
        }
        if viewModel.isStatusError { return .error }
        if viewModel.showCopiedToast { return .success }
        return .idle
    }

    var body: some View {
        DynamicIslandContainer(
            isCapsule: viewModel.surfaceMode == .miniCapsule,
            mood: islandGlowMood,
            showMascot: settings.showClaudeMascot,
            runwayWidth: viewModel.surfaceMode == .miniCapsule ? CapsuleMetrics.width : viewModel.panelCardWidth,
            skin: settings.skin
        ) {
            switch viewModel.surfaceMode {
            case .miniCapsule:
                miniCapsuleView
                    .frame(width: CapsuleMetrics.width, height: 38)
            case .compactWindow:
                expandedCompactView
                    .frame(width: viewModel.panelCardWidth)
            }
        }
        .preferredColorScheme(.dark)
        .onPreferenceChange(PanelControlZonesKey.self) { zones in
            PanelControlZones.shared.current = zones
        }
    }

    // MARK: - Stage 1: Ultra-Compact Mini Capsule (218 x 38)

    private var miniCapsuleView: some View {
        HStack(spacing: 0) {
            // Native AppKit window drag handle so dragging NEVER misfires!
            WindowDragGrip()
                .frame(width: 26, height: 38)
                .overlay {
                    Image(systemName: "circle.grid.2x2.fill")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.32))
                        .allowsHitTesting(false)
                }
                .help("按住拖动灵动岛位置")

            Button {
                viewModel.capsulePrimaryTapped()
            } label: {
                HStack(spacing: 5) {
                    capsuleIndicatorIcon
                    Text(capsuleLabelText)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(capsuleTextColor)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .panelControl(dragAfter: 6)
            .help("秒译 (\(settings.quickHotkey.shortBadge))：复制中文后点一下，自动翻译并替换原文；复制的是外语则译成中文写回剪贴板")

            Button {
                viewModel.requestScreenshotTranslation()
            } label: {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 28, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .panelControl(dragAfter: 6)
            .help("截图翻译：框选屏幕上无法复制的文字（\(settings.screenshotHotkey.shortBadge)）")

            CapsuleMicKey(
                isListening: viewModel.isVoiceActive,
                level: viewModel.voiceLevel,
                hotkeyBadge: settings.voiceHotkey.shortBadge
            ) {
                viewModel.toggleVoice(intoPanel: false)
            }
            .panelControl(dragAfter: 6)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 1, height: 16)

            Button {
                viewModel.expandToInput()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 30, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .panelControl(dragAfter: 6)
            .help("展开输入条 (\(settings.hotkeyPreset.shortBadge))")

            Button {
                if viewModel.isVoiceActive {
                    viewModel.cancelVoice()
                } else {
                    onHideCompletely()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.45))
                    .frame(width: 26, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .panelControl(dragAfter: 6)
            .help("彻底隐藏到顶部菜单栏（随时点顶部 ⇄ 图标或按快捷键唤出）")
        }
        .frame(height: 38)
        .contextMenu {
            Button("展开输入小框") { viewModel.expandToInput() }
            Button("截图翻译（\(settings.screenshotHotkey.shortBadge)）") { viewModel.requestScreenshotTranslation() }
            Button(viewModel.isVoiceActive ? "结束语音并输入" : "🎙 语音输入（\(settings.voiceHotkey.shortBadge)）") {
                viewModel.toggleVoice(intoPanel: false)
            }
            Button("打开设置...") {
                viewModel.activeTab = .settings
                viewModel.surfaceMode = .compactWindow
                viewModel.onRequestExpandAndFocus?()
            }
            Divider()
            Button("彻底隐藏到顶部菜单栏") { onHideCompletely() }
            Button("退出 PromptEN") { NSApp.terminate(nil) }
        }
    }

    @ViewBuilder
    private var capsuleIndicatorIcon: some View {
        switch viewModel.capsuleState {
        case .idle:
            PromptENBadgeMark(size: 15)
        case .working:
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.8)
        case .success:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(ObsidianTheme.emerald)
        case .listening:
            VoiceLevelDot(level: viewModel.voiceLevel)
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(ObsidianTheme.coral)
        }
    }

    private var capsuleLabelText: String {
        switch viewModel.capsuleState {
        case .idle:
            if settings.targetLanguage == .smartAuto {
                return "秒译剪贴板"
            } else {
                return "秒译→\(settings.targetLanguage.shortLabel(customName: settings.customLanguageName))"
            }
        case .working(let msg):
            return msg
        case .success(let msg):
            return msg
        case .error(let msg):
            return msg
        case .listening(let msg):
            return msg
        }
    }

    private var capsuleTextColor: Color {
        switch viewModel.capsuleState {
        case .idle: return .white.opacity(0.90)
        case .working: return ObsidianTheme.amber
        case .success: return ObsidianTheme.emerald
        case .error: return ObsidianTheme.coral
        case .listening: return VoiceTheme.rose
        }
    }

    // MARK: - Stage 2 & 3: Compact Spotlight Bar

    private var expandedCompactView: some View {
        VStack(spacing: 0) {
            compactMicroHeader

            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)

            switch viewModel.activeTab {
            case .translator:
                compactTranslatorContent
            case .history:
                compactHistoryContent
            case .settings:
                compactSettingsContent
            }
        }
    }

    private var compactMicroHeader: some View {
        let pair = viewModel.liveResolvedPair
        let hasInput = !viewModel.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(spacing: 4) {
            // Source Language Dropdown Pill (20+ Languages + Auto + Custom)
            Menu {
                ForEach(AppLanguage.sourceChoices) { lang in
                    Button {
                        viewModel.activeTab = .translator
                        settings.sourceLanguage = lang
                        viewModel.notifySizeChange()
                        if hasInput && lang != .custom {
                            viewModel.translateNow()
                        }
                    } label: {
                        HStack {
                            Text(lang.menuTitle)
                            if settings.sourceLanguage == lang {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(sourceHeaderBadge(pair: pair, hasInput: hasInput))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .panelControl()
            .fixedSize()
            .help("选择源语言（默认自动识别全球任意语言）")

            // Swap / Reverse-Translate Button
            Button {
                viewModel.activeTab = .translator
                viewModel.swapDirectionAndContent()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.80))
                    .frame(width: 20, height: 20)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .panelControl()
            .help("互换源语言与目标语言；若下方已有译文，直接反向回译")

            // Target Language Dropdown Pill (Smart Auto + 20+ Languages + Custom)
            Menu {
                ForEach(AppLanguage.targetChoices) { lang in
                    Button {
                        viewModel.activeTab = .translator
                        settings.targetLanguage = lang
                        viewModel.notifySizeChange()
                        if hasInput && lang != .custom {
                            viewModel.translateNow()
                        }
                    } label: {
                        HStack {
                            Text(lang.menuTitle)
                            if settings.targetLanguage == lang {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(targetHeaderBadge(pair: pair, hasInput: hasInput))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(ObsidianTheme.accentGradient.opacity(0.88))
                    .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .panelControl()
            .fixedSize()
            .help("选择目标译文语言（支持中/英/日/韩/俄/法/德/西/越/阿等 20+ 语种及任意自定义语种）")

            // Mode toggle pill (直译 vs 增强/提炼)
            Button {
                viewModel.activeTab = .translator
                settings.mode = (settings.mode == .precise) ? .structured : .precise
                if hasInput {
                    viewModel.translateNow()
                }
            } label: {
                Text(settings.mode.shortTitle(for: pair))
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundColor(settings.mode == .structured ? ObsidianTheme.amber : .white.opacity(0.75))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(settings.mode == .structured ? ObsidianTheme.amber.opacity(0.18) : Color.white.opacity(0.09))
                    )
            }
            .buttonStyle(.plain)
            .panelControl()
            .help("点击切换：\(TranslationMode.precise.title(for: pair)) / \(TranslationMode.structured.title(for: pair))")

            if pair.target == .enUS && viewModel.activeTab == .translator {
                Menu {
                    ForEach(TargetAgent.allCases) { agent in
                        Button {
                            settings.targetAgent = agent
                        } label: {
                            HStack {
                                Text(agent.title)
                                if settings.targetAgent == agent {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(settings.targetAgent == .universal ? "通用" : settings.targetAgent.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.50))
                }
                .menuStyle(.borderlessButton)
                .panelControl()
                .fixedSize()
                .help("针对目标 Agent 微调英文风格")
            }

            // Draggable spacer in top bar
            WindowDragGrip()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            microIconButton(
                viewModel.isVoiceActive && viewModel.voiceIntoPanel ? "mic.fill" : "mic",
                active: viewModel.isVoiceActive && viewModel.voiceIntoPanel,
                tip: "语音输入：说中文，自动填进输入框并翻译（再点一次结束）"
            ) {
                viewModel.toggleVoice(intoPanel: true)
            }
            microIconButton("doc.on.clipboard", active: false, tip: "粘贴剪贴板并立即互译") {
                viewModel.pasteFromClipboardAndTranslate()
            }

            microIconButton("camera.viewfinder", active: false, tip: "截图翻译：框选屏幕上无法复制的文字，OCR 后自动翻译 (\(settings.screenshotHotkey.shortBadge))") {
                viewModel.requestScreenshotTranslation()
            }

            microIconButton("clock", active: viewModel.activeTab == .history, tip: "最近记录") {
                viewModel.activeTab = (viewModel.activeTab == .history) ? .translator : .history
            }

            microIconButton("slider.horizontal.3", active: viewModel.activeTab == .settings, tip: "接口与设置") {
                viewModel.activeTab = (viewModel.activeTab == .settings) ? .translator : .settings
            }

            microIconButton("minus", active: false, tip: "缩成迷你灵动岛胶囊") {
                viewModel.collapseToCapsule()
            }

            microIconButton("xmark", active: false, tip: "彻底隐藏到顶部菜单栏 (⌘W)") {
                onHideCompletely()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
    }

    private func sourceHeaderBadge(pair: ResolvedLanguagePair, hasInput: Bool) -> String {
        if settings.sourceLanguage == .auto && hasInput {
            return "自动·\(pair.detectedSource.shortLabel(customName: settings.customLanguageName))"
        }
        return settings.sourceLanguage.shortLabel(customName: settings.customLanguageName)
    }

    private func targetHeaderBadge(pair: ResolvedLanguagePair, hasInput: Bool) -> String {
        if settings.targetLanguage == .smartAuto {
            if hasInput {
                return "智能·\(pair.target.shortLabel(customName: settings.customLanguageName))"
            }
            return "智能互译"
        }
        // With Source = Auto a locked target that matches the detected source flips direction in
        // resolvePair; show the language the result will actually be in, not the stale setting.
        if hasInput {
            return pair.target.shortLabel(customName: settings.customLanguageName)
        }
        return settings.targetLanguage.shortLabel(customName: settings.customLanguageName)
    }

    private func microIconButton(_ icon: String, active: Bool, tip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(active ? ObsidianTheme.accentStart : .white.opacity(0.60))
                .frame(width: 21, height: 21)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? ObsidianTheme.accentStart.opacity(0.18) : Color.clear)
                )
                // The whole key takes the click. With the plain style only the glyph pixels
                // would, and the minus sign is a 9 x 1 pt target.
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .panelControl()
        .help(tip)
    }

    private func shortcutPickerRow<Value: Hashable, Content: View>(
        _ title: String,
        selection: Binding<Value>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.8))
            Spacer()
            Picker("", selection: selection) { content() }
                .frame(width: 150)
                .labelsHidden()
        }
    }

    // MARK: - Compact Translator Content

    private var compactTranslatorContent: some View {
        let outPair = activePair

        return VStack(spacing: 0) {
            // Optional Custom Language Inline Bar (only shown if user chose "自定义任意语言...")
            if viewModel.hasCustomLanguageSelected {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 10.5))
                        .foregroundColor(ObsidianTheme.accentStart)
                    TextField("输入任意目标/源语言名称（如：粤语、马来语、希伯来语、波斯语、文言文）", text: $settings.customLanguageName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundColor(.white)
                        .onSubmit {
                            viewModel.translateNow()
                        }
                }
                .padding(.horizontal, 10)
                .frame(height: 29)
                .background(Color.white.opacity(0.05))
                Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            }

            // Seamless Spotlight Input Area
            ZStack(alignment: .bottomTrailing) {
                SourceInputEditor(
                    text: $viewModel.sourceText,
                    placeholder: compactPlaceholder,
                    onSubmit: {
                        viewModel.translateNow()
                    },
                    onPasteTrigger: {
                        if settings.autoTranslateOnPaste {
                            viewModel.translateNow()
                        }
                    },
                    onEscape: {
                        if viewModel.shouldShowResultDrawer {
                            viewModel.clearAll()
                        } else if settings.autoCollapseToCapsule {
                            viewModel.collapseToCapsule()
                        } else {
                            onHideCompletely()
                        }
                    }
                )
                .frame(height: viewModel.panelSourceHeight)
                .padding(.horizontal, 5)
                .padding(.top, 1)

                HStack(spacing: 5) {
                    if !viewModel.sourceText.isEmpty && !viewModel.isTranslating {
                        Button {
                            viewModel.clearAll()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white.opacity(0.45))
                                .frame(width: 20, height: 20)
                                .background(Color.white.opacity(0.08))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .panelControl()
                        .help("清空 (Esc)")
                    }

                    Button {
                        if viewModel.isTranslating {
                            viewModel.stopTranslation()
                        } else {
                            viewModel.translateNow()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    viewModel.isTranslating
                                    ? AnyShapeStyle(ObsidianTheme.coral.opacity(0.85))
                                    : AnyShapeStyle(ObsidianTheme.accentGradient)
                                )
                                .frame(width: 24, height: 24)

                            Image(systemName: viewModel.isTranslating ? "stop.fill" : "arrow.up")
                                .font(.system(size: viewModel.isTranslating ? 9 : 11, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .buttonStyle(.plain)
                    .panelControl()
                    .help(viewModel.isTranslating ? "停止生成" : "立即翻译 (Enter)")
                }
                .padding(.trailing, 11)
                .padding(.bottom, 10)
            }

            // Auto-Expanding Result Drawer
            if viewModel.shouldShowResultDrawer {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(resultDividerColor)
                        .frame(height: 1)

                    TextEditor(text: $viewModel.translatedText)
                        .font(.system(size: 12.8, weight: .regular))
                        .foregroundColor(.white.opacity(0.95))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 6)
                        .padding(.top, 4)
                        .frame(height: viewModel.panelResultHeight)
                        .overlay(alignment: .topLeading) {
                            if viewModel.translatedText.isEmpty && viewModel.isTranslating {
                                Text(viewModel.statusMessage)
                                    .font(.system(size: 12))
                                    .foregroundColor(ObsidianTheme.amber.opacity(0.9))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .allowsHitTesting(false)
                            } else if viewModel.translatedText.isEmpty && viewModel.isStatusError {
                                Text(viewModel.statusMessage)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(ObsidianTheme.coral)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack(spacing: 6) {
                        Text(viewModel.statusMessage.isEmpty ? compactNodeBadge : viewModel.statusMessage)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(
                                viewModel.isStatusError ? ObsidianTheme.coral :
                                (viewModel.showCopiedToast ? ObsidianTheme.emerald : .white.opacity(0.45))
                            )
                            .lineLimit(1)

                        Spacer()

                        Button {
                            viewModel.togglePanelExpanded()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: viewModel.isPanelExpandedActive
                                    ? "arrow.down.right.and.arrow.up.left"
                                    : "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 9, weight: .bold))
                                Text(viewModel.isPanelExpandedActive ? "还原" : "放大")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundColor(.white.opacity(0.85))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.09))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .panelControl()
                        .help(viewModel.isPanelExpandedActive ? "还原为小框" : "放大结果框，方便查看长译文")

                        Button {
                            viewModel.copyToClipboard(viewModel.translatedText)
                            viewModel.statusMessage = "✓ 已复制\(outPair.targetNoun)"
                        } label: {
                            Text("复制")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.09))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .panelControl()
                        .disabled(viewModel.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button {
                            viewModel.copyAndReturnToApp()
                        } label: {
                            HStack(spacing: 3) {
                                Text("切回粘贴")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("↵")
                                    .font(.system(size: 10))
                            }
                            .foregroundColor(.black.opacity(0.88))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(
                                viewModel.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.white.opacity(0.2)
                                : ObsidianTheme.emerald
                            )
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .panelControl()
                        .disabled(viewModel.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .padding(.bottom, 5)
                }
                .background(Color.black.opacity(0.24))
            }
        }
    }

    private var resultDividerColor: Color {
        if viewModel.isStatusError { return ObsidianTheme.coral.opacity(0.5) }
        if viewModel.isTranslating { return ObsidianTheme.accentStart.opacity(0.6) }
        if viewModel.showCopiedToast { return ObsidianTheme.emerald.opacity(0.45) }
        return Color.white.opacity(0.09)
    }

    private var compactPlaceholder: String {
        if settings.targetLanguage == .smartAuto {
            return "输入任意语言：中文→美式英文，英/日/韩/俄/法等任意外语→中文..."
        } else {
            let tgt = settings.targetLanguage.shortLabel(customName: settings.customLanguageName)
            return "输入或粘贴任意语言文本，Enter 秒译为\(tgt)..."
        }
    }

    private var compactNodeBadge: String {
        if settings.provider == .magpieAuto {
            let host = settings.latestMagpieInfo.lanIP ?? "127.0.0.1"
            return "Magpie \(host):\(settings.latestMagpieInfo.port)"
        }
        return settings.activeModel
    }

    // MARK: - Compact History Content

    private var compactHistoryContent: some View {
        VStack(spacing: 0) {
            if viewModel.history.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    PromptENCapsuleMark(width: 96)
                    Text("暂无多语种互译记录")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                }
            } else {
                HStack {
                    Spacer()
                    Button("清空") { viewModel.clearHistory() }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.55))
                        .buttonStyle(.plain)
                        .panelControl()
                        .help("清空全部历史记录")
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.history) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(item.directionBadge) · \(item.mode)")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.45))
                                    Spacer()
                                    Button("复制") {
                                        viewModel.copyToClipboard(item.resultText)
                                    }
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(ObsidianTheme.emerald)
                                    .buttonStyle(.plain)
                                    .panelControl()

                                    Button("载入") {
                                        viewModel.sourceText = item.sourceText
                                        viewModel.translatedText = item.resultText
                                        viewModel.activeTab = .translator
                                    }
                                    .font(.system(size: 10.5))
                                    .foregroundColor(ObsidianTheme.accentStart)
                                    .buttonStyle(.plain)
                                    .panelControl()

                                    Button("删除") {
                                        viewModel.deleteHistoryItem(item.id)
                                    }
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.white.opacity(0.5))
                                    .buttonStyle(.plain)
                                    .panelControl()
                                    .help("删除这条记录")
                                }
                                Text(item.sourceText)
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.5))
                                    .lineLimit(1)
                                Text(item.resultText)
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.92))
                                    .lineLimit(2)
                            }
                            .padding(8)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    // MARK: - Compact Settings Content

    private var compactSettingsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    PromptENBadgeMark(size: 18)
                    Text("PromptEN")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.92))
                    Text("v\(PromptENVersion.current)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.35))
                    Spacer()
                }

                // 换肤
                VStack(alignment: .leading, spacing: 5) {
                    Text("皮肤")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.5))
                    HStack(spacing: 6) {
                        ForEach(AppSkin.allCases) { skin in
                            Button {
                                settings.skin = skin
                            } label: {
                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(LinearGradient(colors: [skin.bgTop, skin.bgBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(colors: skin.rimIdleColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                                    lineWidth: 1.6
                                                )
                                        )
                                        .overlay(
                                            Capsule()
                                                .fill(LinearGradient(colors: [skin.accentStart, skin.accentEnd], startPoint: .leading, endPoint: .trailing))
                                                .frame(width: 22, height: 7)
                                        )
                                        .frame(height: 30)
                                    Text(skin.title)
                                        .font(.system(size: 10, weight: settings.skin == skin ? .semibold : .regular))
                                        .foregroundColor(settings.skin == skin ? .white : .white.opacity(0.55))
                                }
                                .padding(4)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(settings.skin == skin ? Color.white.opacity(0.10) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .panelControl()
                        }
                    }
                }

                HStack(spacing: 4) {
                    ForEach(APIProvider.allCases) { p in
                        Button {
                            settings.provider = p
                        } label: {
                            Text(p.displayName)
                                .font(.system(size: 10.5, weight: settings.provider == p ? .semibold : .regular))
                                .foregroundColor(settings.provider == p ? .white : .white.opacity(0.6))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(settings.provider == p ? AnyShapeStyle(ObsidianTheme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.06)))
                                )
                        }
                        .buttonStyle(.plain)
                        .panelControl()
                    }
                }

                providerConfigSection

                HStack(spacing: 8) {
                    Button {
                        viewModel.testConnection()
                    } label: {
                        HStack(spacing: 4) {
                            if viewModel.isTestingConnection {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "bolt.fill").font(.system(size: 10))
                            }
                            Text(viewModel.isTestingConnection ? "测试中" : "测试连接")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(ObsidianTheme.accentStart.opacity(0.45))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .panelControl()

                    if !viewModel.testResultMessage.isEmpty {
                        Text(viewModel.testResultMessage)
                            .font(.system(size: 10.5))
                            .foregroundColor(viewModel.testResultSuccess ? ObsidianTheme.emerald : ObsidianTheme.coral)
                            .lineLimit(2)
                    }

                    Spacer()

                    Button("完成") {
                        viewModel.activeTab = .translator
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(ObsidianTheme.emerald)
                    .buttonStyle(.plain)
                    .panelControl()
                }

                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                VoiceAndReplaceSettingsSection(settings: settings)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                UpdateSettingsSection(settings: settings)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                VStack(alignment: .leading, spacing: 7) {
                    Text("快捷键（点击右侧下拉即可更换）")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.45))
                    shortcutPickerRow("展开 / 收起输入框", selection: $settings.hotkeyPreset) {
                        ForEach(HotkeyPreset.allCases) { hk in
                            Text(hk.label).tag(hk)
                        }
                    }
                    shortcutPickerRow("秒译 · 替换原文", selection: $settings.quickHotkey) {
                        ForEach(QuickHotkeyPreset.allCases) { hk in
                            Text(hk.label).tag(hk)
                        }
                    }
                    shortcutPickerRow("截图翻译（OCR）", selection: $settings.screenshotHotkey) {
                        ForEach(ScreenshotHotkeyPreset.allCases) { hk in
                            Text(hk.label).tag(hk)
                        }
                    }

                    Toggle("🦀 灵动岛顶栏 Claude Code 像素小螃蟹", isOn: $settings.showClaudeMascot)
                        .font(.system(size: 11.5))
                        .onChange(of: settings.showClaudeMascot) { _, _ in
                            viewModel.notifySizeChange()
                        }

                    Toggle("⚡ 停笔 0.7s 静默预推理（按回车秒出结果）", isOn: $settings.enableTypingPreFlight)
                        .font(.system(size: 11.5))

                    Toggle("⚡ 慢节点双路竞速对冲（防卡顿抖动）", isOn: $settings.enableHedgedRacing)
                        .font(.system(size: 11.5))

                    Toggle("粘贴进输入框 (⌘V) 立即自动互译", isOn: $settings.autoTranslateOnPaste)
                        .font(.system(size: 11.5))

                    Toggle("点「切回粘贴」后缩为迷你灵动岛（关闭则直接隐藏）", isOn: $settings.autoCollapseToCapsule)
                        .font(.system(size: 11.5))

                    Toggle("点击窗口外部失焦时自动彻底隐藏", isOn: $settings.autoHideOnBlur)
                        .font(.system(size: 11.5))

                    HStack {
                        Button("完全隐藏到顶部状态栏") {
                            onHideCompletely()
                        }
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.5))
                        .buttonStyle(.plain)
                        .panelControl()

                        Spacer()
                    }
                    .padding(.top, 2)
                }
            }
            .padding(11)
        }
    }

    @ViewBuilder
    private var providerConfigSection: some View {
        switch settings.provider {
        case .magpieAuto:
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Circle()
                        .fill(settings.latestMagpieInfo.isGatewayDetected ? ObsidianTheme.emerald : ObsidianTheme.amber)
                        .frame(width: 6, height: 6)
                    Text(settings.activeBaseURL)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        settings.refreshMagpieDiscovery()
                        APIClient.shared.prewarmConnection(settings: settings)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.6))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .panelControl()
                    .help("刷新当前局域网 IP 与端口")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                darkField(label: "模型 (自动识别本机免费/极速模型，也可手输任意免费模型)", text: $settings.magpieModel, placeholder: "auto/hy4flash-free")
                modelSuggestionStrip(target: $settings.magpieModel, list: settings.discoveredMagpieModels)

                DisclosureGroup("自定义端口/地址覆盖 (留空则全自动跟随)") {
                    VStack(spacing: 5) {
                        darkField(label: nil, text: $settings.magpieCustomPortOrURL, placeholder: "留空自动跟随；可填端口或 URL")
                        darkSecureField(text: $settings.magpieCustomAPIKey, placeholder: "留空自动读取本机 Magpie 密钥")
                    }
                    .padding(.top, 4)
                }
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.55))
            }
        case .openAICompatible:
            customProviderSection(
                url: $settings.openAIBaseURL,
                key: $settings.openAIAPIKey,
                model: $settings.openAIModel,
                urlHint: "https://api.openai.com/v1",
                models: APIProvider.openAICompatible.suggestedModels
            )
        case .gemini:
            customProviderSection(
                url: $settings.geminiBaseURL,
                key: $settings.geminiAPIKey,
                model: $settings.geminiModel,
                urlHint: "https://generativelanguage.googleapis.com",
                models: APIProvider.gemini.suggestedModels
            )
        case .anthropic:
            customProviderSection(
                url: $settings.anthropicBaseURL,
                key: $settings.anthropicAPIKey,
                model: $settings.anthropicModel,
                urlHint: "https://api.anthropic.com",
                models: APIProvider.anthropic.suggestedModels
            )
        }
    }

    private func customProviderSection(
        url: Binding<String>,
        key: Binding<String>,
        model: Binding<String>,
        urlHint: String,
        models: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            darkField(label: "Base URL", text: url, placeholder: urlHint)
            darkSecureField(text: key, placeholder: "API Key")
            darkField(label: "Model", text: model, placeholder: "模型名称")
            modelSuggestionStrip(target: model, list: models)
        }
    }

    private func darkField(label: String?, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let label = label {
                Text(label)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.5))
            }
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func darkSecureField(text: Binding<String>, placeholder: String) -> some View {
        SecureField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func modelSuggestionStrip(target: Binding<String>, list: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(list, id: \.self) { m in
                    Button {
                        target.wrappedValue = m
                    } label: {
                        Text(m)
                            .font(.system(size: 10))
                            .foregroundColor(target.wrappedValue == m ? .white : .white.opacity(0.55))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(target.wrappedValue == m ? ObsidianTheme.accentStart.opacity(0.45) : Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .panelControl()
                }
            }
        }
    }
}

/// Marks a dedicated drag area. The panel moves itself (`FloatingTranslatorPanel.sendEvent`),
/// so the grip only takes the press and keeps it from the views behind it.
final class DragGripNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }

    /// Start dragging on the very first click even when PromptEN is not the active app.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {}
}

struct WindowDragGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> DragGripNSView {
        DragGripNSView()
    }
    func updateNSView(_ nsView: DragGripNSView, context: Context) {}
}

// MARK: - Controls the panel never drags from

/// The frame of a SwiftUI control in the panel content coordinates (top-left origin).
struct PanelControlZone: Equatable {
    var rect: CGRect
    /// nil: a press here never moves the panel. Otherwise the press turns into a panel drag only
    /// after the pointer travels this far, so the island can still be dragged by its buttons.
    var dragThreshold: CGFloat?
}

struct PanelControlZonesKey: PreferenceKey {
    static let defaultValue: [PanelControlZone] = []
    static func reduce(value: inout [PanelControlZone], nextValue: () -> [PanelControlZone]) {
        value.append(contentsOf: nextValue())
    }
}

/// The latest control frames: written by SwiftUI, read by `FloatingTranslatorPanel.sendEvent`.
final class PanelControlZones: @unchecked Sendable {
    static let shared = PanelControlZones()
    private let lock = NSLock()
    private var zones: [PanelControlZone] = []

    var current: [PanelControlZone] {
        get { lock.lock(); defer { lock.unlock() }; return zones }
        set { lock.lock(); zones = newValue; lock.unlock() }
    }
}

extension View {
    /// Marks a SwiftUI control so a press on it is not taken for a panel drag. `dragAfter` lets a
    /// deliberate drag that starts on the control still move the panel.
    func panelControl(dragAfter threshold: CGFloat? = nil) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: PanelControlZonesKey.self,
                    value: [PanelControlZone(rect: proxy.frame(in: .global), dragThreshold: threshold)]
                )
            }
        )
    }
}

// MARK: - Update Settings (auto-update via GitHub Releases)

private struct UpdateSettingsSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: UpdateManager = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text("更新")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.8))
                Text("v\(PromptENVersion.current)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
                Spacer()
                Button(updater.buttonTitle) {
                    if updater.canInstall { updater.installAndRestart() } else { updater.check(manual: true) }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(updater.canInstall ? ObsidianTheme.emerald : .white.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(updater.canInstall ? ObsidianTheme.emerald.opacity(0.16) : Color.white.opacity(0.09)))
                .buttonStyle(.plain)
                .panelControl()
                .disabled(updater.isBusy)
                .opacity(updater.isBusy ? 0.55 : 1)
            }
            if let status = updater.statusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.system(size: 10.5))
                        .foregroundColor(updater.statusIsError ? ObsidianTheme.coral : .white.opacity(0.55))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if updater.statusIsError {
                        Button("打开发布页") { updater.openReleasesPage() }
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(ObsidianTheme.accentStart)
                            .buttonStyle(.plain)
                            .panelControl()
                    }
                }
            }
            Toggle("启动时自动检查更新（自动下载并提示重启安装）", isOn: $settings.autoCheckUpdates)
                .font(.system(size: 11.5))
        }
    }
}
