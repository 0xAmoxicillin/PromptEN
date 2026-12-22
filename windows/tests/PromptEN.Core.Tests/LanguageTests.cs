using PromptEN.Core;

namespace PromptEN.Core.Tests;

public class LanguageTests
{
    [Theory]
    [InlineData("帮我检查一下登录接口为什么返回500错误", AppLanguage.ZhHans)]
    [InlineData("Check why the login endpoint returns a 500 error.", AppLanguage.EnUS)]
    [InlineData("こんにちは、元気ですか", AppLanguage.Ja)]
    [InlineData("東京の天気はどうですか", AppLanguage.Ja)]
    [InlineData("안녕하세요 반갑습니다", AppLanguage.Ko)]
    [InlineData("Привет, как дела?", AppLanguage.Ru)]
    [InlineData("Tôi muốn sửa lỗi này", AppLanguage.Vi)]
    [InlineData("مرحبا بك", AppLanguage.Ar)]
    [InlineData("สวัสดีครับ", AppLanguage.Th)]
    [InlineData("नमस्ते दुनिया", AppLanguage.Hi)]
    [InlineData("用 useEffect 和 fetchData 改一下这个组件", AppLanguage.ZhHans)]
    [InlineData("The error message says \"登录失败\" when the token expires", AppLanguage.EnUS)]
    [InlineData("看下 https://example.com/very/long/path 这个链接", AppLanguage.ZhHans)]
    [InlineData("Initial Assessment: 漏洞影响面追溯平台 (Vulnerability Impact Surface Traceability Platform). This workspace contains an audit-grade product definition, domain architecture, and a commercial pilot kit for an enterprise intranet security platform: 漏洞影响面追溯平台 (Multi-Source Asset Ingestion & Reverse Vulnerability Localization).", AppLanguage.EnUS)]
    [InlineData("帮我把 user list 接口加上分页，默认每页 20 条，并补上参数校验，参考 API 文档里的 pagination 和 response schema。", AppLanguage.ZhHans)]
    [InlineData("帮我解释一下这个报错 The application attempted to use speech recognition but the capability is not declared 是什么意思", AppLanguage.ZhHans)]
    [InlineData("", AppLanguage.ZhHans)]
    public void DetectsTheSameLanguageAsTheMacApp(string text, AppLanguage expected) =>
        Assert.Equal(expected, LanguageDetector.Detect(text));

    [Fact]
    public void SmartAutoSendsChineseToEnglishAndEverythingElseToChinese()
    {
        Assert.Equal(AppLanguage.EnUS, LanguageDetector.ResolvePair("修一下这个 bug", AppLanguage.Auto, AppLanguage.SmartAuto, "").Target);
        Assert.Equal(AppLanguage.ZhHans, LanguageDetector.ResolvePair("Fix this bug please now", AppLanguage.Auto, AppLanguage.SmartAuto, "").Target);
        Assert.Equal(AppLanguage.ZhHans, LanguageDetector.ResolvePair("これを直して", AppLanguage.Auto, AppLanguage.SmartAuto, "").Target);
    }

    [Fact]
    public void LockedTargetFlipsWhenTheTextIsAlreadyInIt()
    {
        var pair = LanguageDetector.ResolvePair("Race conditions only show up under load.", AppLanguage.Auto, AppLanguage.EnUS, "");
        Assert.Equal(AppLanguage.EnUS, pair.DetectedSource);
        Assert.Equal(AppLanguage.ZhHans, pair.Target);
        Assert.True(pair.IsToChinese);
    }

    [Fact]
    public void BilingualEnglishReportWithLockedChineseTargetStaysEnglishToChinese()
    {
        const string bilingual = "Initial Assessment: 漏洞影响面追溯平台 (Vulnerability Impact Surface Traceability Platform). This workspace contains an audit-grade product definition, domain architecture, and a commercial pilot kit for an enterprise intranet security platform: 漏洞影响面追溯平台 (Multi-Source Asset Ingestion & Reverse Vulnerability Localization).";
        var pair = LanguageDetector.ResolvePair(bilingual, AppLanguage.Auto, AppLanguage.ZhHans, "");
        Assert.Equal(AppLanguage.EnUS, pair.DetectedSource);
        Assert.Equal(AppLanguage.ZhHans, pair.Target);
        Assert.True(pair.IsToChinese);
    }

