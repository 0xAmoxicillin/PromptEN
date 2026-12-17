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
    case noSoundHeard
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
        case .noSoundHeard: return "没听到声音"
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
        case .noSoundHeard: return "麦克风没有收到声音：检查 系统设置 › 声音 › 输入 是否选对了麦克风，并确认它没有静音。"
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
    private var lastSoundAt = Date()
    private var peakLevel: Float = 0
    private var lastLogAt = Date.distantPast
    private var stopRequested = false
    /// The on-device recogniser starts its transcription over after a long stretch of speech (seen at
    /// ~37 s and again at ~63 s in one session). Earlier segments are kept here so a long dictation
    /// does not lose its beginning when a fresh partial arrives; `transcript` is always both joined.
    private var committedTranscript = ""
    private var partialTranscript = ""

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
        committedTranscript = ""
        partialTranscript = ""
        self.autoStopOnSilence = autoStopOnSilence
        self.completion = completion
        stopRequested = false
        peakLevel = 0
        lastSoundAt = Date()
        lastLogAt = Date.distantPast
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
        DebugLog.log("voice stop phase=\(phase) chars=\(transcript.count) elapsed=\(String(format: "%.1f", Date().timeIntervalSince(startedAt)))")
        switch phase {
        case .idle, .finishing:
            return
        case .starting:
            // Key released before the microphone was running: finish as soon as it is.
            stopRequested = true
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
                // On-device recognition can take a moment to hand back its final result after endAudio.
                try? await Task.sleep(nanoseconds: 2_500_000_000)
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
        let onDevice = recognizer.supportsOnDeviceRecognition
        if onDevice {
            request.requiresOnDeviceRecognition = true
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw VoiceInputError.noMicrophone }
        DebugLog.log("voice begin sr=\(Int(format.sampleRate)) ch=\(format.channelCount) common=\(format.commonFormat.rawValue) interleaved=\(format.isInterleaved) onDevice=\(onDevice)")
        let meter = LevelMeter { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                self.onLevel?(level)
                self.peakLevel = max(self.peakLevel, level)
                if level > 0.2 { self.lastSoundAt = Date() } // speech-level sound on the microphone
            }
        }
        // Dev hook: PROMPTEN_VOICE_DUMP=/path/file.caf writes what the microphone actually captured.
        let dumpPath = ProcessInfo.processInfo.environment["PROMPTEN_VOICE_DUMP"] ?? ""
        let dump = dumpPath.isEmpty ? nil : try? AVAudioFile(forWriting: URL(fileURLWithPath: dumpPath), settings: format.settings)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTap(request: request, meter: meter, dump: dump))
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
        lastSoundAt = startedAt
        peakLevel = 0
        phase = .listening
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler { [weak self] text, isFinal, code, domain in
            Task { @MainActor in
                self?.handle(text: text, isFinal: isFinal, errorCode: code, errorDomain: domain, session: id)
            }
        })
        startWatchdog(session: id)
        if stopRequested { stopRequested = false; stop() }
    }

    /// Built outside the main actor: the tap runs on the realtime audio thread.
    nonisolated private static func makeTap(request: SFSpeechAudioBufferRecognitionRequest, meter: LevelMeter, dump: AVAudioFile?) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            request.append(buffer)
            meter.consume(buffer)
            if let dump { try? dump.write(from: buffer) }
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
        DebugLog.log("voice result chars=\(text?.count ?? 0) final=\(isFinal) err=\(errorCode.map(String.init) ?? "-")/\(errorDomain ?? "-")")
        if let text, !text.isEmpty, text != partialTranscript {
            if !partialTranscript.isEmpty, Self.isFreshSegment(previous: partialTranscript, next: text) {
                committedTranscript = Self.joinSegments(committedTranscript, partialTranscript)
                DebugLog.log("voice segment committed: \(committedTranscript.count) chars kept, fresh segment starts with \(text.count)")
            }
            partialTranscript = text
            transcript = committedTranscript + partialTranscript
            lastChangeAt = Date()
            onPartial?(transcript)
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

    /// A fresh partial that is far shorter than the previous one means the recogniser restarted its
    /// transcription rather than revising a few words of the same segment.
    private static func isFreshSegment(previous: String, next: String) -> Bool {
        next.count < previous.count && previous.count > 12 && next.count * 2 < previous.count
    }

    /// Chinese segments join directly; ASCII words get a space between them.
    private static func joinSegments(_ a: String, _ b: String) -> String {
        guard !a.isEmpty else { return b }
        guard let last = a.last, let first = b.first else { return a + b }
        return last.isASCII && first.isASCII ? a + " " + b : a + b
    }

    private func startWatchdog(session id: Int) {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, !Task.isCancelled, id == self.session, self.phase == .listening else { return }
                let now = Date()
                let elapsed = now.timeIntervalSince(self.startedAt)
                if now.timeIntervalSince(self.lastLogAt) >= 1.0 {
                    self.lastLogAt = now
                    DebugLog.log("voice t=\(Int(elapsed))s peak=\(Int(self.peakLevel * 100)) quiet=\(String(format: "%.1f", now.timeIntervalSince(self.lastSoundAt))) chars=\(self.transcript.count)")
                }
                if elapsed > 120 {
                    DebugLog.log("voice watchdog: 120s cap")
                    self.stop()
                    return
                }
                guard self.autoStopOnSilence else { continue }
                // Hands-free mode: stop once no new text has arrived for 10 s (counted from the start if
                // nothing was recognised yet). A short pause between sentences must not cut the speaker off.
                if now.timeIntervalSince(self.lastChangeAt) > 10 {
                    DebugLog.log("voice watchdog: no new text for 10s (chars=\(self.transcript.count))")
                    self.stop()
                    return
                }
            }
        }
    }

    private func finish(session id: Int) {
        guard id == session, phase != .idle else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        DebugLog.log("voice final chars=\(text.count) peak=\(Int(peakLevel * 100))")
        let done = completion
        let silence = peakLevel < 0.08
        teardown()
        if !text.isEmpty {
            done?(.success(text))
        } else {
            done?(.failure(silence ? .noSoundHeard : .nothingHeard))
        }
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
        stopRequested = false
        committedTranscript = ""
        partialTranscript = ""
        phase = .idle
        session &+= 1
        onLevel?(0)
    }
}

