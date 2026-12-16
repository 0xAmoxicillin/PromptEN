using System.Globalization;

namespace PromptEN.Core;

/// Same cases, raw values and labels as the macOS `AppLanguage`.
public enum AppLanguage
{
    Auto, SmartAuto, ZhHans, EnUS, ZhHant, Ja, Ko, Ru, Fr, De, Es, Pt, Vi, Ar, Th, It, Tr, Id, Nl, Pl, Uk, Hi, Custom
}

public static class AppLanguageInfo
{
    private sealed record Info(string Raw, string Short, string Menu, string Prompt);

    private static readonly Dictionary<AppLanguage, Info> Table = new()
    {
        [AppLanguage.Auto] = new("auto", "自动", "✦ 自动识别任意语言", "English"),
        [AppLanguage.SmartAuto] = new("smart_auto", "智能互译", "✦ 智能互译 (中→英 / 任意外语→中)", "English"),
        [AppLanguage.ZhHans] = new("zh_hans", "简中", "简体中文", "Simplified Chinese (简体中文)"),
        [AppLanguage.EnUS] = new("en_us", "英语", "英语 (美式技术 English)", "US Silicon Valley Staff-Engineer English"),
        [AppLanguage.ZhHant] = new("zh_hant", "繁中", "繁体中文", "Traditional Chinese (繁體中文)"),
        [AppLanguage.Ja] = new("ja", "日语", "日语 (日本語)", "Japanese (日本語)"),
        [AppLanguage.Ko] = new("ko", "韩语", "韩语 (한국어)", "Korean (한국어)"),
        [AppLanguage.Ru] = new("ru", "俄语", "俄语 (Русский)", "Russian (Русский)"),
        [AppLanguage.Fr] = new("fr", "法语", "法语 (Français)", "French (Français)"),
        [AppLanguage.De] = new("de", "德语", "德语 (Deutsch)", "German (Deutsch)"),
        [AppLanguage.Es] = new("es", "西语", "西班牙语 (Español)", "Spanish (Español)"),
        [AppLanguage.Pt] = new("pt", "葡语", "葡萄牙语 (Português)", "Portuguese (Português)"),
        [AppLanguage.Vi] = new("vi", "越南语", "越南语 (Tiếng Việt)", "Vietnamese (Tiếng Việt)"),
        [AppLanguage.Ar] = new("ar", "阿语", "阿拉伯语 (العربية)", "Arabic (العربية)"),
        [AppLanguage.Th] = new("th", "泰语", "泰语 (ไทย)", "Thai (ไทย)"),
        [AppLanguage.It] = new("it", "意语", "意大利语 (Italiano)", "Italian (Italiano)"),
        [AppLanguage.Tr] = new("tr", "土语", "土耳其语 (Türkçe)", "Turkish (Türkçe)"),
        [AppLanguage.Id] = new("id", "印尼语", "印尼语 (Indonesia)", "Indonesian (Bahasa Indonesia)"),
        [AppLanguage.Nl] = new("nl", "荷语", "荷兰语 (Nederlands)", "Dutch (Nederlands)"),
        [AppLanguage.Pl] = new("pl", "波兰语", "波兰语 (Polski)", "Polish (Polski)"),
        [AppLanguage.Uk] = new("uk", "乌语", "乌克兰语 (Українська)", "Ukrainian (Українська)"),
        [AppLanguage.Hi] = new("hi", "印地语", "印地语 (हिन्दी)", "Hindi (हिन्दी)"),
        [AppLanguage.Custom] = new("custom", "自定义", "自定义任意语言...", "English"),
    };

    public static IReadOnlyList<AppLanguage> SourceChoices { get; } =
        Enum.GetValues<AppLanguage>().Where(l => l != AppLanguage.SmartAuto).ToArray();

    public static IReadOnlyList<AppLanguage> TargetChoices { get; } =
        new[] { AppLanguage.SmartAuto, AppLanguage.EnUS, AppLanguage.ZhHans }
            .Concat(Enum.GetValues<AppLanguage>().Where(l => l is not (AppLanguage.Auto or AppLanguage.SmartAuto or AppLanguage.EnUS or AppLanguage.ZhHans)))
            .ToArray();

    public static string RawValue(this AppLanguage l) => Table[l].Raw;

    public static AppLanguage? FromRaw(string? raw)
    {
        foreach (var (language, info) in Table)
        {
            if (info.Raw == raw) return language;
        }
        return null;
    }

    public static string MenuTitle(this AppLanguage l) => Table[l].Menu;

    public static string ShortLabel(this AppLanguage l, string customName)
    {
        if (l != AppLanguage.Custom) return Table[l].Short;
        var c = customName.Trim();
        if (c.Length == 0) return "自定义";
        var info = new StringInfo(c);
        return info.LengthInTextElements <= 5 ? c : info.SubstringByTextElements(0, 5);
    }

    public static string EnglishPromptName(this AppLanguage l, string customName)
    {
        if (l != AppLanguage.Custom) return Table[l].Prompt;
        var c = customName.Trim();
        return c.Length == 0 ? "English" : c;
    }

