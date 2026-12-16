using System.Diagnostics;
using System.Net;
using System.Text;
using PromptEN.Core;

namespace PromptEN.Core.Tests;

public class ApiClientTests
{
    private static readonly ResolvedLanguagePair ZhToEn = new(AppLanguage.ZhHans, AppLanguage.EnUS, "");

    private sealed class FakeServer(Func<int, HttpRequestMessage, string, CancellationToken, Task<HttpResponseMessage>> respond) : HttpMessageHandler
    {
        public readonly List<(HttpRequestMessage Request, string Body)> Requests = [];
        private int _count;

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            var body = request.Content is null ? "" : await request.Content.ReadAsStringAsync(ct);
            int n;
            lock (Requests)
            {
                Requests.Add((request, body));
                n = ++_count;
            }
            return await respond(n, request, body, ct);
        }
    }

    private static HttpResponseMessage Sse(params string[] events) => new(HttpStatusCode.OK)
    {
        Content = new StringContent(string.Concat(events.Select(e => $"data: {e}\n\n")), Encoding.UTF8, "text/event-stream"),
    };

    private static string OpenAIDelta(string text) =>
        "{\"choices\":[{\"delta\":{\"content\":" + System.Text.Json.JsonSerializer.Serialize(text) + "}}]}";

    private static HttpResponseMessage Status(HttpStatusCode code, string body) => new(code) { Content = new StringContent(body) };

    private static ProviderConfig Config(ApiProvider provider = ApiProvider.OpenAICompatible, string baseUrl = "http://relay.test/v1", bool hedge = false) =>
        new(provider, baseUrl, "http://127.0.0.1:3425/v1", false, "sk-test", "test-model", TranslationMode.Precise, TargetAgent.Universal, hedge);

    private static ApiClient Client(FakeServer server) => new(server, server) { RetryDelay = TimeSpan.FromMilliseconds(5) };

    [Fact]
    public async Task StreamsOpenAIDeltasAndReportsEveryPrefix()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Sse(OpenAIDelta("Check "), OpenAIDelta("the logs."), "[DONE]")));
        var chunks = new List<string>();
        var result = await Client(server).StreamTranslateAsync("检查日志", ZhToEn, Config(), chunks.Add);
        Assert.Equal("Check the logs.", result);
        Assert.Equal(["Check ", "Check the logs."], chunks);
        var (request, body) = Assert.Single(server.Requests);
        Assert.Equal("http://relay.test/v1/chat/completions", request.RequestUri!.ToString());
        Assert.Equal("Bearer", request.Headers.Authorization!.Scheme);
        Assert.Contains("\"stream\":true", body);
        Assert.Contains("\"reasoning_effort\":\"low\"", body);
        Assert.Contains("<source_text>检查日志</source_text>", body);
    }

    [Fact]
    public async Task DropsReasoningHintsForModelsThatRejectThem()
    {
        var server = new FakeServer((_, _, body, _) => Task.FromResult(body.Contains("reasoning_effort")
            ? Status(HttpStatusCode.BadRequest, "{\"error\":{\"message\":\"unknown field\"}}")
            : Sse(OpenAIDelta("ok"))));
        var client = Client(server);
        Assert.Equal("ok", await client.StreamTranslateAsync("一", ZhToEn, Config(), _ => { }));
        Assert.Equal(2, server.Requests.Count);
        Assert.Equal("ok", await client.StreamTranslateAsync("二", ZhToEn, Config(), _ => { }));
        Assert.Equal(3, server.Requests.Count); // remembered: no second rejected attempt
    }

    [Fact]
    public async Task QwenGetsTheThinkingSwitchInstead()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Sse(OpenAIDelta("ok"))));
        await Client(server).StreamTranslateAsync("一", ZhToEn, Config() with { Model = "Qwen3-32B" }, _ => { });
        Assert.Contains("\"enable_thinking\":false", server.Requests[0].Body);
        Assert.DoesNotContain("reasoning_effort", server.Requests[0].Body);
    }

    [Fact]
    public async Task RetriesOnceAfterRateLimit()
    {
        var server = new FakeServer((n, _, _, _) => Task.FromResult(n == 1 ? Status((HttpStatusCode)429, "slow down") : Sse(OpenAIDelta("done"))));
        Assert.Equal("done", await Client(server).StreamTranslateAsync("一", ZhToEn, Config(), _ => { }));
        Assert.Equal(2, server.Requests.Count);
    }

    [Fact]
    public async Task ReadableErrorsCarryTheStatus()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Status(HttpStatusCode.Unauthorized, "{\"error\":{\"message\":\"bad key\"}}")));
        var e = await Assert.ThrowsAsync<ApiException>(() => Client(server).StreamTranslateAsync("一", ZhToEn, Config(), _ => { }));
        Assert.Equal(401, e.StatusCode);
        Assert.Equal("请求失败 (HTTP 401)：bad key", e.Message);
    }

    [Fact]
    public async Task MissingKeyFailsBeforeAnyRequest()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Sse(OpenAIDelta("x"))));
        var e = await Assert.ThrowsAsync<ApiException>(() => Client(server).StreamTranslateAsync("一", ZhToEn, Config() with { ApiKey = "" }, _ => { }));
        Assert.Contains("自定义中转/OpenAI", e.Message);
        Assert.Empty(server.Requests);
    }

    [Fact]
    public async Task AcceptsServersThatIgnoreStreaming()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Status(HttpStatusCode.OK, "{\"choices\":[{\"message\":{\"content\":\"Plain answer\"}}]}")));
        Assert.Equal("Plain answer", await Client(server).StreamTranslateAsync("一", ZhToEn, Config(), _ => { }));
    }

    [Fact]
    public async Task CleansReasoningAndChatterFromTheResult()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Sse(OpenAIDelta("<think>hmm</think>Translation: \"Run the tests.\""))));
        Assert.Equal("Run the tests.", await Client(server).StreamTranslateAsync("跑一下测试", ZhToEn, Config(), _ => { }));
    }

    [Fact]
    public async Task CachesFinishedTranslations()
    {
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Sse(OpenAIDelta("cached"))));
        var client = Client(server);
        await client.StreamTranslateAsync("一", ZhToEn, Config(), _ => { });
        var chunks = new List<string>();
        Assert.Equal("cached", await client.StreamTranslateAsync("一", ZhToEn, Config(), chunks.Add));
        Assert.Single(server.Requests);
        Assert.Equal(["cached"], chunks);
        // Speech input uses a different prompt, so it is a different cache entry.
        await client.StreamTranslateAsync("一", ZhToEn, Config(), _ => { }, spoken: true);
        Assert.Equal(2, server.Requests.Count);
        Assert.Contains("speech-to-text", server.Requests[1].Body);
    }

    [Fact]
    public async Task HedgeRequestWinsWhenThePrimaryStalls()
    {
        var server = new FakeServer(async (n, _, _, ct) =>
        {
            if (n == 1) await Task.Delay(TimeSpan.FromSeconds(10), ct);
            return Sse(OpenAIDelta(n == 1 ? "slow" : "fast"));
        });
        var client = new ApiClient(server, server) { HedgeDelay = TimeSpan.FromMilliseconds(80) };
        var watch = Stopwatch.StartNew();
        Assert.Equal("fast", await client.StreamTranslateAsync("一", ZhToEn, Config(hedge: true), _ => { }));
        Assert.True(watch.Elapsed < TimeSpan.FromSeconds(3), $"took {watch.Elapsed}");
        Assert.Equal(2, server.Requests.Count);
    }

    [Fact]
    public async Task MagpieFallsBackToLoopback()
    {
        var server = new FakeServer((_, request, _, _) => Task.FromResult(request.RequestUri!.Host == "127.0.0.1"
            ? Sse(OpenAIDelta("via loopback"))
            : throw new HttpRequestException("no route to host")));
        var cfg = Config(ApiProvider.Magpie, "http://10.9.9.9:3425/v1") with { ApiKey = "" };
        Assert.Equal("via loopback", await Client(server).StreamTranslateAsync("一", ZhToEn, cfg, _ => { }));
        Assert.Equal("Bearer magpie", server.Requests[^1].Request.Headers.Authorization!.ToString());
    }

    [Fact]
    public async Task AnthropicRelayRetriesWithBearerAuth()
    {
        var server = new FakeServer((_, request, _, _) => Task.FromResult(request.Headers.Authorization is null
            ? Status(HttpStatusCode.Unauthorized, "{\"error\":{\"message\":\"use bearer\"}}")
            : Sse("{\"type\":\"content_block_delta\",\"delta\":{\"text\":\"Hi\"}}", "{\"type\":\"message_stop\"}")));
        var cfg = Config(ApiProvider.Anthropic, "https://relay.test");
        Assert.Equal("Hi", await Client(server).StreamTranslateAsync("你好", ZhToEn, cfg, _ => { }));
        Assert.Equal(2, server.Requests.Count);
        Assert.True(server.Requests[0].Request.Headers.Contains("x-api-key"));
        Assert.Equal("https://relay.test/v1/messages", server.Requests[0].Request.RequestUri!.ToString());
        Assert.Contains("\"max_tokens\":2048", server.Requests[0].Body);
    }

    [Fact]
    public async Task GeminiSkipsThoughtParts()
    {
        const string chunk = "{\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"thinking...\",\"thought\":true},{\"text\":\"Answer\"}]}}]}";
        var server = new FakeServer((_, _, _, _) => Task.FromResult(Sse(chunk)));
        var cfg = Config(ApiProvider.Gemini, "") with { Model = "gemini-2.5-flash" };
        Assert.Equal("Answer", await Client(server).StreamTranslateAsync("你好", ZhToEn, cfg, _ => { }));
        var (request, body) = server.Requests[0];
        Assert.True(request.Headers.Contains("x-goog-api-key"));
        Assert.Contains("\"thinkingBudget\":0", body);
    }

    [Fact]
    public async Task CancellationStopsTheRequest()
    {
        var server = new FakeServer(async (_, _, _, ct) =>
        {
            await Task.Delay(TimeSpan.FromSeconds(10), ct);
            return Sse(OpenAIDelta("late"));
        });
        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(100));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() =>
            Client(server).StreamTranslateAsync("一", ZhToEn, Config(hedge: true), _ => { }, ct: cts.Token));
    }
}
