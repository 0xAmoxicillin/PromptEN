import Foundation

enum APIClientError: LocalizedError {
    case missingAPIKey(String)
    case invalidURL(String)
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "尚未配置 \(provider) 的 API Key，请点击右上角设置填写。"
        case .invalidURL(let url):
            return "接口地址格式无效：\(url)"
        case .httpError(let code, let message):
            return "请求失败 (HTTP \(code))：\(message)"
        case .emptyResponse:
            return "接口返回内容为空，请确认 Magpie 或对应模型服务正在运行。"
        }
    }
}

actor TranslationCache {
    private var store: [String: String] = [:]
    private var order: [String] = []
    private let capacity = 80

    func get(_ key: String) -> String? {
        return store[key]
    }

    func set(_ key: String, value: String) {
        if store[key] == nil {
            order.append(key)
            if order.count > capacity, let oldest = order.first {
                order.removeFirst()
                store.removeValue(forKey: oldest)
            }
        }
        store[key] = value
    }
}

/// Remembers which endpoints/free models reject optional fast-reasoning fields (HTTP 400/422),
/// so they auto-downgrade once seamlessly and never pay a retry round-trip again.
actor ModelCapabilityMemory {
    private var plainParamOnlyModels: Set<String> = []

    func supportsFastReasoningHints(signature: String) -> Bool {
        return !plainParamOnlyModels.contains(signature)
    }

    func markPlainOnly(signature: String) {
        plainParamOnlyModels.insert(signature)
    }
}

final class APIClient {
    static let shared = APIClient()