    public static bool IsChinese(this AppLanguage l) => l is AppLanguage.ZhHans or AppLanguage.ZhHant;
}

public sealed record ResolvedLanguagePair(AppLanguage DetectedSource, AppLanguage Target, string CustomLanguageName)
{
    public bool IsZhToEn => DetectedSource.IsChinese() && Target == AppLanguage.EnUS;
    public bool IsToChinese => Target.IsChinese();
    public string Badge => $"{DetectedSource.ShortLabel(CustomLanguageName)}→{Target.ShortLabel(CustomLanguageName)}";
    public string TargetNoun => Target.ShortLabel(CustomLanguageName);
    public string CacheSignature => $"{DetectedSource.RawValue()}->{Target.RawValue()}({CustomLanguageName})";
}

public enum TranslationMode { Precise, Structured }

public enum TargetAgent { Universal, ClaudeCode, Codex, Gemini }

public enum ApiProvider { Magpie, OpenAICompatible, Gemini, Anthropic }

public static class EnumInfo
{
    public static string RawValue(this TranslationMode m) => m == TranslationMode.Precise ? "precise" : "structured";

    public static TranslationMode? ModeFromRaw(string? raw) =>
        raw switch { "precise" => TranslationMode.Precise, "structured" => TranslationMode.Structured, _ => null };

    public static string ShortTitle(this TranslationMode m, ResolvedLanguagePair pair) =>
        m == TranslationMode.Precise ? "直译" : (pair.IsToChinese ? "提炼" : "增强");

    public static string Title(this TranslationMode m, ResolvedLanguagePair pair) =>
        m == TranslationMode.Precise
            ? (pair.IsZhToEn ? "精准美式工程直译" : "精准专业直译")
            : (pair.IsToChinese ? "要点归纳提炼" : "Agent 结构化增强");

    public static string RawValue(this TargetAgent a) => a switch
    {
        TargetAgent.ClaudeCode => "claude_code",
        TargetAgent.Codex => "codex",
        TargetAgent.Gemini => "gemini",
        _ => "universal",
    };

    public static TargetAgent? AgentFromRaw(string? raw) => raw switch
    {
        "universal" => TargetAgent.Universal,
        "claude_code" => TargetAgent.ClaudeCode,
        "codex" => TargetAgent.Codex,
        "gemini" => TargetAgent.Gemini,
        _ => null,
    };

    public static string Title(this TargetAgent a) => a switch
    {
        TargetAgent.ClaudeCode => "Claude Code",
        TargetAgent.Codex => "Codex",
        TargetAgent.Gemini => "Gemini",
        _ => "通用",
    };

    public static string RawValue(this ApiProvider p) => p switch
    {
        ApiProvider.OpenAICompatible => "openai",
        ApiProvider.Gemini => "gemini",
        ApiProvider.Anthropic => "anthropic",
        _ => "magpie_auto",
    };

    public static ApiProvider? ProviderFromRaw(string? raw) => raw switch
    {
        "magpie_auto" => ApiProvider.Magpie,
        "openai" => ApiProvider.OpenAICompatible,
        "gemini" => ApiProvider.Gemini,
        "anthropic" => ApiProvider.Anthropic,
        _ => null,
    };

    public static string DisplayName(this ApiProvider p) => p switch
    {
        ApiProvider.OpenAICompatible => "自定义中转/OpenAI",
        ApiProvider.Gemini => "Gemini",
        ApiProvider.Anthropic => "Claude",
        _ => "Magpie 跟随",
    };

    /// Magpie's base URL comes from discovery (see <see cref="AppSettings.ActiveBaseUrl"/>).
    public static string DefaultBaseUrl(this ApiProvider p) => p switch
    {
        ApiProvider.OpenAICompatible => "https://api.openai.com/v1",
        ApiProvider.Gemini => "https://generativelanguage.googleapis.com",
        ApiProvider.Anthropic => "https://api.anthropic.com",
        _ => MagpieDiscovery.Resolve().DynamicBaseUrl,
    };

    public static string DefaultModel(this ApiProvider p) => p switch
    {
        ApiProvider.OpenAICompatible => "gpt-4.1-mini",
        ApiProvider.Gemini => "gemini-2.5-flash",
        ApiProvider.Anthropic => "claude-haiku-4-5-20251001",
        _ => MagpieDiscovery.DefaultModel,
    };

    public static IReadOnlyList<string> SuggestedModels(this ApiProvider p) => p switch
    {
        ApiProvider.OpenAICompatible => ["auto/hy4flash-free", "gpt-4.1-mini", "gpt-4o-mini", "deepseek-chat", "claude-sonnet-4-5", "gemini-2.5-flash"],
        ApiProvider.Gemini => ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"],
        ApiProvider.Anthropic => ["claude-haiku-4-5-20251001", "claude-sonnet-4-5-20250929"],
        _ => ["auto/hy4flash-free", "hy4flash-free", "gpt-4.1-mini", "gemini-2.5-flash", "claude-haiku-4-5"],
    };
}
