using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Headers;
using System.Runtime.ExceptionServices;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace PromptEN.Core;

public sealed class ApiException : Exception
{
    public int? StatusCode { get; }

    private ApiException(string message, int? statusCode = null) : base(message) => StatusCode = statusCode;

    public static ApiException MissingKey(string provider) => new($"尚未配置 {provider} 的 API Key，请点击右上角设置填写。");
    public static ApiException InvalidUrl(string url) => new($"接口地址格式无效：{url}");
    public static ApiException Http(int code, string message) => new($"请求失败 (HTTP {code})：{message}", code);
    public static ApiException Empty() => new("接口返回内容为空，请确认 Magpie 或对应模型服务正在运行。");
    public static ApiException Timeout() => new("请求超时：模型服务长时间没有响应，请稍后重试或换一个模型。");
    public static ApiException Network(string why) => new($"网络连接失败：{why}");
}

/// Port of the macOS APIClient: one streaming request per translation (OpenAI-compatible incl.
/// Magpie, Gemini, Anthropic), an LRU cache, a hedge request for slow nodes, one retry on 429/503,
/// Magpie's loopback fallback, and per-model memory of which ones reject "fast reasoning" hints.
public sealed class ApiClient
{
    public static ApiClient Shared { get; } = new();

    private static readonly TimeSpan ProxiedIdle = TimeSpan.FromSeconds(60), ProxiedTotal = TimeSpan.FromSeconds(90);
    private static readonly TimeSpan DirectIdle = TimeSpan.FromSeconds(45), DirectTotal = TimeSpan.FromSeconds(75);
    private static readonly JsonSerializerOptions Compact = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    internal TimeSpan HedgeDelay { get; set; } = TimeSpan.FromMilliseconds(2600);
    internal TimeSpan RetryDelay { get; set; } = TimeSpan.FromMilliseconds(650);

    private readonly HttpClient _proxied;
    private readonly HttpClient _direct;
    private readonly TranslationCache _cache = new(80);
    private readonly ConcurrentDictionary<string, bool> _plainOnly = new();

    /// Handlers are injectable for tests; by default "direct" ignores the system proxy (LAN / local).
    public ApiClient(HttpMessageHandler? proxied = null, HttpMessageHandler? direct = null)
    {
        _proxied = new HttpClient(proxied ?? new SocketsHttpHandler { MaxConnectionsPerServer = 8 }) { Timeout = System.Threading.Timeout.InfiniteTimeSpan };
        _direct = new HttpClient(direct ?? new SocketsHttpHandler { UseProxy = false, MaxConnectionsPerServer = 8 }) { Timeout = System.Threading.Timeout.InfiniteTimeSpan };
        var version = typeof(ApiClient).Assembly.GetName().Version?.ToString(3) ?? "1";
        foreach (var client in new[] { _proxied, _direct }) client.DefaultRequestHeaders.UserAgent.ParseAdd($"PromptEN/{version}");
    }

    public async Task<string> StreamTranslateAsync(
        string sourceText,
        ResolvedLanguagePair pair,
        ProviderConfig cfg,
        Action<string> onChunk,
        Action? onThinking = null,
        bool spoken = false,
        bool bypassCache = false,
        CancellationToken ct = default)
    {
        if (cfg.Provider != ApiProvider.Magpie && cfg.ApiKey.Length == 0) throw ApiException.MissingKey(cfg.Provider.DisplayName());

        var cacheKey = $"{cfg.Provider.RawValue()}|{cfg.Model}|{pair.CacheSignature}|{cfg.Mode.RawValue()}|{cfg.Agent.RawValue()}|{(spoken ? "voice" : "text")}|{sourceText}";
        if (!bypassCache && _cache.TryGet(cacheKey, out var cached))
        {
            onChunk(cached);
            return cached;
        }

        var shield = CodeLiteralShield.Shield(sourceText);
        var system = PromptBuilder.BuildSystemPrompt(pair, cfg.Mode, cfg.Agent, shield.HasPlaceholders, spoken);
        var user = PromptBuilder.BuildUserMessage(shield.ShieldedText);
        void Restoring(string partial) => onChunk(shield.Restore(partial));

        var raw = cfg.UseHedge
            ? await ExecuteWithHedgeAsync(cfg, system, user, onThinking, Restoring, ct).ConfigureAwait(false)
            : await DispatchWithRetryAsync(cfg, system, user, onThinking, Restoring, ct).ConfigureAwait(false);
        var unshielded = shield.Restore(raw);
        var polished = PrePostAccelerator.PostprocessOutput(unshielded, sourceText);
        if (polished != unshielded) onChunk(polished);
        _cache.Set(cacheKey, polished);
        return polished;
    }