    private let cache = TranslationCache()
    private let capabilityMemory = ModelCapabilityMemory()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        config.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: config)
    }()

    /// Direct high-concurrency session bypassing system proxies for local/LAN gateways
    private let directLocalSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 75
        config.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: config)
    }()

    /// Pre-warms TCP/TLS keep-alive socket for ANY active provider (saves 200-500ms TLS handshake on remote free APIs),
    /// and auto-discovers available free/flash models when bound to local Magpie.
    func prewarmConnection(settings: AppSettings) {
        let provider = settings.provider
        let base = settings.activeBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return }

        if provider == .magpieAuto {
            var trimmed = base
            while trimmed.hasSuffix("/") { trimmed.removeLast() }
            let modelsEndpoint = trimmed.hasSuffix("/v1") ? "\(trimmed)/models" : "\(trimmed)/v1/models"
            guard let url = URL(string: modelsEndpoint) else { return }

            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 3
            let key = settings.activeAPIKey
            if !key.isEmpty {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }

            Task.detached(priority: .utility) { [directLocalSession] in
                guard let (data, resp) = try? await directLocalSession.data(for: req),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let arr = json["data"] as? [[String: Any]] else { return }

                let allIDs = arr.compactMap { $0["id"] as? String }
                // Prioritize free & flash/fast models at the front for 1-click switching
                let freeModels = allIDs.filter { $0.localizedCaseInsensitiveContains("free") }.sorted()
                let fastAutoModels = allIDs.filter { id in
                    !id.localizedCaseInsensitiveContains("free") &&
                    id.hasPrefix("auto/") &&
                    (id.localizedCaseInsensitiveContains("flash") || id.localizedCaseInsensitiveContains("hydrogen"))
                }.sorted()

                var curated: [String] = ["auto/hy4flash-free"]
                for m in freeModels + fastAutoModels where !curated.contains(m) {
                    curated.append(m)
                }
                if !curated.isEmpty {
                    let finalModels = Array(curated.prefix(12))
                    await MainActor.run {
                        settings.discoveredMagpieModels = finalModels
                    }
                }
            }
        } else {
            // Remote HTTPS TLS pre-warm (HEAD / lightweight connection warm)
            guard let url = URL(string: base), let host = url.host, let scheme = url.scheme,
                  let rootURL = URL(string: "\(scheme)://\(host)") else { return }
            var req = URLRequest(url: rootURL)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 4
            Task.detached(priority: .utility) { [session] in
                _ = try? await session.data(for: req)
            }
        }
    }

    func streamTranslate(
        sourceText: String,
        pair: ResolvedLanguagePair,
        settings: AppSettings,
        bypassCache: Bool = false,
        onThinking: (@Sendable () -> Void)? = nil,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let provider = settings.provider
        if provider == .magpieAuto {
            settings.refreshMagpieDiscovery()
        }

        let apiKey = settings.activeAPIKey
        if provider != .magpieAuto && apiKey.isEmpty {
            throw APIClientError.missingAPIKey(provider.displayName)
        }

        let model = settings.activeModel
        let mode = settings.mode
        let agent = settings.targetAgent
        let baseURL = settings.activeBaseURL
        let fallbackURL = settings.magpieLoopbackFallbackURL
        let hasCustomMagpieOverride = !settings.magpieCustomPortOrURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // Enable slow-node hedged racing across Magpie AND custom OpenAI/free relay pools!
        let useHedge = settings.enableHedgedRacing && (provider == .magpieAuto || provider == .openAICompatible)

        // 1. 0ms LRU Instant Memory Cache
        let cacheKey = "\(provider.rawValue)|\(model)|\(pair.cacheSignature)|\(mode.rawValue)|\(agent.rawValue)|\(TranslationContext.spokenInput ? "voice" : "text")|\(sourceText)"
        if !bypassCache, let cached = await cache.get(cacheKey) {
            onChunk(cached)
            return cached
        }

        // 2. Full-context single-pass translation (preserves 100% cross-sentence & cross-paragraph semantic coherence!)
        let result = try await executeSingleBlock(
            originalText: sourceText,
            pair: pair,
            provider: provider,
            baseURL: baseURL,
            fallbackURL: fallbackURL,
            hasCustomMagpieOverride: hasCustomMagpieOverride,
            apiKey: apiKey,
            model: model,
            mode: mode,
            agent: agent,
            useHedge: useHedge,
            onThinking: onThinking,
            onChunk: onChunk
        )

        await cache.set(cacheKey, value: result)
        return result
    }

    private func executeSingleBlock(
        originalText: String,
        pair: ResolvedLanguagePair,
        provider: APIProvider,
        baseURL: String,
        fallbackURL: String,
        hasCustomMagpieOverride: Bool,
        apiKey: String,
        model: String,
        mode: TranslationMode,
        agent: TargetAgent,
        useHedge: Bool,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let shield = CodeLiteralShield.shield(originalText)
        let systemPrompt = PromptBuilder.buildSystemPrompt(
            pair: pair,
            mode: mode,
            agent: agent,
            hasShieldTokens: shield.hasPlaceholders
        )
        let userMessage = PromptBuilder.buildUserMessage(
            shieldedText: shield.shieldedText,
            pair: pair
        )

        let restoringChunkHandler: @Sendable (String) -> Void = { partial in
            onChunk(shield.restore(in: partial))
        }

        let rawOut: String
        if useHedge {
            rawOut = try await executeWithHedge(
                provider: provider,
                baseURL: baseURL,
                fallbackURL: fallbackURL,
                hasCustomMagpieOverride: hasCustomMagpieOverride,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                onThinking: onThinking,
                onChunk: restoringChunkHandler
            )
        } else {
            rawOut = try await dispatchWithRateLimitRetry(
                provider: provider,
                baseURL: baseURL,
                fallbackURL: fallbackURL,
                hasCustomMagpieOverride: hasCustomMagpieOverride,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                onThinking: onThinking,
                onChunk: restoringChunkHandler
            )
        }

        let unshielded = shield.restore(in: rawOut)
        let polished = PrePostAccelerator.postprocessOutput(
            unshielded,
            pair: pair,
            originalSource: originalText
        )
        if polished != unshielded { onChunk(polished) }
        return polished
    }

    private enum HedgeOutcome {
        case primarySuccess(String)
        case hedgeSuccess(String)
        case hedgeSkipped
        case primaryFailure(Error)
        case hedgeFailure(Error)
    }

    private func executeWithHedge(
        provider: APIProvider,
        baseURL: String,
        fallbackURL: String,
        hasCustomMagpieOverride: Bool,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        actor StreamCoordinator {
            var activeWinnerID: Int? = nil
            var hasAnyContentToken = false
            var sawRateLimit = false

            func claimOrAllow(id: Int) -> Bool {
                hasAnyContentToken = true
                if activeWinnerID == nil {
                    activeWinnerID = id
                    return true
                }
                return activeWinnerID == id
            }

            func shouldSkipHedge() -> Bool {
                return hasAnyContentToken || sawRateLimit
            }

            func markRateLimited() {
                sawRateLimit = true
            }
        }

        let coordinator = StreamCoordinator()

        return try await withThrowingTaskGroup(of: HedgeOutcome.self) { group in
            // Primary request — streams straight into the UI.
            group.addTask {
                do {
                    let text = try await self.dispatchWithRateLimitRetry(
                        provider: provider,
                        baseURL: baseURL,
                        fallbackURL: fallbackURL,
                        hasCustomMagpieOverride: hasCustomMagpieOverride,
                        apiKey: apiKey,
                        model: model,
                        systemPrompt: systemPrompt,
                        userMessage: userMessage,
                        onThinking: onThinking,
                        onChunk: { chunk in
                            Task {
                                if await coordinator.claimOrAllow(id: 1) {
                                    onChunk(chunk)
                                }
                            }
                        }
                    )
                    return .primarySuccess(text)
                } catch APIClientError.httpError(let code, let msg) where code == 429 {
                    await coordinator.markRateLimited()
                    return .primaryFailure(APIClientError.httpError(code, msg))
                } catch {
                    return .primaryFailure(error)
                }
            }

            // Hedge request — only fires if the primary has produced nothing after 2.6s.
            // If the primary is already streaming or rate-limited, the hedge exits immediately:
            // it never sleeps 60s and never dispatches a duplicate request afterwards.
            group.addTask {
                do {
                    try await Task.sleep(nanoseconds: 2_600_000_000)
                } catch {
                    return .hedgeSkipped
                }
                if await coordinator.shouldSkipHedge() {
                    return .hedgeSkipped
                }
                do {
                    let text = try await self.dispatchRawRequest(
                        provider: provider,
                        baseURL: baseURL,
                        fallbackURL: fallbackURL,
                        hasCustomMagpieOverride: hasCustomMagpieOverride,
                        apiKey: apiKey,
                        model: model,
                        systemPrompt: systemPrompt,
                        userMessage: userMessage,
                        onThinking: nil,
                        onChunk: { chunk in
                            Task {
                                if await coordinator.claimOrAllow(id: 2) {
                                    onChunk(chunk)
                                }
                            }
                        }
                    )
                    return .hedgeSuccess(text)
                } catch {
                    return .hedgeFailure(error)
                }
            }

            var lastErr: Error?
            var primaryFailed = false
            while let outcome = try await group.next() {
                switch outcome {
                case .primarySuccess(let text), .hedgeSuccess(let text):
                    group.cancelAll()
                    return text
                case .hedgeSkipped:
                    continue
                case .primaryFailure(let err):
                    if err is CancellationError || (err as? URLError)?.code == .cancelled {
                        group.cancelAll()
                        throw err
                    }
                    lastErr = err
                    primaryFailed = true
                    // Only stop the hedge if it would skip anyway (primary already streamed tokens
                    // or was rate-limited). Otherwise let the hedge wake at 2.6s and act as fallback.
                    if await coordinator.shouldSkipHedge() {
                        group.cancelAll()
                    }
                case .hedgeFailure(let err):
                    // Ignore cancellation noise once the primary already failed.
                    if primaryFailed || err is CancellationError { continue }
                    lastErr = err
                    // Keep waiting for the healthy primary.
                }
            }
            throw lastErr ?? APIClientError.emptyResponse
        }
    }

    /// Free models frequently impose short burst rate limits (HTTP 429). One smooth 650ms jittered retry recovers transparently.
    private func dispatchWithRateLimitRetry(
        provider: APIProvider,
        baseURL: String,
        fallbackURL: String,
        hasCustomMagpieOverride: Bool,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        do {
            return try await dispatchRawRequest(
                provider: provider,
                baseURL: baseURL,
                fallbackURL: fallbackURL,
                hasCustomMagpieOverride: hasCustomMagpieOverride,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                onThinking: onThinking,
                onChunk: onChunk
            )
        } catch APIClientError.httpError(let code, _) where code == 429 || code == 503 {
            try await Task.sleep(nanoseconds: 650_000_000)
            return try await dispatchRawRequest(
                provider: provider,
                baseURL: baseURL,
                fallbackURL: fallbackURL,
                hasCustomMagpieOverride: hasCustomMagpieOverride,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                onThinking: onThinking,
                onChunk: onChunk
            )
        }
    }

    private func dispatchMagpieWithFallback(
        baseURL: String,
        fallbackURL: String,
        hasCustomMagpieOverride: Bool,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        do {
            return try await streamOpenAIAdaptive(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                useDirectSession: true,
                onThinking: onThinking,
                onChunk: onChunk
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A cancelled request (stop / superseded / lost hedge) must not retry on the fallback endpoint.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if fallbackURL != baseURL && !hasCustomMagpieOverride {
                return try await streamOpenAIAdaptive(
                    baseURL: fallbackURL,
                    apiKey: apiKey,
                    model: model,
                    systemPrompt: systemPrompt,
                    userMessage: userMessage,
                    useDirectSession: true,
                    onThinking: onThinking,
                    onChunk: onChunk
                )
            }
            throw error
        }
    }

    private func dispatchRawRequest(
        provider: APIProvider,
        baseURL: String,
        fallbackURL: String,
        hasCustomMagpieOverride: Bool,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        switch provider {
        case .magpieAuto:
            return try await dispatchMagpieWithFallback(
                baseURL: baseURL,
                fallbackURL: fallbackURL,
                hasCustomMagpieOverride: hasCustomMagpieOverride,
                apiKey: apiKey.isEmpty ? "magpie" : apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                onThinking: onThinking,
                onChunk: onChunk
            )

        case .openAICompatible:
            let isLocal = isLocalBaseURL(baseURL)
            return try await streamOpenAIAdaptive(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                useDirectSession: isLocal,
                onThinking: onThinking,
                onChunk: onChunk
            )

        case .gemini:
            return try await streamGeminiAdaptive(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                onChunk: onChunk
            )

        case .anthropic:
            return try await streamAnthropic(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                useBearerAuth: false,
                onChunk: onChunk
            )
        }
    }

    /// True only when the parsed URL host is loopback / a private IPv4 address / `localhost`.
    /// Avoids substring false positives such as api.10.example.com or 110.1.2.3.
    private func isLocalBaseURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host == "::1" { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        switch parts[0] {
        case 127: return true
        case 10: return true
        case 172: return (16...31).contains(parts[1])
        case 192: return parts[1] == 168
        default: return false
        }
    }

    // MARK: - OpenAI Compatible / Any Free Model Adaptive Streamer

    private func normalizeOpenAIURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { trimmed = APIProvider.openAICompatible.defaultBaseURL }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }

        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        } else if trimmed.hasSuffix("/v1") || trimmed.hasSuffix("/v1beta/openai") {
            return URL(string: trimmed + "/chat/completions")
        } else {
            return URL(string: trimmed + "/v1/chat/completions")
        }
    }

    private func streamOpenAIAdaptive(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        useDirectSession: Bool,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let capSig = "openai|\(baseURL)|\(model)"
        let canSendFastHints = await capabilityMemory.supportsFastReasoningHints(signature: capSig)

        if canSendFastHints {
            do {
                return try await streamOpenAIOnce(
                    baseURL: baseURL,
                    apiKey: apiKey,
                    model: model,
                    systemPrompt: systemPrompt,
                    userMessage: userMessage,
                    useDirectSession: useDirectSession,
                    injectFastReasoningHints: true,
                    onThinking: onThinking,
                    onChunk: onChunk
                )
            } catch APIClientError.httpError(let code, _) where code == 400 || code == 422 {
                // Model/relay rejected optional reasoning field -> remember & retry immediately with standard body!
                await capabilityMemory.markPlainOnly(signature: capSig)
                return try await streamOpenAIOnce(
                    baseURL: baseURL,
                    apiKey: apiKey,
                    model: model,
                    systemPrompt: systemPrompt,
                    userMessage: userMessage,
                    useDirectSession: useDirectSession,
                    injectFastReasoningHints: false,
                    onThinking: onThinking,
                    onChunk: onChunk
                )
            }
        } else {
            return try await streamOpenAIOnce(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                useDirectSession: useDirectSession,
                injectFastReasoningHints: false,
                onThinking: onThinking,
                onChunk: onChunk
            )
        }
    }

    private func streamOpenAIOnce(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        useDirectSession: Bool,
        injectFastReasoningHints: Bool,
        onThinking: (@Sendable () -> Void)?,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard let url = normalizeOpenAIURL(baseURL) else {
            throw APIClientError.invalidURL(baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        var payload: [String: Any] = [
            "model": model,
            "stream": true,
            "temperature": 0.1,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userMessage]
            ]
        ]

        if injectFastReasoningHints {
            let lowerModel = model.lowercased()
            if lowerModel.contains("qwen3") || lowerModel.contains("qwq") {
                // vLLM / SGLang / SiliconFlow / OpenRouter Qwen3 zero-thinking fast toggle
                payload["chat_template_kwargs"] = ["enable_thinking": false]
                payload["enable_thinking"] = false
            } else {
                payload["reasoning_effort"] = "low"
            }
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let activeSession = useDirectSession ? directLocalSession : session
        let (bytes, response) = try await activeSession.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.emptyResponse
        }

        if http.statusCode >= 400 {
            let errBody = try await collectAllText(from: bytes)
            throw APIClientError.httpError(http.statusCode, extractReadableError(from: errBody))
        }

        var accumulated = ""
        var rawLines: [String] = []
        var notifiedThinking = false

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            rawLines.append(trimmed)

            if trimmed.hasPrefix("data:") {
                let dataStr = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if dataStr == "[DONE]" { break }
                if let data = dataStr.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = json["choices"] as? [[String: Any]],
                   let first = choices.first {
                    if let delta = first["delta"] as? [String: Any] {
                        if let content = delta["content"] as? String, !content.isEmpty {
                            accumulated += content
                            onChunk(accumulated)
                        } else if let reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String),
                                  !reasoning.isEmpty,
                                  !notifiedThinking {
                            notifiedThinking = true
                            onThinking?()
                        }
                    } else if let message = first["message"] as? [String: Any],
                              let content = message["content"] as? String,
                              !content.isEmpty {
                        accumulated += content
                        onChunk(accumulated)
                    }
                }
            }
        }

        if accumulated.isEmpty, !rawLines.isEmpty {
            let joined = rawLines.joined(separator: "\n")
            if let data = joined.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let choices = json["choices"] as? [[String: Any]],
                   let msg = choices.first?["message"] as? [String: Any],
                   let content = msg["content"] as? String {
                    accumulated = content
                    onChunk(accumulated)
                } else if let err = json["error"] {
                    throw APIClientError.httpError(http.statusCode, "\(err)")
                }
            }
        }

        let cleaned = cleanOutput(accumulated)
        if cleaned.isEmpty { throw APIClientError.emptyResponse }
        if cleaned != accumulated { onChunk(cleaned) }
        return cleaned
    }

    // MARK: - Google Gemini API (Adaptive Zero-Thinking Budget for Flash Free Tier)

    private func normalizeGeminiURL(baseURL: String, model: String) -> URL? {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { trimmed = APIProvider.gemini.defaultBaseURL }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }

        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model

        // API key is sent via the `x-goog-api-key` header only — never in the URL query string.
        let endpoint: String
        if trimmed.hasSuffix("/v1beta") || trimmed.hasSuffix("/v1") {
            endpoint = "\(trimmed)/models/\(encodedModel):streamGenerateContent?alt=sse"
        } else {
            endpoint = "\(trimmed)/v1beta/models/\(encodedModel):streamGenerateContent?alt=sse"
        }
        return URL(string: endpoint)
    }

    private func streamGeminiAdaptive(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let capSig = "gemini|\(baseURL)|\(model)"
        let canSendHints = await capabilityMemory.supportsFastReasoningHints(signature: capSig)
        let useZeroThinking = model.lowercased().contains("flash") && canSendHints

        if useZeroThinking {
            do {
                return try await streamGeminiOnce(
                    baseURL: baseURL,
                    apiKey: apiKey,
                    model: model,
                    systemPrompt: systemPrompt,
                    userMessage: userMessage,
                    zeroThinkingBudget: true,
                    onChunk: onChunk
                )
            } catch APIClientError.httpError(let code, _) where code == 400 {
                await capabilityMemory.markPlainOnly(signature: capSig)
                return try await streamGeminiOnce(
                    baseURL: baseURL,
                    apiKey: apiKey,
                    model: model,
                    systemPrompt: systemPrompt,
                    userMessage: userMessage,
                    zeroThinkingBudget: false,
                    onChunk: onChunk
                )
            }
        } else {
            return try await streamGeminiOnce(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                zeroThinkingBudget: false,
                onChunk: onChunk
            )
        }
    }

    private func streamGeminiOnce(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        zeroThinkingBudget: Bool,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard let url = normalizeGeminiURL(baseURL: baseURL, model: model) else {
            throw APIClientError.invalidURL(baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        var genConfig: [String: Any] = ["temperature": 0.1]
        if zeroThinkingBudget {
            genConfig["thinkingConfig"] = ["thinkingBudget": 0]
        }

        let payload: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": userMessage]]
                ]
            ],
            "generationConfig": genConfig
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.emptyResponse
        }

        if http.statusCode >= 400 {
            let errBody = try await collectAllText(from: bytes)
            throw APIClientError.httpError(http.statusCode, extractReadableError(from: errBody))
        }

        var accumulated = ""
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { continue }
            let dataStr = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if dataStr == "[DONE]" { break }

            if let data = dataStr.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let candidates = json["candidates"] as? [[String: Any]],
               let content = candidates.first?["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                for part in parts {
                    if (part["thought"] as? Bool) == true { continue }
                    if let text = part["text"] as? String, !text.isEmpty {
                        accumulated += text
                        onChunk(accumulated)
                    }
                }
            }
        }

        let cleaned = cleanOutput(accumulated)
        if cleaned.isEmpty { throw APIClientError.emptyResponse }
        if cleaned != accumulated { onChunk(cleaned) }
        return cleaned
    }

    // MARK: - Anthropic Claude API

    private func normalizeAnthropicURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { trimmed = APIProvider.anthropic.defaultBaseURL }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }

        if trimmed.hasSuffix("/v1/messages") || trimmed.hasSuffix("/messages") {
            return URL(string: trimmed)
        } else if trimmed.hasSuffix("/v1") {
            return URL(string: trimmed + "/messages")
        } else {
            return URL(string: trimmed + "/v1/messages")
        }
    }

    private func streamAnthropic(
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userMessage: String,
        useBearerAuth: Bool,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard let url = normalizeAnthropicURL(baseURL) else {
            throw APIClientError.invalidURL(baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        if useBearerAuth {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        }

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 2048,
            "temperature": 0.1,
            "stream": true,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": userMessage]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.emptyResponse
        }

        if http.statusCode == 401, !useBearerAuth, url.host != "api.anthropic.com" {
            return try await streamAnthropic(
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                useBearerAuth: true,
                onChunk: onChunk
            )
        }

        if http.statusCode >= 400 {
            let errBody = try await collectAllText(from: bytes)
            throw APIClientError.httpError(http.statusCode, extractReadableError(from: errBody))
        }

        var accumulated = ""
        var rawLines: [String] = []

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            rawLines.append(trimmed)

            guard trimmed.hasPrefix("data:") else { continue }
            let dataStr = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if dataStr == "[DONE]" { break }

            if let data = dataStr.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let type = json["type"] as? String
                if type == "content_block_delta",
                   let delta = json["delta"] as? [String: Any],
                   let text = delta["text"] as? String,
                   !text.isEmpty {
                    accumulated += text
                    onChunk(accumulated)
                } else if type == "error",
                          let errObj = json["error"] as? [String: Any],
                          let msg = errObj["message"] as? String {
                    throw APIClientError.httpError(http.statusCode, msg)
                }
            }
        }

        if accumulated.isEmpty, !rawLines.isEmpty {
            let joined = rawLines.joined(separator: "\n")
            if let data = joined.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let contentArr = json["content"] as? [[String: Any]] {
                for item in contentArr {
                    if let text = item["text"] as? String {
                        accumulated += text
                    }
                }
                if !accumulated.isEmpty { onChunk(accumulated) }
            }
        }

        let cleaned = cleanOutput(accumulated)
        if cleaned.isEmpty { throw APIClientError.emptyResponse }
        if cleaned != accumulated { onChunk(cleaned) }
        return cleaned
    }

    // MARK: - Helpers

    private func collectAllText(from bytes: URLSession.AsyncBytes) async throws -> String {
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > 16_384 { break }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func extractReadableError(from raw: String) -> String {
        if let data = raw.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = json["error"] as? [String: Any],
               let msg = err["message"] as? String {
                return msg
            }
            if let errStr = json["error"] as? String {
                return errStr
            }
            if let msg = json["message"] as? String {
                return msg
            }
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未知服务端错误" : String(trimmed.prefix(240))
    }

    private func cleanOutput(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex = try? NSRegularExpression(pattern: "(?:<think[^>]*>[\\s\\S]*?</think[^>]*>|^[^<]*</think[^>]*>)", options: []) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if result.hasPrefix("<source_text>") && result.hasSuffix("</source_text>") {
            result = String(result.dropFirst(13).dropLast(14)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }
}
