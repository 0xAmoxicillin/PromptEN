import AppKit
import SwiftUI

enum UISurfaceMode: Equatable {
    case miniCapsule
    case compactWindow
}

enum CapsuleFlashState: Equatable {
    case idle
    case working(String)
    case success(String)
    case error(String)
    /// Voice input is listening; the payload is the live transcript tail.
    case listening(String)
}

/// Where a finished translation goes besides the panel.
enum TranslationDelivery {
    /// 1.0 behaviour: show it, copy it when configured.
    case standard
    /// 秒译 from the capsule / ⌘⇧R: replace the original in the app it was copied from.
    case replaceInPlace(original: String, app: NSRunningApplication?, copiedInside: Bool)
    /// Voice input: type it into the app that was in front when recording started.
    case insert(app: NSRunningApplication?)

    var isStandard: Bool {
        if case .standard = self { return true }
        return false
    }
}

/// Mirrors the partial output of a speculative typing pre-flight into the UI, so pressing Enter while
/// it is still streaming shows its tokens at once instead of a blank wait until the request finishes.
@MainActor
final class PreFlightStream {
    private(set) var latest = ""
    private var sink: ((String) -> Void)?

    func push(_ partial: String) {
        latest = partial
        sink?(partial)
    }

    func attach(_ newSink: @escaping (String) -> Void) {
        sink = newSink
        if !latest.isEmpty { newSink(latest) }
    }
}

@MainActor
final class TranslatorViewModel: ObservableObject {
    @Published var surfaceMode: UISurfaceMode = .miniCapsule {
        didSet {
            if surfaceMode == .miniCapsule, isPanelExpanded { isPanelExpanded = false }
            notifySizeChange()
        }
    }
    @Published var sourceText: String = "" {
        didSet {
            if sourceText != oldValue {
                scheduleTypingPreFlight()
            }
        }
    }
    @Published var translatedText: String = "" {
        didSet {
            if oldValue.isEmpty != translatedText.isEmpty {
                notifySizeChange()
            }
        }
    }
    @Published var isTranslating: Bool = false {
        didSet {
            if oldValue != isTranslating {
                notifySizeChange()
            }
        }
    }
    @Published var statusMessage: String = ""
    @Published var isStatusError: Bool = false
    @Published var showCopiedToast: Bool = false
    @Published var capsuleState: CapsuleFlashState = .idle
    @Published var activeTab: ActiveTab = .translator {
        didSet {
            if activeTab != .translator, isPanelExpanded { isPanelExpanded = false }
            notifySizeChange()
        }
    }
    /// 放大结果框: the expanded window is wider and gives the result most of the extra height.
    @Published var isPanelExpanded: Bool = false {
        didSet {
            if oldValue != isPanelExpanded { notifySizeChange() }
        }
    }
    @Published var history: [TranslationHistoryItem] = []
    @Published var lastResolvedPair: ResolvedLanguagePair = ResolvedLanguagePair(
        detectedSource: .zhHans,
        target: .enUS,
        customLanguageName: ""
    )

    // Settings connection test state
    @Published var isTestingConnection: Bool = false
    @Published var testResultMessage: String = ""
    @Published var testResultSuccess: Bool = false
    /// Voice input (语音输入) state, shown by the capsule and the panel.
    @Published private(set) var isVoiceActive = false
    @Published private(set) var voiceIntoPanel = false
    @Published var voiceLevel: Float = 0

    enum ActiveTab {
        case translator
        case history
        case settings
    }

    private var currentTask: Task<Void, Never>?
    private var capsuleResetTask: Task<Void, Never>?
    private var toastResetTask: Task<Void, Never>?
    private var preFlightDebounceTask: Task<Void, Never>?
    private var activePreFlight: (signature: String, task: Task<String, Error>, stream: PreFlightStream)?
    /// Bumped by every new request, stop and clear. Callbacks of an older request compare against it and
    /// never touch the UI, so a superseded request can no longer flash 已取消 / 请求失败 over a newer one.
    private var translationGeneration = 0
    /// Signature of the request that is streaming right now; pressing Enter again for it is a no-op.
    private var inFlightSignature: String?
    private var lastOwnClipboardString: String?