    // ---------------------------------------------------------------- hedge / retry / dispatch

    private enum OutcomeKind { Ok, Skipped, PrimaryFailure, HedgeFailure }

    private readonly record struct Outcome(OutcomeKind Kind, string? Text = null, Exception? Error = null);

    /// A second request starts after 2.6 s unless a token has arrived (or the node rate-limited us).
    /// The first stream to produce a token owns the UI; the first to finish wins.
    private async Task<string> ExecuteWithHedgeAsync(ProviderConfig cfg, string system, string user, Action? onThinking, Action<string> onChunk, CancellationToken ct)
    {
        var gate = new object();
        int? winner = null;
        bool anyContent = false, rateLimited = false;
        bool Claim(int id) { lock (gate) { anyContent = true; winner ??= id; return winner == id; } }
        bool SkipHedge() { lock (gate) return anyContent || rateLimited; }

        using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var primary = Task.Run(async () =>
        {
            try
            {
                return new Outcome(OutcomeKind.Ok, await DispatchWithRetryAsync(cfg, system, user, onThinking, c => { if (Claim(1)) onChunk(c); }, cts.Token).ConfigureAwait(false));
            }
            catch (ApiException e) when (e.StatusCode == 429)
            {
                lock (gate) rateLimited = true;
                return new Outcome(OutcomeKind.PrimaryFailure, Error: e);
            }
            catch (Exception e)
            {
                return new Outcome(OutcomeKind.PrimaryFailure, Error: e);
            }
        }, CancellationToken.None);
        var hedge = Task.Run(async () =>
        {
            try { await Task.Delay(HedgeDelay, cts.Token).ConfigureAwait(false); }
            catch (OperationCanceledException) { return new Outcome(OutcomeKind.Skipped); }
            if (SkipHedge()) return new Outcome(OutcomeKind.Skipped);
            try
            {
                return new Outcome(OutcomeKind.Ok, await DispatchRawAsync(cfg, system, user, null, c => { if (Claim(2)) onChunk(c); }, cts.Token).ConfigureAwait(false));
            }
            catch (Exception e)
            {
                return new Outcome(OutcomeKind.HedgeFailure, Error: e);
            }
        }, CancellationToken.None);

        var pending = new List<Task<Outcome>> { primary, hedge };
        Exception? lastError = null;
        var primaryFailed = false;
        try
        {
            while (pending.Count > 0)
            {
                var done = await Task.WhenAny(pending).ConfigureAwait(false);
                pending.Remove(done);
                var outcome = await done.ConfigureAwait(false);
                switch (outcome.Kind)
                {
                    case OutcomeKind.Ok:
                        return outcome.Text!;
                    case OutcomeKind.Skipped:
                        continue;
                    case OutcomeKind.PrimaryFailure:
                        if (outcome.Error is OperationCanceledException && ct.IsCancellationRequested) ExceptionDispatchInfo.Throw(outcome.Error);
                        lastError = outcome.Error;
                        primaryFailed = true;
                        if (SkipHedge()) cts.Cancel();
                        break;
                    case OutcomeKind.HedgeFailure:
                        if (primaryFailed || outcome.Error is OperationCanceledException) continue;
                        lastError = outcome.Error;
                        break;
                }
            }
        }
        finally
        {
            cts.Cancel();
        }
        ct.ThrowIfCancellationRequested();
        if (lastError is not null) ExceptionDispatchInfo.Throw(lastError);
        throw ApiException.Empty();
    }

