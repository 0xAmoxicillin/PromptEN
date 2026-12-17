using PromptEN.Core;

namespace PromptEN.Core.Tests;

public class ReplaceAndMagpieTests
{
    [Theory]
    [InlineData("│ > 帮我看看这个函数 │", "帮我看看这个函数")]
    [InlineData("╭────────╮\n│ > 先别改代码 │\n│   只看日志   │\n╰────────╯", "先别改代码\n只看日志")]
    [InlineData("› 修复失败的测试", "修复失败的测试")]
    [InlineData("❯ 部署到预发", "部署到预发")]
    [InlineData("普通文本", "普通文本")]
    public void CleansWhatATerminalSelectionDragsAlong(string raw, string expected) =>
        Assert.Equal(expected, ReplaceLogic.CleanTerminalSelection(raw));

    [Theory]
    [InlineData("帮我检查一下登录接口为什么返回500错误", 20)]
    [InlineData("  先别改代码  \n", 5)]
    [InlineData("👍🏽 好的", 4)]
    [InlineData("a\r\nb", 3)]
    public void CountsCharactersTheWayBackspaceDoes(string original, int expected) =>
        Assert.Equal(expected, ReplaceLogic.DeleteCount(original));

    [Theory]
    [InlineData("WindowsTerminal", true)]
    [InlineData("windowsterminal", true)]
    [InlineData("pwsh", true)]
    [InlineData("notepad", false)]
    [InlineData(null, false)]
    public void KnowsTerminals(string? process, bool expected) =>
        Assert.Equal(expected, ReplaceLogic.IsTerminal(process));

    [Fact]
    public void KnowsEditorsWithTerminals()
    {
        Assert.True(ReplaceLogic.IsCodeEditor("Code"));
        Assert.True(ReplaceLogic.IsCodeEditor("Cursor"));
        Assert.False(ReplaceLogic.IsCodeEditor("WINWORD"));
    }

    [Fact]
    public void RecognisesVsCodeForksByTheirInstallFolder()
    {
        var dir = Directory.CreateTempSubdirectory("vscode").FullName;
        try
        {
            var other = Directory.CreateDirectory(Path.Combine(dir, "plain")).FullName;
            Directory.CreateDirectory(Path.Combine(dir, "resources", "app", "out", "vs", "workbench"));
            Assert.True(ReplaceLogic.IsCodeEditor("Trae CN", Path.Combine(dir, "Trae CN.exe")));
            Assert.False(ReplaceLogic.IsCodeEditor("notepad", Path.Combine(other, "notepad.exe")));
            Assert.False(ReplaceLogic.IsCodeEditor("notepad", null));
        }
        finally
        {
            Directory.Delete(dir, recursive: true);
        }
    }

    [Fact]
    public void TextAlreadyInTheTargetIsNeverReplaced()
    {
        var pair = new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, "");
        Assert.True(ReplaceLogic.IsAlreadyInTarget("Race conditions only show up under load.", pair));
        Assert.False(ReplaceLogic.IsAlreadyInTarget("帮我检查一下登录接口", pair));
    }

    [Fact]
    public void ReadsMagpieGatewayAndCallerKeys()
    {
        var dir = Directory.CreateTempSubdirectory("magpie").FullName;
        try
        {
            Assert.Equal((MagpieDiscovery.DefaultPort, false), MagpieDiscovery.ReadGatewayPort(dir));
            Assert.Null(MagpieDiscovery.ReadCallerSecret(dir));

            File.WriteAllText(Path.Combine(dir, "gateway.json"), "{\"addr\": \"0.0.0.0:4567\"}");
            File.WriteAllText(Path.Combine(dir, "caller-keys.json"),
                "[{\"name\": \"local\", \"secret\": \"first\"}, {\"lan\": true, \"secret\": \"lan-key\"}]");
            Assert.Equal((4567, true), MagpieDiscovery.ReadGatewayPort(dir));
            Assert.Equal("lan-key", MagpieDiscovery.ReadCallerSecret(dir));

            File.WriteAllText(Path.Combine(dir, "caller-keys.json"), "[{\"secret\": \"first\"}]");
            Assert.Equal("first", MagpieDiscovery.ReadCallerSecret(dir));

            File.WriteAllText(Path.Combine(dir, "gateway.json"), "{\"addr\": \"no-port\"}");
            Assert.Equal((MagpieDiscovery.DefaultPort, true), MagpieDiscovery.ReadGatewayPort(dir));

            File.WriteAllText(Path.Combine(dir, "gateway.json"), "not json");
            Assert.Equal((MagpieDiscovery.DefaultPort, false), MagpieDiscovery.ReadGatewayPort(dir));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void EndpointUrlsAreBuiltTheMacWay()
    {
        Assert.Equal("http://10.0.0.5:3425/v1", new MagpieEndpointInfo("10.0.0.5", 3425, "k", true).DynamicBaseUrl);
        Assert.Equal("http://127.0.0.1:3425/v1", new MagpieEndpointInfo(null, 3425, "k", true).DynamicBaseUrl);
        Assert.Equal("https://api.openai.com/v1/chat/completions", ApiClient.NormalizeOpenAIUrl("")!.ToString());
        Assert.Equal("http://relay.test/v1/chat/completions", ApiClient.NormalizeOpenAIUrl("http://relay.test/")!.ToString());
        Assert.Equal("http://relay.test/v1/chat/completions", ApiClient.NormalizeOpenAIUrl("http://relay.test/v1")!.ToString());
        Assert.Equal("http://relay.test/x/chat/completions", ApiClient.NormalizeOpenAIUrl("http://relay.test/x/chat/completions")!.ToString());
        Assert.Equal("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse",
            ApiClient.NormalizeGeminiUrl("", "gemini-2.5-flash")!.ToString());
        Assert.Equal("https://api.anthropic.com/v1/messages", ApiClient.NormalizeAnthropicUrl("")!.ToString());
        Assert.Equal("http://relay.test/v1/messages", ApiClient.NormalizeAnthropicUrl("http://relay.test/v1")!.ToString());
    }

    [Theory]
    [InlineData("http://localhost:3425/v1", true)]
    [InlineData("http://127.0.0.1:3425/v1", true)]
    [InlineData("http://192.168.1.9:3425/v1", true)]
    [InlineData("http://172.20.0.2/v1", true)]
    [InlineData("http://172.40.0.2/v1", false)]
    [InlineData("https://api.openai.com/v1", false)]
    public void LocalHostsSkipTheProxy(string url, bool expected) =>
        Assert.Equal(expected, ApiClient.IsLocalBaseUrl(url));

    [Theory]
    [InlineData("{\"error\": {\"message\": \"bad key\"}}", "bad key")]
    [InlineData("{\"error\": \"quota\"}", "quota")]
    [InlineData("{\"message\": \"nope\"}", "nope")]
    [InlineData("", "未知服务端错误")]
    [InlineData("<html>502</html>", "<html>502</html>")]
    public void ExtractsReadableErrors(string body, string expected) =>
        Assert.Equal(expected, ApiClient.ExtractReadableError(body));
}