    private static let historyDefaultsKey = "translationHistoryV1"

    var onRequestReturnToPreviousApp: (() -> Void)?
    var onRequestHideCompletely: (() -> Void)?
    var onRequestExpandAndFocus: (() -> Void)?
    var onRequestScreenshot: (() -> Void)?
    var onLayoutSizeChanged: ((NSSize) -> Void)?
    var onVoiceSessionEnded: (() -> Void)?

    let voice = VoiceInputEngine()
    private var voiceTargetApp: NSRunningApplication?
    private var voicePressStartedAt: Date?

    init() {
        loadHistory()
        if !AppSettings.shared.isConfigured {
            surfaceMode = .compactWindow
            activeTab = .settings
        } else {
            surfaceMode = .miniCapsule
            APIClient.shared.prewarmConnection(settings: AppSettings.shared)
            showFirstRunProviderHintIfNeeded()
        }
    }

    /// First launch on a Mac without a Magpie gateway: open the settings with a hint instead of
    /// letting the first translation fail against the default provider. Shown once.
    private func showFirstRunProviderHintIfNeeded() {
        let key = "firstRunProviderHintV1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let settings = AppSettings.shared
        guard settings.provider == APIProvider(rawValue: "magpie_auto"),
              settings.magpieCustomPortOrURL.trimmingCharacters(in: .whitespaces).isEmpty,
              !MagpieDiscovery.resolve().isGatewayDetected else { return }
        surfaceMode = .compactWindow
        activeTab = .settings
        statusMessage = "未检测到本机 Magpie：请选择服务商（OpenAI 兼容 / Gemini / Claude）并填入 API Key"
    }