    private async Task<string> DispatchWithRetryAsync(ProviderConfig cfg, string system, string user, Action? onThinking, Action<string> onChunk, CancellationToken ct)
    {
        try
        {
            return await DispatchRawAsync(cfg, system, user, onThinking, onChunk, ct).ConfigureAwait(false);
        }
        catch (ApiException e) when (e.StatusCode is 429 or 503)
        {
            await Task.Delay(RetryDelay, ct).ConfigureAwait(false);
            return await DispatchRawAsync(cfg, system, user, onThinking, onChunk, ct).ConfigureAwait(false);
        }
    }

    private Task<string> DispatchRawAsync(ProviderConfig cfg, string system, string user, Action? onThinking, Action<string> onChunk, CancellationToken ct) => cfg.Provider switch
    {
        ApiProvider.Magpie => DispatchMagpieAsync(cfg, system, user, onThinking, onChunk, ct),
        ApiProvider.OpenAICompatible => StreamOpenAIAdaptiveAsync(cfg.BaseUrl, cfg.ApiKey, cfg.Model, system, user, IsLocalBaseUrl(cfg.BaseUrl), onThinking, onChunk, ct),
        ApiProvider.Gemini => StreamGeminiAdaptiveAsync(cfg.BaseUrl, cfg.ApiKey, cfg.Model, system, user, onChunk, ct),
        _ => StreamAnthropicAsync(cfg.BaseUrl, cfg.ApiKey, cfg.Model, system, user, useBearer: false, onChunk, ct),
    };

    private async Task<string> DispatchMagpieAsync(ProviderConfig cfg, string system, string user, Action? onThinking, Action<string> onChunk, CancellationToken ct)
    {
        var key = cfg.ApiKey.Length == 0 ? "magpie" : cfg.ApiKey;
        try
        {
            return await StreamOpenAIAdaptiveAsync(cfg.BaseUrl, key, cfg.Model, system, user, true, onThinking, onChunk, ct).ConfigureAwait(false);
        }
        catch (Exception) when (!ct.IsCancellationRequested && cfg.FallbackUrl != cfg.BaseUrl && !cfg.HasCustomMagpieOverride)
        {
            // The LAN address can change under us (Wi-Fi switch, VPN): the loopback one cannot.
            return await StreamOpenAIAdaptiveAsync(cfg.FallbackUrl, key, cfg.Model, system, user, true, onThinking, onChunk, ct).ConfigureAwait(false);
        }
    }

    // ---------------------------------------------------------------- OpenAI-compatible (+ Magpie)

    private async Task<string> StreamOpenAIAdaptiveAsync(string baseUrl, string apiKey, string model, string system, string user, bool direct, Action? onThinking, Action<string> onChunk, CancellationToken ct)
    {
        var signature = $"openai|{baseUrl}|{model}";
        if (_plainOnly.ContainsKey(signature))
        {
            return await StreamOpenAIOnceAsync(baseUrl, apiKey, model, system, user, direct, false, onThinking, onChunk, ct).ConfigureAwait(false);
        }
        try
        {
            return await StreamOpenAIOnceAsync(baseUrl, apiKey, model, system, user, direct, true, onThinking, onChunk, ct).ConfigureAwait(false);
        }
        catch (ApiException e) when (e.StatusCode is 400 or 422)
        {
            _plainOnly[signature] = true;
            return await StreamOpenAIOnceAsync(baseUrl, apiKey, model, system, user, direct, false, onThinking, onChunk, ct).ConfigureAwait(false);
        }
    }

