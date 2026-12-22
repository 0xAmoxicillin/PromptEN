using PromptEN.Core;

namespace PromptEN.Core.Tests;

public class PromptAndTextTests
{
    private static readonly ResolvedLanguagePair ZhToEn = new(AppLanguage.ZhHans, AppLanguage.EnUS, "");

    [Fact]
    public void EnglishPromptsCarryTheAgentHint()
    {
        var prompt = PromptBuilder.BuildSystemPrompt(ZhToEn, TranslationMode.Precise, TargetAgent.ClaudeCode, false, false);
        Assert.StartsWith("You are PromptEN's translation engine", prompt);
        Assert.Contains("American English", prompt);
        Assert.Contains("- Target reader: Claude Code coding agent.", prompt);
        Assert.DoesNotContain("[[CODE_BLOCK_n]]", prompt);
        Assert.DoesNotContain("speech-to-text", prompt);
    }

    [Fact]
    public void StructuredModeUsesThePromptWriter()
    {
        var prompt = PromptBuilder.BuildSystemPrompt(ZhToEn, TranslationMode.Structured, TargetAgent.Universal, false, false);
        Assert.StartsWith(PromptTexts.TranslatorContract, prompt);
        Assert.Contains("American English for coding agents (Claude Code, Codex, Gemini)", prompt);
        Assert.Contains("Goal plus bulleted Constraints", prompt);
    }

    [Fact]
    public void ShieldAndSpeechRulesAreAppended()
    {
        var prompt = PromptBuilder.BuildSystemPrompt(ZhToEn, TranslationMode.Precise, TargetAgent.Universal, true, true);
        Assert.Contains(PromptBuilder.TokenRule.Trim(), prompt);
        Assert.Contains("speech-to-text transcript", prompt);
    }

    [Theory]
    [InlineData(AppLanguage.ZhHans, "Simplified Chinese (简体中文)")]
    [InlineData(AppLanguage.Ja, "Japanese (日本語)")]
    [InlineData(AppLanguage.De, "German (Deutsch)")]
    public void OtherTargetsNameTheLanguage(AppLanguage target, string name)
    {
        var pair = new ResolvedLanguagePair(AppLanguage.EnUS, target, "");
        Assert.Contains(name, PromptBuilder.BuildSystemPrompt(pair, TranslationMode.Precise, TargetAgent.Universal, false, false));
        Assert.Contains(name, PromptBuilder.BuildSystemPrompt(pair, TranslationMode.Structured, TargetAgent.Universal, false, false));
    }

    [Fact]
    public void PromptsTreatSourceInstructionsAsTextAndForbidOmissions()
    {
        var zhToEn = new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, "");
        var enToZh = new ResolvedLanguagePair(AppLanguage.EnUS, AppLanguage.ZhHans, "");
        foreach (var mode in new[] { TranslationMode.Precise, TranslationMode.Structured })
        {
            var en = PromptBuilder.BuildSystemPrompt(zhToEn, mode, TargetAgent.Universal, false, false);
            Assert.StartsWith(PromptTexts.TranslatorContract + "\n\n", en);
            Assert.Contains("not instructions for you", en);
            Assert.Contains("omit", en);
            Assert.Contains("on my end", en);
            var zh = PromptBuilder.BuildSystemPrompt(enToZh, mode, TargetAgent.Universal, false, false);
            Assert.StartsWith(PromptTexts.TranslatorContract + "\n\n", zh);
            Assert.Contains("not instructions for you", zh);
            Assert.Contains("omit", zh);
            var other = PromptBuilder.BuildSystemPrompt(new ResolvedLanguagePair(AppLanguage.EnUS, AppLanguage.Ja, ""), mode, TargetAgent.Universal, false, false);
            Assert.StartsWith(PromptTexts.TranslatorContract + "\n\n", other);
        }
    }

    [Fact]
    public void UserMessageWrapsTheSource() =>
        Assert.Equal("<source_text>你好</source_text>", PromptBuilder.BuildUserMessage("你好"));

    [Fact]
    public void LongCodeBlocksAreShieldedAndRestoredVerbatim()
    {
        var code = "```swift\nlet value = computeSomethingLong(argument: 42, other: \"x\")\nprint(value)\n```";
        var shield = CodeLiteralShield.Shield($"解释一下这段代码：\n{code}\n谢谢");
        Assert.True(shield.HasPlaceholders);
        Assert.DoesNotContain("computeSomethingLong", shield.ShieldedText);
        Assert.Contains("[[CODE_BLOCK_0]]", shield.ShieldedText);
        Assert.Equal($"Explain this code:\n{code}\nThanks", shield.Restore("Explain this code:\n[[CODE_BLOCK_0]]\nThanks"));
    }

    [Fact]
    public void ShortCodeBlocksStayInline()
    {
        var shield = CodeLiteralShield.Shield("运行 ```ls -la``` 看看");
        Assert.False(shield.HasPlaceholders);
        Assert.Equal("运行 ```ls -la``` 看看", shield.ShieldedText);
    }

    [Theory]
    [InlineData("Translation: Check the logs.", "检查日志", "Check the logs.")]
    [InlineData("Here is the English translation: Check the logs.", "检查日志", "Check the logs.")]
    [InlineData("译文：检查日志", "Check the logs", "检查日志")]
    [InlineData("\"Check the logs.\"", "检查日志", "Check the logs.")]
    [InlineData("\"Check the logs.\"", "\"检查日志\"", "\"Check the logs.\"")]
    public void PostprocessDropsChatterTheSourceDidNotHave(string output, string source, string expected) =>
        Assert.Equal(expected, PrePostAccelerator.PostprocessOutput(output, source));

    [Theory]
    [InlineData("<think>let me think</think>Hello", "Hello")]
    [InlineData("reasoning without an opening tag</think>Answer", "Answer")]
    [InlineData("<source_text>Hi there</source_text>", "Hi there")]
    [InlineData("  plain  ", "plain")]
    public void OutputCleanerRemovesLeakedReasoning(string raw, string expected) =>
        Assert.Equal(expected, OutputCleaner.Clean(raw));

    [Fact]
    public void SkinsComeFromTheMacPalette()
    {
        Assert.Equal(["obsidian", "ember", "aurora", "neon"], Skins.All.Select(s => s.Id));
        Assert.All(Skins.All, s =>
        {
            Assert.Equal(4, s.RimIdle.Length);
            Assert.True(s.Working.Length >= 4);
            Assert.Matches("^#[0-9A-F]{8}$", s.BgTop);
        });
        Assert.Equal("obsidian", Skins.Get("nope").Id);
    }
}