/// Dev hook: `PROMPTEN_SPEECH_TEST=/path/audio.aiff` (see `PromptENMain.main`) runs SFSpeechRecognizer on
/// an audio file with a few configurations and logs each outcome, to tell an on-device problem from a
/// microphone problem without asking anyone to speak.
enum SpeechSelfTest {
    static func run(path: String) {
        if path.hasPrefix("buffer:") {
            runBuffer(path: String(path.dropFirst(7)), pace: false)
            return
        }
        if path.hasPrefix("buffer-pace:") {
            runBuffer(path: String(path.dropFirst(12)), pace: true)
            return
        }
        let url = URL(fileURLWithPath: path)
        DebugLog.log("speechtest auth speech=\(SFSpeechRecognizer.authorizationStatus().rawValue) fileExists=\(FileManager.default.fileExists(atPath: path))")
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) else {
            DebugLog.log("speechtest no recognizer")
            return
        }
        DebugLog.log("speechtest recognizer available=\(recognizer.isAvailable) onDevice=\(recognizer.supportsOnDeviceRecognition)")
        for (name, onDevice, full) in [("onDevice-full", true, true), ("onDevice-min", true, false), ("server-full", false, true)] {
            runOne(recognizer: recognizer, name: name, url: url, onDevice: onDevice, full: full)
        }
        DebugLog.log("speechtest done")
    }

    private static func runOne(recognizer: SFSpeechRecognizer, name: String, url: URL, onDevice: Bool, full: Bool) {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = true
        if full {
            request.taskHint = .dictation
            request.addsPunctuation = true
            request.contextualStrings = ["Claude Code", "API", "SDK", "bug", "commit", "endpoint", "token", "prompt"]
        }
        request.requiresOnDeviceRecognition = onDevice
        var finished = false
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let error {
                let ns = error as NSError
                DebugLog.log("speechtest \(name): err \(ns.code)/\(ns.domain) \(ns.localizedDescription.prefix(100))")
                finished = true
            } else if let result {
                let text = result.bestTranscription.formattedString
                if result.isFinal {
                    DebugLog.log("speechtest \(name): FINAL chars=\(text.count) text=\(text.prefix(60))")
                    finished = true
                } else {
                    DebugLog.log("speechtest \(name): partial chars=\(text.count)")
                }
            }
        }
        let deadline = Date().addingTimeInterval(25)
        while !finished && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if !finished {
            DebugLog.log("speechtest \(name): timeout (cancelling)")
            task.cancel()
        }
    }

    /// The same file fed through `SFSpeechAudioBufferRecognitionRequest` (the path live voice uses).
    private static func runBuffer(path: String, pace: Bool) {
        let url = URL(fileURLWithPath: path)
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              let file = try? AVAudioFile(forReading: url) else {
            DebugLog.log("speechtest buffer: cannot open file / recognizer")
            return
        }
        let f = file.processingFormat
        DebugLog.log("speechtest buffer sr=\(Int(f.sampleRate)) ch=\(f.channelCount) common=\(f.commonFormat.rawValue) interleaved=\(f.isInterleaved) frames=\(file.length) pace=\(pace)")
        for (name, onDevice) in [("buffer-onDevice", true), ("buffer-server", false)] {
            file.framePosition = 0
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            request.addsPunctuation = true
            request.requiresOnDeviceRecognition = onDevice
            var finished = false
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    let ns = error as NSError
                    DebugLog.log("speechtest \(name): err \(ns.code)/\(ns.domain) \(ns.localizedDescription.prefix(100))")
                    finished = true
                } else if let result {
                    let text = result.bestTranscription.formattedString
                    if result.isFinal {
                        DebugLog.log("speechtest \(name): FINAL chars=\(text.count) text=\(text.prefix(60))")
                        finished = true
                    } else {
                        DebugLog.log("speechtest \(name): partial chars=\(text.count)")
                    }
                }
            }
            let chunk: AVAudioFrameCount = 1024
            if let buffer = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: chunk) {
                while file.framePosition < file.length {
                    do { try file.read(into: buffer, frameCount: chunk) } catch { DebugLog.log("speechtest \(name): read err \(error.localizedDescription)"); break }
                    if buffer.frameLength == 0 { break }
                    request.append(buffer)
                    if pace { Thread.sleep(forTimeInterval: Double(buffer.frameLength) / f.sampleRate) }
                }
            }
            request.endAudio()
            let deadline = Date().addingTimeInterval(20)
            while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
            if !finished {
                DebugLog.log("speechtest \(name): timeout (cancelling)")
                task.cancel()
            }
        }
    }
}