    private async Task<string> StreamOpenAIOnceAsync(string baseUrl, string apiKey, string model, string system, string user, bool direct, bool fastHints, Action? onThinking, Action<string> onChunk, CancellationToken ct)
    {
        var url = NormalizeOpenAIUrl(baseUrl) ?? throw ApiException.InvalidUrl(baseUrl);
        var payload = new JsonObject
        {
            ["model"] = model,
            ["stream"] = true,
            ["temperature"] = 0.1,
            ["messages"] = new JsonArray(
                new JsonObject { ["role"] = "system", ["content"] = system },
                new JsonObject { ["role"] = "user", ["content"] = user }),
        };
        if (fastHints)
        {
            var lower = model.ToLowerInvariant();
            if (lower.Contains("qwen3") || lower.Contains("qwq"))
            {
                payload["chat_template_kwargs"] = new JsonObject { ["enable_thinking"] = false };
                payload["enable_thinking"] = false;
            }
            else
            {
                payload["reasoning_effort"] = "low";
            }
        }
        using var request = Post(url, payload);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        await using var stream = await OpenAsync(direct ? _direct : _proxied, request, direct, ct).ConfigureAwait(false);
        if (stream.Status >= 400) throw ApiException.Http(stream.Status, ExtractReadableError(await stream.ReadErrorBodyAsync().ConfigureAwait(false)));

        var acc = new StringBuilder();
        var rawLines = new List<string>();
        var notifiedThinking = false;
        while (await stream.ReadLineAsync().ConfigureAwait(false) is { } line)
        {
            var trimmed = line.Trim();
            if (trimmed.Length == 0) continue;
            rawLines.Add(trimmed);
            if (!trimmed.StartsWith("data:", StringComparison.Ordinal)) continue;
            var data = trimmed[5..].Trim();
            if (data == "[DONE]") break;
            if (ParseObject(data)?["choices"] is not JsonArray { Count: > 0 } choices || choices[0] is not JsonObject first) continue;
            if (first["delta"] is JsonObject delta)
            {
                if (Str(delta["content"]) is { Length: > 0 } content)
                {
                    acc.Append(content);
                    onChunk(acc.ToString());
                }
                else if ((Str(delta["reasoning_content"]) ?? Str(delta["reasoning"])) is { Length: > 0 } && !notifiedThinking)
                {
                    notifiedThinking = true;
                    onThinking?.Invoke();
                }
            }
            else if (first["message"] is JsonObject message && Str(message["content"]) is { Length: > 0 } whole)
            {
                acc.Append(whole);
                onChunk(acc.ToString());
            }
        }
        if (acc.Length == 0 && rawLines.Count > 0 && ParseObject(string.Join("\n", rawLines)) is { } json)
        {
            // A server that ignored stream=true and answered with one plain JSON body.
            if (json["choices"] is JsonArray { Count: > 0 } choices && Str(Get(Get(choices[0], "message"), "content")) is { } content)
            {
                acc.Append(content);
                onChunk(content);
            }
            else if (json["error"] is { } error)
            {
                throw ApiException.Http(stream.Status, error.ToJsonString(Compact));
            }
        }
        return Finish(acc.ToString(), onChunk);
    }

    // ---------------------------------------------------------------- Gemini

    private async Task<string> StreamGeminiAdaptiveAsync(string baseUrl, string apiKey, string model, string system, string user, Action<string> onChunk, CancellationToken ct)
    {
        var signature = $"gemini|{baseUrl}|{model}";
        var zeroThinking = model.Contains("flash", StringComparison.OrdinalIgnoreCase) && !_plainOnly.ContainsKey(signature);
        if (!zeroThinking) return await StreamGeminiOnceAsync(baseUrl, apiKey, model, system, user, false, onChunk, ct).ConfigureAwait(false);
        try
        {
            return await StreamGeminiOnceAsync(baseUrl, apiKey, model, system, user, true, onChunk, ct).ConfigureAwait(false);
        }
        catch (ApiException e) when (e.StatusCode == 400)
        {
            _plainOnly[signature] = true;
            return await StreamGeminiOnceAsync(baseUrl, apiKey, model, system, user, false, onChunk, ct).ConfigureAwait(false);
        }
    }

