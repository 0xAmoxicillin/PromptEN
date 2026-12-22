using System.Text.RegularExpressions;

namespace PromptEN.Core;

public static class PromptBuilder
{
    public const string TokenRule = "\n- Keep [[CODE_BLOCK_n]] placeholders untouched in their exact position.";

    public const string SpokenRule =
        "\n- <source_text> is a speech-to-text transcript: silently drop filler words (嗯, 呃, 啊, 那个, 就是说, 然后呢, 对吧), " +
        "false starts and repetitions, and fix obviously mis-recognised technical terms; keep every real requirement.";

    public static string BuildSystemPrompt(ResolvedLanguagePair pair, TranslationMode mode, TargetAgent agent, bool hasShieldTokens, bool spoken)
    {
        var tokenRule = (hasShieldTokens ? TokenRule : "") + (spoken ? SpokenRule : "");
        var targetLangName = pair.Target.EnglishPromptName(pair.CustomLanguageName);
        var precise = mode == TranslationMode.Precise;

        string task;
        if (pair.Target == AppLanguage.EnUS)
        {
            var agentHint = agent switch
            {
                TargetAgent.ClaudeCode => "\n- Target reader: Claude Code coding agent.",
                TargetAgent.Codex => "\n- Target reader: OpenAI Codex engineering agent.",
                TargetAgent.Gemini => "\n- Target reader: Google Gemini.",
                _ => "",
            };
            task = precise
                ? PromptTexts.EnPrecise(tokenRule, agentHint, targetLangName)
                : PromptTexts.EnStructured(tokenRule, agentHint, targetLangName);
        }
        else if (pair.IsToChinese)
        {
            task = precise
                ? PromptTexts.ZhPrecise(tokenRule, "", targetLangName)
                : PromptTexts.ZhStructured(tokenRule, "", targetLangName);
        }
        else
        {
            task = precise
                ? PromptTexts.OtherPrecise(tokenRule, "", targetLangName)
                : PromptTexts.OtherStructured(tokenRule, "", targetLangName);
        }
        return PromptTexts.TranslatorContract + "\n\n" + task;
    }

    public static string BuildUserMessage(string shieldedText) => $"<source_text>{shieldedText}</source_text>";
}

/// Shields only large fenced code blocks (``` ... ``` of 60+ chars) so the model keeps the prose
/// context around inline code while the blocks themselves come back byte-identical.
public sealed class CodeLiteralShield
{
    private static readonly Regex CodeBlock = new(@"```[\s\S]{60,}?```", RegexOptions.Compiled);
    private readonly List<(string Token, string Original)> _replacements;

    public string ShieldedText { get; }
    public bool HasPlaceholders => _replacements.Count > 0;

    private CodeLiteralShield(string shieldedText, List<(string, string)> replacements)
    {
        ShieldedText = shieldedText;
        _replacements = replacements;
    }

    public static CodeLiteralShield Shield(string input)
    {
        var working = input;
        var table = new List<(string, string)>();
        for (var match = CodeBlock.Match(working); match.Success; match = CodeBlock.Match(working))
        {
            var token = $"[[CODE_BLOCK_{table.Count}]]";
            table.Add((token, match.Value));
            working = string.Concat(working.AsSpan(0, match.Index), token, working.AsSpan(match.Index + match.Length));
        }
        return new CodeLiteralShield(working, table);
    }

    public string Restore(string output)
    {
        var restored = output;
        foreach (var (token, original) in _replacements) restored = restored.Replace(token, original);
        return restored;
    }
}

public static class PrePostAccelerator
{
    private static readonly Regex[] Prefixes =
    [
        new(@"^(?:Here is the (?:[A-Za-z]+ )?translation:?\s*)", RegexOptions.IgnoreCase),
        new(@"^(?:Translated(?: prompt| text)?:?\s*)", RegexOptions.IgnoreCase),
        new(@"^(?:Translation:?\s*)", RegexOptions.IgnoreCase),
        new(@"^(?:译文[:：]\s*)", RegexOptions.IgnoreCase),
        new(@"^(?:翻译[:：]\s*)", RegexOptions.IgnoreCase),
    ];

    /// Drops "Here is the translation:"-style prefixes and wrapping quotes the source did not have.
    public static string PostprocessOutput(string text, string originalSource)
    {
        var s = text.Trim();
        foreach (var prefix in Prefixes) s = prefix.Replace(s, "");
        if (s.Length >= 4 && s.StartsWith('"') && s.EndsWith('"') && !originalSource.StartsWith('"') && !originalSource.StartsWith('“'))
        {
            var inner = s[1..^1];
            if (!inner.Contains('"')) s = inner;
        }
        return s.Trim();
    }
}

public static class OutputCleaner
{
    private static readonly Regex Think = new(@"(?:<think[^>]*>[\s\S]*?</think[^>]*>|^[^<]*</think[^>]*>)", RegexOptions.Compiled);

    /// Removes reasoning blocks some free models leak, and an echoed <source_text> wrapper.
    public static string Clean(string text)
    {
        var result = Think.Replace(text.Trim(), "").Trim();
        const string open = "<source_text>", close = "</source_text>";
        if (result.Length >= open.Length + close.Length && result.StartsWith(open, StringComparison.Ordinal) && result.EndsWith(close, StringComparison.Ordinal))
        {
            result = result[open.Length..^close.Length].Trim();
        }
        return result;
    }
}