    [Fact]
    public void EnglishAuditReportWithInlineChineseArtifactNamesStaysEnglishToChinese()
    {
        const string audit = """
            Goal:
            Review the completed workspace audit in `initial_assessment.md` and help decide the next step based on the open questions below.

            Constraints / Details:
            - I have finished reading and auditing every file, diagram, PDF, spreadsheet formula, SQLite table, HTML app, Python script, and hidden runtime log in the workspace; the full assessment is in `initial_assessment.md`.
            - Prior full-stack codebase vs. current prototype: residual logs in `acceptance.log` and `backend.log` show that a FastAPI + PostgreSQL + Vue 3 build previously existed here and passed 50/50 acceptance tests. The folder `项目资料` contains only the standalone `05 交互原型` prototype and `demo_server.py`. Decide whether to build/rebuild the full-stack FastAPI + PostgreSQL + Vue 3 system from the 22-stage specification in `设计与开发提示词.txt`, or whether the prior codebase is stored elsewhere.
            - Immediate polish and fixes on existing artifacts: decide whether to first fix the concrete issues identified in the audit:
              - Wire `漏洞影响面追溯平台-交互原型.html` to persist live actions via `fetch()` to `demo_server.py`.
              - Fix the empty-target verification bug in `POST /api/v1/tasks/T1/verify`.
              - Fix the bottom canvas crop (`pageHeight: 2376 → 3000`) in `核心架构（竖版）.drawio` / `核心架构（竖版）.png`.
              - Add `05 交互原型` to `00 设计导航.html`.
            - Primary goal for this session: clarify whether to optimize next for client presentation / PoC pilot delivery, full-stack engineering implementation, or real tool connectors and AI agent triage integration.
            """;
        var pair = LanguageDetector.ResolvePair(audit, AppLanguage.Auto, AppLanguage.ZhHans, "");
        Assert.Equal(AppLanguage.EnUS, pair.DetectedSource);
        Assert.Equal(AppLanguage.ZhHans, pair.Target);
        Assert.True(pair.IsToChinese);
    }

    [Fact]
    public void LockedSourceIsTrustedAsIs()
    {
        var pair = LanguageDetector.ResolvePair("Race conditions only show up under load.", AppLanguage.ZhHans, AppLanguage.EnUS, "");
        Assert.Equal(new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, ""), pair);
        Assert.Equal("简中→英语", pair.Badge);
        Assert.True(pair.IsZhToEn);
        Assert.Equal("zh_hans->en_us()", pair.CacheSignature);
    }

    [Fact]
    public void RawValuesMatchTheMacUserDefaults()
    {
        foreach (var language in Enum.GetValues<AppLanguage>())
        {
            Assert.Equal(language, AppLanguageInfo.FromRaw(language.RawValue()));
        }
        Assert.Equal("en_us", AppLanguage.EnUS.RawValue());
        Assert.Null(AppLanguageInfo.FromRaw("klingon"));
        Assert.Equal(TranslationMode.Structured, EnumInfo.ModeFromRaw("structured"));
        Assert.Equal(TargetAgent.ClaudeCode, EnumInfo.AgentFromRaw("claude_code"));
        Assert.Equal(ApiProvider.Magpie, EnumInfo.ProviderFromRaw("magpie_auto"));
    }

    [Fact]
    public void ChoiceListsStartLikeTheMacMenus()
    {
        Assert.Equal(AppLanguage.Auto, AppLanguageInfo.SourceChoices[0]);
        Assert.DoesNotContain(AppLanguage.SmartAuto, AppLanguageInfo.SourceChoices);
        Assert.Equal([AppLanguage.SmartAuto, AppLanguage.EnUS, AppLanguage.ZhHans], AppLanguageInfo.TargetChoices.Take(3));
        Assert.DoesNotContain(AppLanguage.Auto, AppLanguageInfo.TargetChoices);
        Assert.Equal(AppLanguage.Custom, AppLanguageInfo.TargetChoices[^1]);
    }

    [Theory]
    [InlineData("", "自定义")]
    [InlineData("粤语", "粤语")]
    [InlineData("Klingonese", "Kling")]
    public void CustomLanguageShortLabelKeepsFiveCharacters(string name, string expected) =>
        Assert.Equal(expected, AppLanguage.Custom.ShortLabel(name));

    [Fact]
    public void ModeTitlesFollowTheDirection()
    {
        var toEnglish = new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, "");
        var toChinese = new ResolvedLanguagePair(AppLanguage.EnUS, AppLanguage.ZhHans, "");
        Assert.Equal("增强", TranslationMode.Structured.ShortTitle(toEnglish));
        Assert.Equal("提炼", TranslationMode.Structured.ShortTitle(toChinese));
        Assert.Equal("精准美式工程直译", TranslationMode.Precise.Title(toEnglish));
        Assert.Equal("精准专业直译", TranslationMode.Precise.Title(toChinese));
    }
}