    private async Task<string> StreamGeminiOnceAsync(string baseUrl, string apiKey, string model, string system, string user, bool zeroThinking, Action<string> onChunk, CancellationToken ct)
    {
        var url = NormalizeGeminiUrl(baseUrl, model) ?? throw ApiException.InvalidUrl(baseUrl);
        var generation = new JsonObject { ["temperature"] = 0.1 };
        if (zeroThinking) generation["thinkingConfig"] = new JsonObject { ["thinkingBudget"] = 0 };
        var payload = new JsonObject
        {
            ["systemInstruction"] = new JsonObject { ["parts"] = new JsonArray(new JsonObject { ["text"] = system }) },
            ["contents"] = new JsonArray(new JsonObject
            {
                ["role"] = "user",
                ["parts"] = new JsonArray(new JsonObject { ["text"] = user }),
            }),
            ["generationConfig"] = generation,
        };
        using var request = Post(url, payload);
        request.Headers.Add("x-goog-api-key", apiKey);
        await using var stream = await OpenAsync(_proxied, request, false, ct).ConfigureAwait(false);
        if (stream.Status >= 400) throw ApiException.Http(stream.Status, ExtractReadableError(await stream.ReadErrorBodyAsync().ConfigureAwait(false)));

        var acc = new StringBuilder();
        while (await stream.ReadLineAsync().ConfigureAwait(false) is { } line)
        {
            var trimmed = line.Trim();
            if (!trimmed.StartsWith("data:", StringComparison.Ordinal)) continue;
            var data = trimmed[5..].Trim();
            if (data == "[DONE]") break;
            if (ParseObject(data)?["candidates"] is not JsonArray { Count: > 0 } candidates
                || Get(Get(candidates[0], "content"), "parts") is not JsonArray parts) continue;
            foreach (var part in parts)
            {
                if (Get(part, "thought") is JsonValue thought && thought.TryGetValue<bool>(out var isThought) && isThought) continue;
                if (Str(Get(part, "text")) is { Length: > 0 } text)
                {
                    acc.Append(text);
                    onChunk(acc.ToString());
                }
            }
        }
        return Finish(acc.ToString(), onChunk);
    }

    // ---------------------------------------------------------------- Anthropic

    private async Task<string> StreamAnthropicAsync(string baseUrl, string apiKey, string model, string system, string user, bool useBearer, Action<string> onChunk, CancellationToken ct)
    {
        var url = NormalizeAnthropicUrl(baseUrl) ?? throw ApiException.InvalidUrl(baseUrl);
        var payload = new JsonObject
        {
            ["model"] = model,
            ["max_tokens"] = 2048,
            ["temperature"] = 0.1,
            ["stream"] = true,
            ["system"] = system,
            ["messages"] = new JsonArray(new JsonObject { ["role"] = "user", ["content"] = user }),
        };
        using var request = Post(url, payload);
        request.Headers.Add("anthropic-version", "2023-06-01");
        if (useBearer) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        else request.Headers.Add("x-api-key", apiKey);

        var stream = await OpenAsync(_proxied, request, false, ct).ConfigureAwait(false);
        await using (stream.ConfigureAwait(false))
        {
            if (stream.Status == 401 && !useBearer && !string.Equals(url.Host, "api.anthropic.com", StringComparison.OrdinalIgnoreCase))
            {
                // Relays that proxy Claude often want a Bearer token instead of x-api-key.
                await stream.DisposeAsync().ConfigureAwait(false);
                return await StreamAnthropicAsync(baseUrl, apiKey, model, system, user, true, onChunk, ct).ConfigureAwait(false);
            }
            if (stream.Status >= 400) throw ApiException.Http(stream.Status, ExtractReadableError(await stream.ReadErrorBodyAsync().ConfigureAwait(false)));

            var acc = new StringBuilder();
            var rawLines = new List<string>();
            while (await stream.ReadLineAsync().ConfigureAwait(false) is { } line)
            {
                var trimmed = line.Trim();
                if (trimmed.Length == 0) continue;
                rawLines.Add(trimmed);
                if (!trimmed.StartsWith("data:", StringComparison.Ordinal)) continue;
                var data = trimmed[5..].Trim();
                if (data == "[DONE]") break;
                if (ParseObject(data) is not { } json) continue;
                var type = Str(json["type"]);
                if (type == "content_block_delta" && Str(Get(json["delta"], "text")) is { Length: > 0 } text)
                {
                    acc.Append(text);
                    onChunk(acc.ToString());
                }
                else if (type == "error" && Str(Get(json["error"], "message")) is { } message)
                {
                    throw ApiException.Http(stream.Status, message);
                }
            }
            if (acc.Length == 0 && rawLines.Count > 0 && ParseObject(string.Join("\n", rawLines))?["content"] is JsonArray content)
            {
                foreach (var item in content)
                {
                    if (Str(Get(item, "text")) is { } text) acc.Append(text);
                }
                if (acc.Length > 0) onChunk(acc.ToString());
            }
            return Finish(acc.ToString(), onChunk);
        }
    }