    // MARK: - History Persistence

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: Self.historyDefaultsKey),
              let items = try? JSONDecoder().decode([TranslationHistoryItem].self, from: data) else { return }
        history = items
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyDefaultsKey)
        }
    }

    /// Removes one entry from the history tab and persists the change.
    func deleteHistoryItem(_ id: UUID) {
        let before = history.count
        history.removeAll { $0.id == id }
        if history.count != before { saveHistory() }
    }

    /// Clears the whole history tab.
    func clearHistory() {
        guard !history.isEmpty else { return }
        history.removeAll()
        saveHistory()
    }

    var shouldShowResultDrawer: Bool {
        isTranslating || !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isStatusError
    }

    var hasCustomLanguageSelected: Bool {
        AppSettings.shared.sourceLanguage == .custom || AppSettings.shared.targetLanguage == .custom
    }

    /// True only while the enlarged translator result view is actually on screen.
    var isPanelExpandedActive: Bool {
        isPanelExpanded && surfaceMode == .compactWindow && activeTab == .translator && shouldShowResultDrawer
    }

    var panelCardWidth: CGFloat { isPanelExpandedActive ? 760 : 420 }
    var panelSourceHeight: CGFloat { isPanelExpandedActive ? 112 : 98 }
    var panelResultHeight: CGFloat { isPanelExpandedActive ? 380 : 86 }

    func togglePanelExpanded() {
        guard activeTab == .translator, shouldShowResultDrawer else { return }
        isPanelExpanded.toggle()
    }

    var desiredPanelSize: NSSize {
        let topRunway: CGFloat = AppSettings.shared.showClaudeMascot ? 24 : 8
        let bottomGlowPad: CGFloat = 10
        let horizGlowPad: CGFloat = 20

        switch surfaceMode {
        case .miniCapsule:
            return NSSize(width: CapsuleMetrics.width + horizGlowPad, height: 38 + topRunway + bottomGlowPad)
        case .compactWindow:
            let customExtra: CGFloat = (activeTab == .translator && hasCustomLanguageSelected) ? 30 : 0
            let cardWidth = panelCardWidth
            let cardHeight: CGFloat
            switch activeTab {
            case .translator:
                // 136 = header + source input at its normal 98 pt; the drawer adds its divider,
                // TextEditor top padding, result height and 37 pt footer.
                let base = 136 + (panelSourceHeight - 98) + customExtra
                cardHeight = base + (shouldShowResultDrawer ? panelResultHeight + 42 : 0)
            case .history:
                cardHeight = 316
            case .settings:
                cardHeight = 418
            }
            return NSSize(width: cardWidth + horizGlowPad, height: cardHeight + topRunway + bottomGlowPad)
        }
    }

    func notifySizeChange() {
        onLayoutSizeChanged?(desiredPanelSize)
    }

    var liveResolvedPair: ResolvedLanguagePair {
        let settings = AppSettings.shared
        return settings.resolvePair(for: sourceText)
    }

    func expandToInput() {
        activeTab = .translator
        surfaceMode = .compactWindow
        APIClient.shared.prewarmConnection(settings: AppSettings.shared)
        onRequestExpandAndFocus?()
    }

    /// 截图翻译 entry: the app hides the panel, captures a screen region and OCRs it.
    func requestScreenshotTranslation() {
        onRequestScreenshot?()
    }

    /// Called after OCR: the recognised text becomes the input and is translated right away.
    func handleScreenshotText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        activeTab = .translator
        surfaceMode = .compactWindow
        sourceText = trimmed
        translatedText = ""
        isStatusError = false
        onRequestExpandAndFocus?()
        translateNow()
    }

    func collapseToCapsule() {
        surfaceMode = .miniCapsule
    }

    private func makeSignature(text: String, pair: ResolvedLanguagePair, settings: AppSettings) -> String {
        return "\(settings.provider.rawValue)|\(settings.activeModel)|\(pair.cacheSignature)|\(settings.mode.rawValue)|\(settings.targetAgent.rawValue)|\(text)"
    }

    private func scheduleTypingPreFlight() {
        preFlightDebounceTask?.cancel()
        let settings = AppSettings.shared
        guard settings.enableTypingPreFlight,
              surfaceMode == .compactWindow,
              activeTab == .translator,
              settings.isConfigured else { return }

        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4, trimmed.count <= 400 else { return }

        let pair = settings.resolvePair(for: trimmed)
        let sig = makeSignature(text: trimmed, pair: pair, settings: settings)
        if activePreFlight?.signature == sig { return }

        preFlightDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard !Task.isCancelled, !self.isTranslating else { return }
            let latest = self.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard latest == trimmed else { return }

            self.activePreFlight?.task.cancel()
            let stream = PreFlightStream()
            let bgTask = Task<String, Error> {
                try await APIClient.shared.streamTranslate(
                    sourceText: trimmed,
                    pair: pair,
                    settings: settings,
                    onThinking: nil,
                    onChunk: { partial in
                        Task { @MainActor in stream.push(partial) }
                    }
                )
            }
            self.activePreFlight = (sig, bgTask, stream)
        }
    }

    // MARK: - Zero-Popup Silent Clipboard Translate (Mini Capsule & Cmd+Shift+R)

    func silentTranslateClipboard() {
        guard let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            flashCapsule(.error("剪贴板为空"), duration: 2.0)
            return
        }

        let keepInCapsule = surfaceMode == .miniCapsule
        var text = clip
        var delivery: TranslationDelivery = .standard
        // From the capsule (or ⌘⇧R): translate, then replace the original where it was copied.
        if keepInCapsule && clip != lastOwnClipboardString {
            let app = FrontmostAppTracker.shared.currentApp
            let copiedInside = FrontmostAppTracker.shared.clipboardWasCopied(inside: app)
            let bundleID = app?.bundleIdentifier
            let isEditor = ReplaceLogic.isCodeEditor(bundleID: bundleID, bundleURL: app?.bundleURL)
            if copiedInside && (ReplaceLogic.isTerminal(bundleID: bundleID) || isEditor) {
                let cleaned = ReplaceLogic.cleanTerminalSelection(clip)
                if !cleaned.isEmpty { text = cleaned }
            }
            delivery = .replaceInPlace(original: clip, app: app, copiedInside: copiedInside)
            DebugLog.log("quick app=\(bundleID ?? "-") copiedInside=\(copiedInside) chars=\(clip.count)")
        }

        sourceText = text
        translateInternal(text: text, forcedPair: nil, keepInCapsule: keepInCapsule, delivery: delivery)
    }

    // MARK: - Standard Translate

    func translateNow(forcedPair: ResolvedLanguagePair? = nil) {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "请先输入或粘贴任意语言文本"
            isStatusError = true
            notifySizeChange()
            return
        }
        translateInternal(text: trimmed, forcedPair: forcedPair, keepInCapsule: false)
    }

    private func translateInternal(
        text: String,
        forcedPair: ResolvedLanguagePair?,
        keepInCapsule: Bool,
        delivery: TranslationDelivery = .standard,
        spoken: Bool = false
    ) {
        let settings = AppSettings.shared
        guard settings.isConfigured else {
            surfaceMode = .compactWindow
            activeTab = .settings
            statusMessage = "请先配置 API Key"
            isStatusError = true
            onRequestExpandAndFocus?()
            return
        }

        let pair = forcedPair ?? settings.resolvePair(for: text)
        lastResolvedPair = pair
        let reqSig = makeSignature(text: text, pair: pair, settings: settings)

        // Enter / click again while this very request is still streaming: let it finish.
        // (Before, that cancelled the in-flight request and the UI flashed 已取消.)
        if isTranslating, inFlightSignature == reqSig {
            return
        }
        translationGeneration &+= 1
        let generation = translationGeneration
        inFlightSignature = reqSig

        preFlightDebounceTask?.cancel()
        currentTask?.cancel()
        capsuleResetTask?.cancel()
        isTranslating = true
        isStatusError = false
        showCopiedToast = false
        translatedText = ""
        statusMessage = "⚡ \(pair.badge) 转换中..."
        capsuleState = .working("\(pair.badge)...")

        let startTime = Date()
        let reusablePreFlight = (activePreFlight?.signature == reqSig) ? activePreFlight : nil
        if reusablePreFlight == nil {
            activePreFlight?.task.cancel()
            activePreFlight = nil
        }

        let rawStreamCall: () async throws -> String = {
            try await APIClient.shared.streamTranslate(
                sourceText: text,
                pair: pair,
                settings: settings,
                onThinking: {
                    Task { @MainActor in
                        if generation == self.translationGeneration && self.translatedText.isEmpty && self.isTranslating {
                            self.statusMessage = "⚡ 极速推理 (\(pair.badge))..."
                            self.capsuleState = .working("推理中...")
                        }
                    }
                }
            ) { partial in
                Task { @MainActor in
                    guard generation == self.translationGeneration, self.isTranslating else { return }
                    self.statusMessage = "⚡ 输出\(pair.targetNoun)..."
                    self.capsuleState = .working("输出中...")
                    self.translatedText = partial
                }
            }
        }

        let streamCall: () async throws -> String = {
            try await TranslationContext.$spokenInput.withValue(spoken) {
                try await rawStreamCall()
            }
        }

        currentTask = Task {
            do {
                var finalResult: String
                if let pre = reusablePreFlight {
                    // Mirror the speculative stream into the UI so tokens it already produced show at once.
                    pre.stream.attach { partial in
                        guard generation == self.translationGeneration, self.isTranslating else { return }
                        self.showStreamingPartial(partial, pair: pair)
                    }
                    do {
                        finalResult = try await pre.task.value
                        if self.activePreFlight?.signature == reqSig { self.activePreFlight = nil }
                    } catch {
                        // Speculative preflight failed or was cancelled: drop it (never cache a failed task)
                        // and, unless this request itself was cancelled, retry once on the normal path.
                        if self.activePreFlight?.signature == reqSig { self.activePreFlight = nil }
                        try Task.checkCancellation()
                        finalResult = try await streamCall()
                    }
                } else {
                    finalResult = try await streamCall()
                }

                try Task.checkCancellation()
                guard generation == self.translationGeneration else { return }
                self.inFlightSignature = nil
                self.translatedText = finalResult
                self.isTranslating = false

                let elapsed = String(format: "%.1fs", Date().timeIntervalSince(startTime))
                let item = TranslationHistoryItem(
                    sourceText: text,
                    resultText: finalResult,
                    pair: pair,
                    mode: settings.mode,
                    agent: settings.targetAgent
                )
                self.history.insert(item, at: 0)
                if self.history.count > 15 {
                    self.history.removeLast(self.history.count - 15)
                }
                self.saveHistory()

                if !delivery.isStandard {
                    self.deliver(finalResult, pair: pair, via: delivery)
                    return
                }

                if settings.autoCopyResult || keepInCapsule {
                    self.copyToClipboard(finalResult)
                    self.statusMessage = "✓ 已复制\(pair.targetNoun) · \(elapsed)"
                    self.flashCopiedToast(duration: 2.8)
                    self.flashCapsule(.success("✓ 已复制\(pair.targetNoun)"), duration: 2.8)
                } else {
                    self.statusMessage = "\(pair.badge) · \(elapsed)"
                    self.flashCapsule(.success("✓ 转换完成"), duration: 2.2)
                }
            } catch {
                // A newer request (or stop / clear) already owns the UI: stay silent.
                guard generation == self.translationGeneration else { return }
                self.inFlightSignature = nil
                self.isTranslating = false
                if error is CancellationError || (error as? URLError)?.code == .cancelled {
                    self.statusMessage = "已取消"
                    self.capsuleState = .idle
                } else {
                    self.isStatusError = true
                    self.statusMessage = error.localizedDescription
                    self.flashCapsule(.error("请求失败"), duration: 2.6)
                    self.notifySizeChange()
                }
            }
        }
    }

    private func showStreamingPartial(_ partial: String, pair: ResolvedLanguagePair) {
        statusMessage = "⚡ 输出\(pair.targetNoun)..."
        capsuleState = .working("输出中...")
        translatedText = partial
    }

    private func flashCapsule(_ state: CapsuleFlashState, duration: Double) {
        capsuleResetTask?.cancel()
        capsuleState = state
        capsuleResetTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if !self.isTranslating {
                self.capsuleState = .idle
            }
        }
    }

    /// Brief green "copied" mood that automatically returns to idle.
    private func flashCopiedToast(duration: Double = 1.8) {
        showCopiedToast = true
        toastResetTask?.cancel()
        toastResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.showCopiedToast = false
        }
    }

    /// Swaps Source <-> Target across ALL 22+ languages (and reverse-translates existing output!)
    func swapDirectionAndContent() {
        let settings = AppSettings.shared
        let currentOut = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !currentOut.isEmpty {
            // Reverse the exact last resolved language pair (e.g. Russian -> Chinese becomes Chinese -> Russian!)
            let reversePair = ResolvedLanguagePair(
                detectedSource: lastResolvedPair.target,
                target: lastResolvedPair.detectedSource,
                customLanguageName: settings.customLanguageName
            )
            if settings.targetLanguage != .smartAuto {
                settings.sourceLanguage = reversePair.detectedSource
                settings.targetLanguage = reversePair.target
            }
            sourceText = currentOut
            translatedText = ""
            translateNow(forcedPair: reversePair)
        } else {
            // Swap dropdown selections cleanly
            if settings.sourceLanguage == .auto && settings.targetLanguage == .smartAuto {
                settings.sourceLanguage = .enUS
                settings.targetLanguage = .zhHans
            } else if settings.sourceLanguage == .auto {
                let prevTarget = settings.targetLanguage
                settings.sourceLanguage = prevTarget
                settings.targetLanguage = (prevTarget == .zhHans || prevTarget == .zhHant) ? .enUS : .zhHans
            } else if settings.targetLanguage == .smartAuto {
                let prevSrc = settings.sourceLanguage
                settings.sourceLanguage = .auto
                settings.targetLanguage = prevSrc
            } else {
                let tmp = settings.sourceLanguage
                settings.sourceLanguage = settings.targetLanguage
                settings.targetLanguage = tmp
            }

            let trimmedIn = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedIn.isEmpty {
                translateNow()
            }
        }
    }

    func stopTranslation() {
        translationGeneration &+= 1
        inFlightSignature = nil
        currentTask?.cancel()
        currentTask = nil
        activePreFlight?.task.cancel()
        activePreFlight = nil
        isTranslating = false
        statusMessage = "已停止"
        capsuleState = .idle
    }

    func pasteFromClipboardAndTranslate() {
        guard let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            statusMessage = "剪贴板为空"
            isStatusError = true
            notifySizeChange()
            return
        }
        activeTab = .translator
        sourceText = clip
        translateNow()
    }

    func maybeGrabClipboardOnHotkey() {
        guard AppSettings.shared.autoGrabClipboardOnHotkey else { return }
        guard let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else { return }
        if clip == lastOwnClipboardString { return }
        if clip != sourceText {
            activeTab = .translator
            sourceText = clip
            translateNow()
        }
    }

    func copyToClipboard(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        lastOwnClipboardString = trimmed
        FrontmostAppTracker.shared.noteOwnWrite()
        flashCopiedToast()
    }

    func copyAndReturnToApp() {
        let trimmed = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        copyToClipboard(trimmed)
        statusMessage = "✓ 已复制\(lastResolvedPair.targetNoun)"
        if AppSettings.shared.autoCollapseToCapsule {
            collapseToCapsule()
            onRequestReturnToPreviousApp?()
        } else {
            onRequestHideCompletely?()
        }
        // The original was typed in PromptEN, so nothing needs deleting: paste straight back.
        if AppSettings.shared.autoPasteOnReturn {
            let target = FrontmostAppTracker.shared.currentApp
            let noun = lastResolvedPair.targetNoun
            Task { @MainActor in
                if await TextInjector.deliver(trimmed, to: target, restoreClipboard: false) {
                    self.flashCapsule(.success("✓ 已粘贴\(noun)"), duration: 2.2)
                } else {
                    TextInjector.requestTrustOnce()
                }
            }
        }
    }

    // MARK: - Delivery (替换原文 / 语音直输)

    private func deliver(_ result: String, pair: ResolvedLanguagePair, via delivery: TranslationDelivery) {
        let settings = AppSettings.shared
        let noun = pair.targetNoun
        switch delivery {
        case .standard:
            return
        case .replaceInPlace(let original, let app, let copiedInside):
            // The translation stays on the clipboard either way (the 1.0 behaviour).
            copyToClipboard(result)
            // Never delete anything when the copied text already is in the target language: it is
            // not the original being translated (e.g. an English reply copied from the terminal).
            let alreadyTarget = LanguageDetector.detectLanguage(of: original) == pair.target
            let wantsReplace = settings.replaceOriginalOnQuickTranslate && !pair.isToChinese && !alreadyTarget
            let plan: ReplacePlan = wantsReplace
                ? TextInjector.planReplace(original: original, app: app, copiedInside: copiedInside)
                : .copyOnly
            DebugLog.log("deliver pair=\(pair.badge) alreadyTarget=\(alreadyTarget) plan=\(plan) trusted=\(TextInjector.isTrusted)")

            switch plan {
            case .copyOnly:
                if wantsReplace { TextInjector.requestTrustOnce() }
                statusMessage = "✓ 已复制\(noun)"
                flashCapsule(.success("✓ 已复制\(noun)"), duration: 2.8)
            case .deleteThenPaste(let count):
                runDelivery(result, to: app, deleteCount: count, restoreClipboard: false, done: "✓ 已替换为\(noun)", fallback: "✓ 已复制\(noun)")
            case .pasteOverSelection:
                runDelivery(result, to: app, deleteCount: 0, restoreClipboard: false, done: "✓ 已替换为\(noun)", fallback: "✓ 已复制\(noun)")
            case .pasteAtCaret:
                runDelivery(result, to: app, deleteCount: 0, restoreClipboard: false, done: "✓ 已粘贴\(noun)", fallback: "✓ 已复制\(noun)")
            }
        case .insert(let captured):
            // Re-resolve at delivery time: the user may have moved to another app while the
            // dictation was still being transcribed or translated.
            let target = FrontmostAppTracker.shared.liveExternalApp() ?? captured
            runDelivery(result, to: target, deleteCount: 0, restoreClipboard: false, done: "✓ 已输入\(noun)", fallback: "已复制 · ⌘V 粘贴")
        }
    }

    /// Types `text` into `app`. Without Accessibility permission it leaves the text on the clipboard.
    private func runDelivery(_ text: String, to app: NSRunningApplication?, deleteCount: Int, restoreClipboard: Bool, done: String, fallback: String) {
        capsuleState = .working(deleteCount > 0 ? "替换中..." : "输入中...")
        Task { @MainActor in
            let ok = await TextInjector.deliver(text, to: app, deleteCount: deleteCount, restoreClipboard: restoreClipboard)
            DebugLog.log("runDelivery ok=\(ok) app=\(app?.bundleIdentifier ?? "-") delete=\(deleteCount) restore=\(restoreClipboard)")
            if ok {
                // The pasted text stays on the clipboard: remember it as ours so 秒译 does not
                // mistake it for something the user just copied.
                self.lastOwnClipboardString = text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.statusMessage = done
                self.flashCapsule(.success(done), duration: 2.6)
            } else {
                self.copyToClipboard(text)
                TextInjector.requestTrustOnce()
                self.statusMessage = TextInjector.isTrusted ? fallback : "\(fallback)（授权「辅助功能」后可自动输入）"
                self.flashCapsule(.success(fallback), duration: 3.0)
            }
        }
    }

    // MARK: - Voice input (语音输入)

    /// Capsule label tap: finishes a running voice session, otherwise it is 秒译.
    func capsulePrimaryTapped() {
        if voice.isActive {
            finishVoice()
        } else {
            silentTranslateClipboard()
        }
    }

    /// Mic key / menu: tap to start (stops by itself after a pause), tap again to finish now.
    func toggleVoice(intoPanel: Bool) {
        if voice.isActive {
            finishVoice()
        } else {
            startVoice(intoPanel: intoPanel, handsFree: true)
        }
    }

    func voiceHotkeyPressed(intoPanel: Bool) {
        if voice.isActive {
            voicePressStartedAt = nil
            finishVoice()
            return
        }
        voicePressStartedAt = Date()
        startVoice(intoPanel: intoPanel, handsFree: false)
    }

    /// Held >= 0.45 s: push-to-talk, so the release finishes. A short tap switches to hands-free.
    func voiceHotkeyReleased() {
        guard let pressedAt = voicePressStartedAt else { return }
        voicePressStartedAt = nil
        guard voice.isActive else { return }
        if Date().timeIntervalSince(pressedAt) >= 0.45 {
            finishVoice()
        } else {
            voice.setAutoStopOnSilence(true)
        }
    }

    /// Right ⌥ turned out to be part of a shortcut: drop the session that press started, silently.
    func cancelVoiceFromSpoiledPress() {
        guard voicePressStartedAt != nil, voice.isActive else { return }
        voice.cancel()
        endVoiceSession()
    }

    func finishVoice() {
        guard voice.isActive else { return }
        capsuleState = .working("识别中...")
        voice.stop()
    }

    func cancelVoice() {
        guard voice.isActive else { return }
        voice.cancel()
        endVoiceSession()
        flashCapsule(.error("已取消语音"), duration: 1.4)
    }

    private func startVoice(intoPanel: Bool, handsFree: Bool) {
        let settings = AppSettings.shared
        DebugLog.log("startVoice intoPanel=\(intoPanel) handsFree=\(handsFree) configured=\(settings.isConfigured)")
        if !intoPanel && settings.voiceTranslateBeforeInsert && !settings.isConfigured {
            surfaceMode = .compactWindow
            activeTab = .settings
            statusMessage = "请先配置 API Key"
            isStatusError = true
            onRequestExpandAndFocus?()
            return
        }
        capsuleResetTask?.cancel()
        voiceIntoPanel = intoPanel
        voiceTargetApp = intoPanel ? nil : FrontmostAppTracker.shared.liveExternalApp()
        isVoiceActive = true
        capsuleState = .listening("正在听…")
        if intoPanel {
            statusMessage = "🎙 正在听…说完再点一次麦克风"
            isStatusError = false
        }
        voice.onPartial = { [weak self] text in
            guard let self else { return }
            self.capsuleState = .listening(TranslatorViewModel.transcriptTail(text))
            if self.voiceIntoPanel { self.sourceText = text }
        }
        voice.onLevel = { [weak self] level in
            self?.voiceLevel = level
        }
        voice.start(locale: settings.voiceLocale, autoStopOnSilence: handsFree) { [weak self] result in
            self?.voiceFinished(result)
        }
    }

    private func voiceFinished(_ result: Result<String, VoiceInputError>) {
        let intoPanel = voiceIntoPanel
        let app = voiceTargetApp
        endVoiceSession()
        switch result {
        case .failure(let error):
            if intoPanel {
                statusMessage = error.detail
                isStatusError = true
                notifySizeChange()
            }
            flashCapsule(.error(error.short), duration: 2.8)
            if let url = error.settingsURL { NSWorkspace.shared.open(url) }
        case .success(let text):
            if intoPanel {
                sourceText = text
                translateInternal(text: text, forcedPair: nil, keepInCapsule: false, spoken: true)
            } else if AppSettings.shared.voiceTranslateBeforeInsert {
                sourceText = text
                translateInternal(text: text, forcedPair: nil, keepInCapsule: true, delivery: .insert(app: app), spoken: true)
            } else {
                let target = FrontmostAppTracker.shared.liveExternalApp() ?? app
                runDelivery(text, to: target, deleteCount: 0, restoreClipboard: false, done: "✓ 已输入原话", fallback: "已复制 · ⌘V 粘贴")
            }
        }
    }

    private func endVoiceSession() {
        isVoiceActive = false
        voiceIntoPanel = false
        voiceTargetApp = nil
        voicePressStartedAt = nil
        voiceLevel = 0
        if case .listening = capsuleState { capsuleState = .idle }
        onVoiceSessionEnded?()
    }

    private static func transcriptTail(_ text: String, limit: Int = 11) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count <= limit ? trimmed : "…" + String(trimmed.suffix(limit))
    }

    func clearAll() {
        translationGeneration &+= 1
        inFlightSignature = nil
        currentTask?.cancel()
        activePreFlight?.task.cancel()
        activePreFlight = nil
        toastResetTask?.cancel()
        toastResetTask = nil
        isTranslating = false
        isPanelExpanded = false
        sourceText = ""
        translatedText = ""
        statusMessage = ""
        isStatusError = false
        showCopiedToast = false
        capsuleState = .idle
        notifySizeChange()
    }

    func testConnection() {
        let settings = AppSettings.shared
        guard settings.isConfigured else {
            testResultSuccess = false
            testResultMessage = "请先填写 API Key"
            return
        }

        isTestingConnection = true
        testResultMessage = "测试中..."
        testResultSuccess = false
        let start = Date()

        Task {
            do {
                let sample = "先别改代码，检查鉴权中间件是否存在越权漏洞。"
                let pair = ResolvedLanguagePair(detectedSource: .zhHans, target: .enUS, customLanguageName: "")
                let output = try await APIClient.shared.streamTranslate(
                    sourceText: sample,
                    pair: pair,
                    settings: settings,
                    bypassCache: true
                ) { _ in }
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                self.isTestingConnection = false
                self.testResultSuccess = true
                self.testResultMessage = "✓ 连通 (\(ms)ms)：\(output)"
            } catch {
                self.isTestingConnection = false
                self.testResultSuccess = false
                self.testResultMessage = error.localizedDescription
            }
        }
    }
}
