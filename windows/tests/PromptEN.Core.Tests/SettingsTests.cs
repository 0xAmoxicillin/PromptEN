using System.Text;
using PromptEN.Core;

namespace PromptEN.Core.Tests;

/// Touches the static protector, so it never runs in parallel with itself.
[Collection("static-settings")]
public class SettingsTests
{
    private sealed class FakeProtector : ISecretProtector
    {
        public string Protect(string plain) => "enc:" + Convert.ToBase64String(Encoding.UTF8.GetBytes(plain));
        public string Unprotect(string stored) => Encoding.UTF8.GetString(Convert.FromBase64String(stored[4..]));
    }

    [Fact]
    public void DefaultsMatchTheMacApp()
    {
        var s = new AppSettings();
        Assert.Equal(ApiProvider.Magpie, s.Provider);
        Assert.Equal(AppLanguage.Auto, s.SourceLanguage);
        Assert.Equal(AppLanguage.SmartAuto, s.TargetLanguage);
        Assert.Equal(TranslationMode.Precise, s.Mode);
        Assert.True(s.ReplaceOriginalOnQuickTranslate);
        Assert.True(s.VoiceTranslateBeforeInsert);
        Assert.True(s.IsConfigured); // Magpie needs no key
        Assert.Equal("auto/hy4flash-free", s.ActiveModel);
        Assert.Equal("ctrl_alt_s", s.ScreenshotHotkey);
        Assert.Equal("right_ctrl", s.VoiceHotkey);
    }

    [Fact]
    public void KeysAreEncryptedOnDiskAndSurviveAReload()
    {
        var previous = AppSettings.Protector;
        var dir = Directory.CreateTempSubdirectory("prompten").FullName;
        try
        {
            AppSettings.Protector = new FakeProtector();
            var path = Path.Combine(dir, "settings.json");
            var s = AppSettings.Load(path);
            s.Provider = ApiProvider.OpenAICompatible;
            s.OpenAIApiKey = "sk-very-secret";
            s.TargetLanguage = AppLanguage.Ja;
            s.Save();

            var json = File.ReadAllText(path);
            Assert.DoesNotContain("sk-very-secret", json);
            Assert.Contains("enc:", json);
            Assert.Contains("\"ja\"", json);

            var reloaded = AppSettings.Load(path);
            Assert.Equal("sk-very-secret", reloaded.OpenAIApiKey);
            Assert.Equal(ApiProvider.OpenAICompatible, reloaded.Provider);
            Assert.Equal(AppLanguage.Ja, reloaded.TargetLanguage);
            Assert.True(reloaded.IsConfigured);
        }
        finally
        {
            AppSettings.Protector = previous;
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void BrokenFilesFallBackToDefaults()
    {
        var dir = Directory.CreateTempSubdirectory("prompten").FullName;
        try
        {
            var path = Path.Combine(dir, "settings.json");
            File.WriteAllText(path, "{ not json");
            var s = AppSettings.Load(path);
            Assert.Equal(ApiProvider.Magpie, s.Provider);
            Assert.True(File.Exists(path + ".broken"));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void MagpieOverridesFollowTheMacRules()
    {
        var s = new AppSettings { MagpieCustomPortOrUrl = "4444" };
        Assert.Matches(@"^http://[\d.]+:4444/v1$", s.ActiveBaseUrl);
        Assert.Equal("http://127.0.0.1:4444/v1", s.MagpieLoopbackFallbackUrl);
        s.MagpieCustomPortOrUrl = "http://gpu-box:9000/v1";
        Assert.Equal("http://gpu-box:9000/v1", s.ActiveBaseUrl);
        Assert.True(s.ToProviderConfig().HasCustomMagpieOverride);
    }

    [Fact]
    public void HedgingOnlyAppliesToMagpieAndOpenAI()
    {
        var s = new AppSettings { Provider = ApiProvider.Gemini, GeminiApiKey = "g" };
        Assert.False(s.ToProviderConfig().UseHedge);
        s.Provider = ApiProvider.OpenAICompatible;
        s.OpenAIApiKey = "o";
        Assert.True(s.ToProviderConfig().UseHedge);
        s.EnableHedgedRacing = false;
        Assert.False(s.ToProviderConfig().UseHedge);
    }

    [Fact]
    public void HistoryKeepsTheFifteenNewest()
    {
        var history = new HistoryStore();
        var pair = new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, "");
        for (var i = 0; i < 20; i++) history.Add(TranslationHistoryItem.Create($"源{i}", $"out {i}", pair, TranslationMode.Precise, TargetAgent.Universal));
        Assert.Equal(HistoryStore.Capacity, history.Items.Count);
        Assert.Equal("源19", history.Items[0].SourceText);
        Assert.Equal("简中→英语", history.Items[0].DirectionBadge);
    }

    [Fact]
    public void HistoryEntriesCanBeDeletedOneByOne()
    {
        var history = new HistoryStore();
        var pair = new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, "");
        var keep = TranslationHistoryItem.Create("留", "keep", pair, TranslationMode.Precise, TargetAgent.Universal);
        var drop = TranslationHistoryItem.Create("删", "drop", pair, TranslationMode.Precise, TargetAgent.Universal);
        history.Add(keep);
        history.Add(drop);
        history.Remove(drop.Id);
        Assert.Equal(new[] { "留" }, history.Items.Select(i => i.SourceText));
        history.Clear();
        Assert.Empty(history.Items);
    }
}
