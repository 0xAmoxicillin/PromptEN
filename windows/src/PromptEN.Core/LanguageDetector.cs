using System.Text.RegularExpressions;

namespace PromptEN.Core;

/// Port of the macOS `LanguageDetector`. .NET regexes have Unicode blocks but no script names
/// (`\p{Han}`), so the scripts are spelled out as code-point ranges.
public static class LanguageDetector
{
    private const string HanClass =
        @"(?:[⺀-⺙⺛-⻳⼀-⿕々〇〡-〩〸-〻㐀-䶿一-鿿豈-舘並-龎]|[\uD840-\uD888][\uDC00-\uDFFF])";

    private static readonly Regex Fence = new(@"```[\s\S]*?```", RegexOptions.Compiled);
    private static readonly Regex Url = new(@"https?://\S+", RegexOptions.Compiled);
    private static readonly Regex Kana = new(@"[ぁ-ゖゝ-ゟァ-ヺヽ-ヿㇰ-ㇿｦ-ｯｱ-ﾝ]", RegexOptions.Compiled);
    private static readonly Regex Hangul = new(@"[ᄀ-ᇿㄱ-ㆎꥠ-ꥼ가-힣ힰ-ퟻﾠ-ￜ]", RegexOptions.Compiled);
    private static readonly Regex Cyrillic = new(@"[Ѐ-ԯᲀ-ᲈⷠ-ⷿꙀ-ꚟ]", RegexOptions.Compiled);
    private static readonly Regex Arabic = new(@"[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-ﻼ]", RegexOptions.Compiled);
    private static readonly Regex Thai = new(@"[ก-ฺเ-๛]", RegexOptions.Compiled);
    private static readonly Regex Devanagari = new(@"[ऀ-ॐॕ-ॣ०-ॿ꣠-ꣿ]", RegexOptions.Compiled);
    private static readonly Regex Han = new(HanClass, RegexOptions.Compiled);
    private static readonly Regex Vietnamese = new("[ăâđêôơưĂÂĐÊÔƠƯảấầẩẫậắằẳẵặẻếềểễệỉốồổỗộớờởỡợủứừửữựỳỷỹỵ]", RegexOptions.Compiled);
    private static readonly Regex Quoted = new("[\"“”'‘’`][^\"“”'‘’`]{1,40}[\"“”'‘’`]", RegexOptions.Compiled);
    private static readonly Regex LatinWord = new("^[A-Za-zÀ-ÿ]{2,}$", RegexOptions.Compiled);
    private static readonly Regex Whitespace = new(@"\s+", RegexOptions.Compiled);

    public static AppLanguage Detect(string rawText)
    {
        var trimmed = rawText.Trim();
        if (trimmed.Length == 0) return AppLanguage.ZhHans;
        var stripped = Url.Replace(Fence.Replace(trimmed, " "), " ");

        // Distinctive non-Latin scripts first (Japanese mixes Kanji with Kana).
        if (Kana.Count(stripped) >= 1) return AppLanguage.Ja;
        if (Hangul.Count(stripped) >= 1) return AppLanguage.Ko;
        if (Cyrillic.Count(stripped) >= 2) return AppLanguage.Ru;
        if (Arabic.Count(stripped) >= 2) return AppLanguage.Ar;
        if (Thai.Count(stripped) >= 2) return AppLanguage.Th;
        if (Devanagari.Count(stripped) >= 2) return AppLanguage.Hi;

        var totalHan = Han.Count(stripped);
        if (totalHan == 0)
        {
            return Vietnamese.Count(stripped) >= 1 ? AppLanguage.Vi : AppLanguage.EnUS;
        }

        // Chinese + code identifiers vs English that quotes a Chinese string.
        var unquoted = Quoted.Replace(stripped, " ");
        var unquotedHan = Han.Count(unquoted);
        var plainLatinWords = 0;
        foreach (var token in Whitespace.Split(unquoted))
        {
            var clean = token.Trim().TrimPunctuation();
            if (clean.Length == 0 || clean.Contains('/') || clean.Contains('_') || clean.Contains('.') || clean.Contains('-')) continue;
            if (LatinWord.IsMatch(clean))
            {
                var tail = clean[1..];
                if (tail == tail.ToLowerInvariant()) plainLatinWords++;
            }
        }
        if (unquotedHan == 0 && plainLatinWords >= 3) return AppLanguage.EnUS;
        // English-dominant text may quote many Chinese terms; a Chinese request with a few English
        // identifiers stays well under 1.5 Latin words per unquoted Han character.
        if (plainLatinWords >= 6 && plainLatinWords * 2 >= unquotedHan * 3) return AppLanguage.EnUS;
        return AppLanguage.ZhHans;
    }

    public static ResolvedLanguagePair ResolvePair(string text, AppLanguage sourceSetting, AppLanguage targetSetting, string customLanguageName)
    {
        var detected = sourceSetting == AppLanguage.Auto ? Detect(text) : sourceSetting;
        AppLanguage target;
        if (targetSetting == AppLanguage.SmartAuto)
        {
            // Chinese -> US technical English; any foreign language -> Simplified Chinese.
            target = detected.IsChinese() ? AppLanguage.EnUS : AppLanguage.ZhHans;
        }
        else if (targetSetting == detected && sourceSetting == AppLanguage.Auto && targetSetting != AppLanguage.Custom)
        {
            // Target locked to the language that was pasted: flip the direction.
            target = targetSetting.IsChinese() ? AppLanguage.EnUS : AppLanguage.ZhHans;
        }
        else
        {
            target = targetSetting;
        }
        return new ResolvedLanguagePair(detected, target, customLanguageName);
    }

    private static string TrimPunctuation(this string s)
    {
        int start = 0, end = s.Length;
        while (start < end && char.IsPunctuation(s[start])) start++;
        while (end > start && char.IsPunctuation(s[end - 1])) end--;
        return s[start..end];
    }
}
