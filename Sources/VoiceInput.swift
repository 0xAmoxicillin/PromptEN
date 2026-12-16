import AVFoundation
import AppKit
import Speech

// MARK: - 语音输入：说话 -> 文字（装了离线语言包时全程本机识别）

/// Marks a translation whose source came from speech, so the prompt also drops spoken filler words.
/// Task-local: it follows the request into the API client and its hedged child tasks.
enum TranslationContext {
    @TaskLocal static var spokenInput = false
}

enum VoiceLocaleOption: String, CaseIterable, Identifiable {
    case mandarin = "zh-CN"
    case cantonese = "yue-CN"
    case taiwanMandarin = "zh-TW"
    case english = "en-US"
    case japanese = "ja-JP"
    case korean = "ko-KR"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mandarin: return "普通话"
        case .cantonese: return "粤语"
        case .taiwanMandarin: return "台湾国语"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        }
    }
}

enum VoiceInputError: Error, Equatable {
    case micDenied
    case speechDenied
    case dictationOff
    case noMicrophone
    case recognizerUnavailable
    case nothingHeard
    case engineFailed(String)

    /// Short enough for the capsule.
    var short: String {
        switch self {
        case .micDenied: return "麦克风未授权"
        case .speechDenied: return "语音识别未授权"
        case .dictationOff: return "请打开系统听写"
        case .noMicrophone: return "没有可用麦克风"
        case .recognizerUnavailable: return "识别暂不可用"
        case .nothingHeard: return "没听清，再说一次"
        case .engineFailed: return "录音启动失败"
        }
    }

    var detail: String {
        switch self {
        case .micDenied: return "请在 系统设置 › 隐私与安全性 › 麦克风 中允许 PromptEN。"
        case .speechDenied: return "请在 系统设置 › 隐私与安全性 › 语音识别 中允许 PromptEN。"
        case .dictationOff: return "系统听写已关闭：请在 系统设置 › 键盘 › 听写 中打开（中文离线包会自动下载）。"
        case .noMicrophone: return "没有检测到麦克风，请连接耳机或外接麦克风。"
        case .recognizerUnavailable: return "当前语言的语音识别暂不可用：检查网络，或在 系统设置 › 键盘 › 听写 中下载该语言。"
        case .nothingHeard: return "没有识别到语音，靠近麦克风再说一次。"
        case .engineFailed(let why): return "录音启动失败：\(why)"
        }
    }

    var settingsURL: URL? {
        switch self {
        case .micDenied: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .speechDenied: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        case .dictationOff: return URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
        default: return nil
        }
    }
}

/// RMS of the microphone signal mapped to 0...1. Runs on the audio thread, every third buffer.
private final class LevelMeter: @unchecked Sendable {
    private var tick = 0
    private let sink: @Sendable (Float) -> Void

    init(sink: @escaping @Sendable (Float) -> Void) {
        self.sink = sink
    }

    func consume(_ buffer: AVAudioPCMBuffer) {
        tick &+= 1
        guard tick % 3 == 0, let samples = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = (sum / Float(count)).squareRoot()
        let db = 20 * log10(max(rms, 0.000_01))
        sink(max(0, min(1, (db + 52) / 40)))
    }
}

/// One dictation session at a time: microphone -> SFSpeechRecognizer -> partial / final text.
/// Tap mode stops by itself after a pause; hold mode (push-to-talk) stops when `stop()` is called.
@MainActor
final class VoiceInputEngine {
    enum Phase: Equatable { case idle, starting, listening, finishing }

    private(set) var phase: Phase = .idle
    var isActive: Bool { phase != .idle }
    private(set) var transcript = ""

    var onPartial: ((String) -> Void)?
    var onLevel: ((Float) -> Void)?

    private var completion: ((Result<String, VoiceInputError>) -> Void)?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var engine: AVAudioEngine?
    private var watchdog: Task<Void, Never>?
    private var finishDeadline: Task<Void, Never>?
    private var autoStopOnSilence = false
    private var startedAt = Date()
    private var lastChangeAt = Date()
    private var session = 0
    /// Debug hook: PROMPTEN_FAKE_TRANSCRIPT plays a transcript as live results, no microphone.
    private var simulated = false

    /// Biases recognition towards the English terms people drop into Chinese prompts.
    static let vocabulary = [
        "Claude Code", "Claude", "Codex", "Gemini", "Cursor", "PromptEN", "API", "SDK", "CLI", "MCP",
        "bug", "debug", "commit", "push", "pull request", "PR", "merge", "rebase", "branch", "Git", "GitHub",
        "README", "JSON", "YAML", "SQL", "Python", "TypeScript", "JavaScript", "Swift", "React", "Vue",
        "Node", "Docker", "Kubernetes", "token", "prompt", "agent", "endpoint", "deploy", "refactor", "test"
    ]

    func start(
        locale: VoiceLocaleOption,
        autoStopOnSilence: Bool,
        completion: @escaping (Result<String, VoiceInputError>) -> Void
    ) {
        guard phase == .idle else { return }
        session &+= 1
        let id = session
        phase = .starting
        transcript = ""
        self.autoStopOnSilence = autoStopOnSilence
        self.completion = completion
        DebugLog.log("voice start handsFree=\(autoStopOnSilence) locale=\(locale.rawValue)")
        if let fake = ProcessInfo.processInfo.environment["PROMPTEN_FAKE_TRANSCRIPT"], !fake.isEmpty {
            simulate(fake, session: id)
            return
        }
        Task { @MainActor in
            if let denied = await Self.ensurePermissions() {
                self.fail(denied, session: id)
                return
            }
            guard id == self.session, self.phase == .starting else { return }
            do {
                try self.begin(locale: locale, session: id)
            } catch let error as VoiceInputError {
                self.fail(error, session: id)
            } catch {
                self.fail(.engineFailed(error.localizedDescription), session: id)
            }
        }
    }

