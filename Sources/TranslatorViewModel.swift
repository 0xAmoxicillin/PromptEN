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
        didSet { notifySizeChange() }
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
        didSet { notifySizeChange() }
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
    var onLayoutSizeChanged: ((NSSize) -> Void)?

    init() {
        loadHistory()
        if !AppSettings.shared.isConfigured {
            surfaceMode = .compactWindow
            activeTab = .settings
        } else {
            surfaceMode = .miniCapsule
            APIClient.shared.prewarmConnection(settings: AppSettings.shared)
        }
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

    var shouldShowResultDrawer: Bool {
        isTranslating || !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isStatusError
    }

    var hasCustomLanguageSelected: Bool {
        AppSettings.shared.sourceLanguage == .custom || AppSettings.shared.targetLanguage == .custom
    }

    var desiredPanelSize: NSSize {
        let topRunway: CGFloat = AppSettings.shared.showClaudeMascot ? 24 : 8
        let bottomGlowPad: CGFloat = 10
        let horizGlowPad: CGFloat = 20

        switch surfaceMode {
        case .miniCapsule:
            return NSSize(width: 218 + horizGlowPad, height: 38 + topRunway + bottomGlowPad)
        case .compactWindow:
            let customExtra: CGFloat = (activeTab == .translator && hasCustomLanguageSelected) ? 30 : 0
            let cardWidth: CGFloat = 392
            let cardHeight: CGFloat
            switch activeTab {
            case .translator:
                cardHeight = (shouldShowResultDrawer ? 264 : 136) + customExtra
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

        sourceText = clip
        translateInternal(text: clip, forcedPair: nil, keepInCapsule: surfaceMode == .miniCapsule)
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

    private func translateInternal(text: String, forcedPair: ResolvedLanguagePair?, keepInCapsule: Bool) {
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

        let streamCall: () async throws -> String = {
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