    // ---------------------------------------------------------------- prewarm

    /// Opens the connection ahead of the first request. For Magpie it also returns the gateway's
    /// free / fast models (curated like the macOS app), or null.
    public async Task<IReadOnlyList<string>?> PrewarmAsync(ProviderConfig cfg, CancellationToken ct = default)
    {
        var baseUrl = cfg.BaseUrl.Trim().TrimEnd('/');
        if (baseUrl.Length == 0) return null;
        try
        {
            if (cfg.Provider == ApiProvider.Magpie)
            {
                var endpoint = baseUrl.EndsWith("/v1", StringComparison.Ordinal) ? $"{baseUrl}/models" : $"{baseUrl}/v1/models";
                if (!Uri.TryCreate(endpoint, UriKind.Absolute, out var uri)) return null;
                using var request = new HttpRequestMessage(HttpMethod.Get, uri);
                if (cfg.ApiKey.Length > 0) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", cfg.ApiKey);
                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
                timeout.CancelAfter(TimeSpan.FromSeconds(3));
                using var response = await _direct.SendAsync(request, timeout.Token).ConfigureAwait(false);
                if (response.StatusCode != HttpStatusCode.OK) return null;
                var json = ParseObject(await response.Content.ReadAsStringAsync(timeout.Token).ConfigureAwait(false));
                if (json?["data"] is not JsonArray data) return null;
                var ids = data.Select(m => Str(Get(m, "id"))).OfType<string>().ToList();
                var free = ids.Where(id => id.Contains("free", StringComparison.OrdinalIgnoreCase)).Order(StringComparer.Ordinal);
                var fastAuto = ids.Where(id => !id.Contains("free", StringComparison.OrdinalIgnoreCase) && id.StartsWith("auto/", StringComparison.Ordinal)
                    && (id.Contains("flash", StringComparison.OrdinalIgnoreCase) || id.Contains("hydrogen", StringComparison.OrdinalIgnoreCase))).Order(StringComparer.Ordinal);
                var curated = new List<string> { MagpieDiscovery.DefaultModel };
                foreach (var id in free.Concat(fastAuto)) if (!curated.Contains(id)) curated.Add(id);
                return curated.Take(12).ToList();
            }
            if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var root)) return null;
            using var head = new HttpRequestMessage(HttpMethod.Head, new Uri($"{root.Scheme}://{root.Authority}"));
            using var headTimeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
            headTimeout.CancelAfter(TimeSpan.FromSeconds(4));
            using var _ = await _proxied.SendAsync(head, headTimeout.Token).ConfigureAwait(false);
        }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException or JsonException)
        {
        }
        return null;
    }

    // ---------------------------------------------------------------- helpers

    private sealed class StreamSession : IAsyncDisposable
    {
        private readonly HttpResponseMessage _response;
        private readonly StreamReader _reader;
        private readonly CancellationTokenSource _life, _reads;
        private readonly TimeSpan _idle;
        private readonly CancellationToken _outer;
        private bool _disposed;

        public StreamSession(HttpResponseMessage response, Stream body, CancellationTokenSource life, CancellationTokenSource reads, TimeSpan idle, CancellationToken outer)
        {
            _response = response;
            _reader = new StreamReader(body, Encoding.UTF8);
            _life = life;
            _reads = reads;
            _idle = idle;
            _outer = outer;
        }

        public int Status => (int)_response.StatusCode;

        /// Fails when no byte arrives for the idle timeout (60 s, 45 s for local nodes).
        public async Task<string?> ReadLineAsync()
        {
            _reads.CancelAfter(_idle);
            try
            {
                return await _reader.ReadLineAsync(_reads.Token).ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (!_outer.IsCancellationRequested)
            {
                throw ApiException.Timeout();
            }
            catch (IOException e) when (!_outer.IsCancellationRequested)
            {
                throw ApiException.Network(e.Message);
            }
        }

        public async Task<string> ReadErrorBodyAsync()
        {
            var buffer = new char[16_384];
            var total = 0;
            try
            {
                while (total < buffer.Length)
                {
                    var n = await _reader.ReadAsync(buffer.AsMemory(total), _reads.Token).ConfigureAwait(false);
                    if (n == 0) break;
                    total += n;
                }
            }
            catch (Exception e) when (e is IOException or OperationCanceledException)
            {
            }
            return new string(buffer, 0, total);
        }

        public ValueTask DisposeAsync()
        {
            if (_disposed) return ValueTask.CompletedTask;
            _disposed = true;
            _reader.Dispose();
            _response.Dispose();
            _reads.Dispose();
            _life.Dispose();
            return ValueTask.CompletedTask;
        }
    }

    private static async Task<StreamSession> OpenAsync(HttpClient client, HttpRequestMessage request, bool direct, CancellationToken ct)
    {
        var idle = direct ? DirectIdle : ProxiedIdle;
        var life = CancellationTokenSource.CreateLinkedTokenSource(ct);
        life.CancelAfter(direct ? DirectTotal : ProxiedTotal);
        var reads = CancellationTokenSource.CreateLinkedTokenSource(life.Token);
        reads.CancelAfter(idle);
        try
        {
            var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, reads.Token).ConfigureAwait(false);
            var body = await response.Content.ReadAsStreamAsync(reads.Token).ConfigureAwait(false);
            return new StreamSession(response, body, life, reads, idle, ct);
        }
        catch (Exception e)
        {
            reads.Dispose();
            life.Dispose();
            if (e is OperationCanceledException && !ct.IsCancellationRequested) throw ApiException.Timeout();
            if (e is HttpRequestException http) throw ApiException.Network(http.InnerException?.Message ?? http.Message);
            throw;
        }
    }

    private static HttpRequestMessage Post(Uri url, JsonObject payload) => new(HttpMethod.Post, url)
    {
        Content = new StringContent(payload.ToJsonString(Compact), Encoding.UTF8, "application/json"),
    };

    private static string Finish(string accumulated, Action<string> onChunk)
    {
        var cleaned = OutputCleaner.Clean(accumulated);
        if (cleaned.Length == 0) throw ApiException.Empty();
        if (cleaned != accumulated) onChunk(cleaned);
        return cleaned;
    }

    private static JsonObject? ParseObject(string text)
    {
        try { return JsonNode.Parse(text) as JsonObject; }
        catch (JsonException) { return null; }
    }

    /// Indexing a JsonNode that is not an object throws; servers do send odd shapes.
    private static JsonNode? Get(JsonNode? node, string key) => node is JsonObject obj ? obj[key] : null;

    private static string? Str(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<string>(out var s) ? s : null;

    internal static string ExtractReadableError(string raw)
    {
        if (ParseObject(raw) is { } json)
        {
            if (Str(Get(json["error"], "message")) is { } nested) return nested;
            if (Str(json["error"]) is { } flat) return flat;
            if (Str(json["message"]) is { } message) return message;
        }
        var trimmed = raw.Trim();
        return trimmed.Length == 0 ? "未知服务端错误" : (trimmed.Length > 240 ? trimmed[..240] : trimmed);
    }

    internal static bool IsLocalBaseUrl(string raw)
    {
        if (!Uri.TryCreate(raw.Trim(), UriKind.Absolute, out var uri)) return false;
        var host = uri.Host.ToLowerInvariant().Trim('[', ']');
        if (host is "localhost" or "::1") return true;
        var parts = host.Split('.');
        if (parts.Length != 4 || !parts.All(p => int.TryParse(p, out var n) && n is >= 0 and <= 255)) return false;
        var a = int.Parse(parts[0]);
        var b = int.Parse(parts[1]);
        return a switch
        {
            127 or 10 => true,
            172 => b is >= 16 and <= 31,
            192 => b == 168,
            _ => false,
        };
    }

    internal static Uri? NormalizeOpenAIUrl(string raw)
    {
        var s = raw.Trim();
        if (s.Length == 0) s = ApiProvider.OpenAICompatible.DefaultBaseUrl();
        s = s.TrimEnd('/');
        if (s.EndsWith("/chat/completions", StringComparison.Ordinal)) { }
        else if (s.EndsWith("/v1", StringComparison.Ordinal) || s.EndsWith("/v1beta/openai", StringComparison.Ordinal)) s += "/chat/completions";
        else s += "/v1/chat/completions";
        return Uri.TryCreate(s, UriKind.Absolute, out var uri) ? uri : null;
    }

    internal static Uri? NormalizeGeminiUrl(string raw, string model)
    {
        var s = raw.Trim();
        if (s.Length == 0) s = ApiProvider.Gemini.DefaultBaseUrl();
        s = s.TrimEnd('/');
        var encodedModel = string.Join("/", model.Split('/').Select(Uri.EscapeDataString));
        var endpoint = s.EndsWith("/v1beta", StringComparison.Ordinal) || s.EndsWith("/v1", StringComparison.Ordinal)
            ? $"{s}/models/{encodedModel}:streamGenerateContent?alt=sse"
            : $"{s}/v1beta/models/{encodedModel}:streamGenerateContent?alt=sse";
        return Uri.TryCreate(endpoint, UriKind.Absolute, out var uri) ? uri : null;
    }

    internal static Uri? NormalizeAnthropicUrl(string raw)
    {
        var s = raw.Trim();
        if (s.Length == 0) s = ApiProvider.Anthropic.DefaultBaseUrl();
        s = s.TrimEnd('/');
        if (s.EndsWith("/v1/messages", StringComparison.Ordinal) || s.EndsWith("/messages", StringComparison.Ordinal)) { }
        else if (s.EndsWith("/v1", StringComparison.Ordinal)) s += "/messages";
        else s += "/v1/messages";
        return Uri.TryCreate(s, UriKind.Absolute, out var uri) ? uri : null;
    }
}

/// 80-entry LRU of finished translations (same as macOS).
internal sealed class TranslationCache(int capacity)
{
    private readonly Dictionary<string, LinkedListNode<(string Key, string Value)>> _map = new();
    private readonly LinkedList<(string Key, string Value)> _order = new();
    private readonly object _gate = new();

    public bool TryGet(string key, out string value)
    {
        lock (_gate)
        {
            if (_map.TryGetValue(key, out var node))
            {
                value = node.Value.Value;
                return true;
            }
        }
        value = "";
        return false;
    }

    public void Set(string key, string value)
    {
        lock (_gate)
        {
            if (_map.TryGetValue(key, out var existing))
            {
                existing.Value = (key, value);
                return;
            }
            _map[key] = _order.AddLast((key, value));
            if (_map.Count > capacity)
            {
                var oldest = _order.First!;
                _order.RemoveFirst();
                _map.Remove(oldest.Value.Key);
            }
        }
    }
}