    func setAutoStopOnSilence(_ on: Bool) {
        autoStopOnSilence = on
        lastChangeAt = Date()
    }

    /// Ends capture and delivers what was recognised (waits up to 1.6 s for the final result).
    func stop() {
        switch phase {
        case .idle, .finishing:
            return
        case .starting:
            fail(.nothingHeard, session: session)
        case .listening:
            phase = .finishing
            if simulated {
                finish(session: session)
                return
            }
            stopCapture()
            request?.endAudio()
            let id = session
            finishDeadline = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                guard !Task.isCancelled else { return }
                self.finish(session: id)
            }
        }
    }

    /// Drops the session without delivering anything.
    func cancel() {
        guard phase != .idle else { return }
        completion = nil
        teardown()
    }

    // MARK: - Internals

    private static func ensurePermissions() async -> VoiceInputError? {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            let granted = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                AVCaptureDevice.requestAccess(for: .audio) { c.resume(returning: $0) }
            }
            if !granted { return .micDenied }
        default:
            return .micDenied
        }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return nil
        case .notDetermined:
            let status = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
            }
            return status == .authorized ? nil : .speechDenied
        default:
            return .speechDenied
        }
    }

    private func begin(locale: VoiceLocaleOption, session id: Int) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale.rawValue)),
              recognizer.isAvailable else {
            throw VoiceInputError.recognizerUnavailable
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = Self.vocabulary
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw VoiceInputError.noMicrophone }
        let meter = LevelMeter { [weak self] level in
            Task { @MainActor in self?.onLevel?(level) }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTap(request: request, meter: meter))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw VoiceInputError.engineFailed(error.localizedDescription)
        }

        self.recognizer = recognizer
        self.request = request
        self.engine = engine
        startedAt = Date()
        lastChangeAt = startedAt
        phase = .listening
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler { [weak self] text, isFinal, code, domain in
            Task { @MainActor in
                self?.handle(text: text, isFinal: isFinal, errorCode: code, errorDomain: domain, session: id)
            }
        })
        startWatchdog(session: id)
    }

    /// Built outside the main actor: the tap runs on the realtime audio thread.
    nonisolated private static func makeTap(request: SFSpeechAudioBufferRecognitionRequest, meter: LevelMeter) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            request.append(buffer)
            meter.consume(buffer)
        }
    }

    nonisolated private static func makeResultHandler(
        _ deliver: @escaping @Sendable (String?, Bool, Int?, String?) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        return { result, error in
            let ns = error.map { $0 as NSError }
            deliver(result?.bestTranscription.formattedString, result?.isFinal ?? false, ns?.code, ns?.domain)
        }
    }
    private func simulate(_ text: String, session id: Int) {
        simulated = true
        phase = .listening
        startedAt = Date()
        lastChangeAt = startedAt
        startWatchdog(session: id)
        Task { @MainActor in
            let chars = Array(text)
            var shown = 0
            while shown < chars.count {
                try? await Task.sleep(nanoseconds: 90_000_000)
                guard id == self.session, self.phase == .listening else { return }
                shown = min(chars.count, shown + 3)
                self.handle(text: String(chars[0..<shown]), isFinal: false, errorCode: nil, errorDomain: nil, session: id)
                self.onLevel?(Float.random(in: 0.3...0.9))
            }
        }
    }



    private func handle(text: String?, isFinal: Bool, errorCode: Int?, errorDomain: String?, session id: Int) {
        guard id == session, phase == .listening || phase == .finishing else { return }
        if let text, !text.isEmpty, text != transcript {
            transcript = text
            lastChangeAt = Date()
            onPartial?(text)
        }
        if isFinal {
            finish(session: id)
        } else if let code = errorCode {
            // 201 in kLSRErrorDomain: Siri & Dictation are switched off system-wide.
            if transcript.isEmpty, code == 201, errorDomain == "kLSRErrorDomain" {
                fail(.dictationOff, session: id)
            } else {
                finish(session: id)
            }
        }
    }

    private func startWatchdog(session id: Int) {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, !Task.isCancelled, id == self.session, self.phase == .listening else { return }
                let now = Date()
                if now.timeIntervalSince(self.startedAt) > 120 {
                    self.stop()
                    return
                }
                guard self.autoStopOnSilence else { continue }
                if self.transcript.isEmpty {
                    if now.timeIntervalSince(self.startedAt) > 8 { self.stop(); return }
                } else if now.timeIntervalSince(self.lastChangeAt) > 2.4 {
                    self.stop()
                    return
                }
            }
        }
    }

    private func finish(session id: Int) {
        guard id == session, phase != .idle else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        DebugLog.log("voice final chars=\(text.count)")
        let done = completion
        teardown()
        done?(text.isEmpty ? .failure(.nothingHeard) : .success(text))
    }

    private func fail(_ error: VoiceInputError, session id: Int) {
        guard id == session, phase != .idle else { return }
        DebugLog.log("voice failed \(error)")
        let done = completion
        teardown()
        done?(.failure(error))
    }

    private func stopCapture() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
    }

    private func teardown() {
        watchdog?.cancel()
        watchdog = nil
        finishDeadline?.cancel()
        finishDeadline = nil
        stopCapture()
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        recognizer = nil
        completion = nil
        simulated = false
        phase = .idle
        session &+= 1
        onLevel?(0)
    }
}
