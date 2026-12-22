using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace PromptEN.Core;

/// Encrypts API keys at rest (DPAPI on Windows). Tests use the plain one.
public interface ISecretProtector
{
    string Protect(string plain);
    string Unprotect(string stored);
}

public sealed class PlainSecretProtector : ISecretProtector
{
    public string Protect(string plain) => plain;
    public string Unprotect(string stored) => stored;
}

/// Everything the provider dispatch needs, captured once per request.
public sealed record ProviderConfig(
    ApiProvider Provider,
    string BaseUrl,
    string FallbackUrl,
    bool HasCustomMagpieOverride,
    string ApiKey,
    string Model,
    TranslationMode Mode,
    TargetAgent Agent,
    bool UseHedge);

/// Windows counterpart of the macOS `AppSettings` (same options and defaults), stored as JSON in
/// %APPDATA%\PromptEN\settings.json and saved automatically shortly after every change.
public sealed class AppSettings : INotifyPropertyChanged
{
    public static ISecretProtector Protector { get; set; } = new PlainSecretProtector();

    public static string DefaultPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PromptEN", "settings.json");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.SnakeCaseLower) },
    };

    public event PropertyChangedEventHandler? PropertyChanged;

    [JsonIgnore] public string? FilePath { get; private set; }
    private Timer? _saveTimer;
    private readonly object _saveGate = new();

    // ---- languages & style
    private ApiProvider _provider = ApiProvider.Magpie;
    public ApiProvider Provider { get => _provider; set => Set(ref _provider, value); }
    private AppLanguage _sourceLanguage = AppLanguage.Auto;
    public AppLanguage SourceLanguage { get => _sourceLanguage; set => Set(ref _sourceLanguage, value); }
    private AppLanguage _targetLanguage = AppLanguage.SmartAuto;
    public AppLanguage TargetLanguage { get => _targetLanguage; set => Set(ref _targetLanguage, value); }
    private string _customLanguageName = "";
    public string CustomLanguageName { get => _customLanguageName; set => Set(ref _customLanguageName, value); }
    private TranslationMode _mode = TranslationMode.Precise;
    public TranslationMode Mode { get => _mode; set => Set(ref _mode, value); }
    private TargetAgent _targetAgent = TargetAgent.Universal;
    public TargetAgent TargetAgent { get => _targetAgent; set => Set(ref _targetAgent, value); }
    private string _skin = "obsidian";
    public string Skin { get => _skin; set => Set(ref _skin, value); }

    // ---- hotkeys (preset ids, mapped to keys by the Windows app)
    private string _toggleHotkey = "ctrl_alt_e";
    public string ToggleHotkey { get => _toggleHotkey; set => Set(ref _toggleHotkey, value); }
    private string _quickHotkey = "ctrl_alt_r";
    public string QuickHotkey { get => _quickHotkey; set => Set(ref _quickHotkey, value); }
    private string _voiceHotkey = "right_ctrl";
    public string VoiceHotkey { get => _voiceHotkey; set => Set(ref _voiceHotkey, value); }
    private string _screenshotHotkey = "ctrl_alt_s";
    public string ScreenshotHotkey { get => _screenshotHotkey; set => Set(ref _screenshotHotkey, value); }

    // ---- voice input & replace-in-place
    private string _voiceLocale = "zh-CN";
    public string VoiceLocale { get => _voiceLocale; set => Set(ref _voiceLocale, value); }
    private bool _voiceTranslateBeforeInsert = true;
    public bool VoiceTranslateBeforeInsert { get => _voiceTranslateBeforeInsert; set => Set(ref _voiceTranslateBeforeInsert, value); }
    private bool _replaceOriginalOnQuickTranslate = true;
    public bool ReplaceOriginalOnQuickTranslate { get => _replaceOriginalOnQuickTranslate; set => Set(ref _replaceOriginalOnQuickTranslate, value); }
    private bool _autoPasteOnReturn = true;
    public bool AutoPasteOnReturn { get => _autoPasteOnReturn; set => Set(ref _autoPasteOnReturn, value); }

    // ---- behaviour
    private bool _autoCollapseToCapsule = true;
    public bool AutoCollapseToCapsule { get => _autoCollapseToCapsule; set => Set(ref _autoCollapseToCapsule, value); }
    private bool _enableTypingPreFlight = true;
    public bool EnableTypingPreFlight { get => _enableTypingPreFlight; set => Set(ref _enableTypingPreFlight, value); }
    private bool _enableHedgedRacing = true;
    public bool EnableHedgedRacing { get => _enableHedgedRacing; set => Set(ref _enableHedgedRacing, value); }
    private bool _showMascot = true;
    public bool ShowMascot { get => _showMascot; set => Set(ref _showMascot, value); }
    private bool _autoCheckUpdates = true;
    public bool AutoCheckUpdates { get => _autoCheckUpdates; set => Set(ref _autoCheckUpdates, value); }
    private bool _autoHideOnBlur;
    public bool AutoHideOnBlur { get => _autoHideOnBlur; set => Set(ref _autoHideOnBlur, value); }
    private bool _autoTranslateOnPaste = true;
    public bool AutoTranslateOnPaste { get => _autoTranslateOnPaste; set => Set(ref _autoTranslateOnPaste, value); }
    private bool _autoCopyResult = true;
    public bool AutoCopyResult { get => _autoCopyResult; set => Set(ref _autoCopyResult, value); }
    private bool _launchAtStartup;
    public bool LaunchAtStartup { get => _launchAtStartup; set => Set(ref _launchAtStartup, value); }
    private double? _capsuleLeft, _capsuleTop;
    public double? CapsuleLeft { get => _capsuleLeft; set => Set(ref _capsuleLeft, value); }
    public double? CapsuleTop { get => _capsuleTop; set => Set(ref _capsuleTop, value); }

    // ---- providers
    private string _magpieModel = MagpieDiscovery.DefaultModel;
    public string MagpieModel { get => _magpieModel; set => Set(ref _magpieModel, value); }
    private string _magpieCustomPortOrUrl = "";
    public string MagpieCustomPortOrUrl { get => _magpieCustomPortOrUrl; set => Set(ref _magpieCustomPortOrUrl, value); }
    private string _magpieCustomApiKey = "";
    [JsonIgnore] public string MagpieCustomApiKey { get => _magpieCustomApiKey; set => Set(ref _magpieCustomApiKey, value); }

    private string _openAIBaseUrl = Env("OPENAI_BASE_URL") ?? ApiProvider.OpenAICompatible.DefaultBaseUrl();
    public string OpenAIBaseUrl { get => _openAIBaseUrl; set => Set(ref _openAIBaseUrl, value); }
    private string _openAIApiKey = "";
    [JsonIgnore] public string OpenAIApiKey { get => _openAIApiKey; set => Set(ref _openAIApiKey, value); }
    private string _openAIModel = ApiProvider.OpenAICompatible.DefaultModel();
    public string OpenAIModel { get => _openAIModel; set => Set(ref _openAIModel, value); }

    private string _geminiBaseUrl = Env("GEMINI_BASE_URL") ?? ApiProvider.Gemini.DefaultBaseUrl();
    public string GeminiBaseUrl { get => _geminiBaseUrl; set => Set(ref _geminiBaseUrl, value); }
    private string _geminiApiKey = "";
    [JsonIgnore] public string GeminiApiKey { get => _geminiApiKey; set => Set(ref _geminiApiKey, value); }
    private string _geminiModel = ApiProvider.Gemini.DefaultModel();
    public string GeminiModel { get => _geminiModel; set => Set(ref _geminiModel, value); }

    private string _anthropicBaseUrl = Env("ANTHROPIC_BASE_URL") ?? ApiProvider.Anthropic.DefaultBaseUrl();
    public string AnthropicBaseUrl { get => _anthropicBaseUrl; set => Set(ref _anthropicBaseUrl, value); }
    private string _anthropicApiKey = "";
    [JsonIgnore] public string AnthropicApiKey { get => _anthropicApiKey; set => Set(ref _anthropicApiKey, value); }
    private string _anthropicModel = ApiProvider.Anthropic.DefaultModel();
    public string AnthropicModel { get => _anthropicModel; set => Set(ref _anthropicModel, value); }

    // Stored form of the keys: encrypted by the protector, never plain text on disk.
    [JsonPropertyName("magpieCustomApiKeyProtected")]
    public string MagpieCustomApiKeyStored { get => ProtectOrEmpty(_magpieCustomApiKey); set => _magpieCustomApiKey = UnprotectOrEmpty(value); }
    [JsonPropertyName("openAIApiKeyProtected")]
    public string OpenAIApiKeyStored { get => ProtectOrEmpty(_openAIApiKey); set => _openAIApiKey = UnprotectOrEmpty(value); }
    [JsonPropertyName("geminiApiKeyProtected")]
    public string GeminiApiKeyStored { get => ProtectOrEmpty(_geminiApiKey); set => _geminiApiKey = UnprotectOrEmpty(value); }
    [JsonPropertyName("anthropicApiKeyProtected")]
    public string AnthropicApiKeyStored { get => ProtectOrEmpty(_anthropicApiKey); set => _anthropicApiKey = UnprotectOrEmpty(value); }

    // ---- derived (same rules as macOS)

    [JsonIgnore] public bool HasCustomMagpieOverride => MagpieCustomPortOrUrl.Trim().Length > 0;

    [JsonIgnore]
    public string ActiveBaseUrl
    {
        get
        {
            switch (Provider)
            {
                case ApiProvider.Magpie:
                    var custom = MagpieCustomPortOrUrl.Trim();
                    var info = MagpieDiscovery.Resolve();
                    if (custom.Length == 0) return info.DynamicBaseUrl;
                    if (int.TryParse(custom, out var port) && port is > 0 and <= 65535) return $"http://{info.LanIp ?? "127.0.0.1"}:{port}/v1";
                    return custom;
                case ApiProvider.OpenAICompatible: return OpenAIBaseUrl.Trim();
                case ApiProvider.Gemini: return GeminiBaseUrl.Trim();
                default: return AnthropicBaseUrl.Trim();
            }
        }
    }

    [JsonIgnore]
    public string MagpieLoopbackFallbackUrl
    {
        get
        {
            var custom = MagpieCustomPortOrUrl.Trim();
            if (int.TryParse(custom, out var port) && port is > 0 and <= 65535) return $"http://127.0.0.1:{port}/v1";
            return MagpieDiscovery.Resolve().LoopbackFallbackBaseUrl;
        }
    }

    [JsonIgnore]
    public string ActiveApiKey => Provider switch
    {
        ApiProvider.Magpie => MagpieCustomApiKey.Trim() is { Length: > 0 } custom ? custom : MagpieDiscovery.Resolve().ApiKey,
        ApiProvider.OpenAICompatible => OpenAIApiKey.Trim(),
        ApiProvider.Gemini => GeminiApiKey.Trim(),
        _ => AnthropicApiKey.Trim(),
    };

    [JsonIgnore]
    public string ActiveModel
    {
        get
        {
            var raw = Provider switch
            {
                ApiProvider.Magpie => MagpieModel,
                ApiProvider.OpenAICompatible => OpenAIModel,
                ApiProvider.Gemini => GeminiModel,
                _ => AnthropicModel,
            };
            var trimmed = raw.Trim();
            return trimmed.Length == 0 ? Provider.DefaultModel() : trimmed;
        }
    }

    [JsonIgnore] public bool IsConfigured => Provider == ApiProvider.Magpie || ActiveApiKey.Length > 0;

    public ResolvedLanguagePair ResolvePair(string text) =>
        LanguageDetector.ResolvePair(text, SourceLanguage, TargetLanguage, CustomLanguageName);

    public ProviderConfig ToProviderConfig()
    {
        if (Provider == ApiProvider.Magpie) MagpieDiscovery.InvalidateCache();
        return new ProviderConfig(
            Provider, ActiveBaseUrl, MagpieLoopbackFallbackUrl, HasCustomMagpieOverride, ActiveApiKey, ActiveModel,
            Mode, TargetAgent, EnableHedgedRacing && Provider is ApiProvider.Magpie or ApiProvider.OpenAICompatible);
    }

    // ---- persistence

    public static AppSettings Load(string? path = null)
    {
        path ??= DefaultPath;
        AppSettings settings;
        try
        {
            settings = File.Exists(path)
                ? JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(path), JsonOptions) ?? new AppSettings()
                : new AppSettings();
        }
        catch (JsonException)
        {
            // Unreadable file: keep it for inspection and start from the defaults.
            try { File.Copy(path, path + ".broken", overwrite: true); } catch (IOException) { }
            settings = new AppSettings();
        }
        settings.FilePath = path;
        if (settings._openAIApiKey.Length == 0) settings._openAIApiKey = Env("OPENAI_API_KEY") ?? "";
        if (settings._geminiApiKey.Length == 0) settings._geminiApiKey = Env("GEMINI_API_KEY") ?? "";
        if (settings._anthropicApiKey.Length == 0) settings._anthropicApiKey = Env("ANTHROPIC_API_KEY") ?? "";
        return settings;
    }

    public void Save()
    {
        if (FilePath is null) return;
        lock (_saveGate)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            var tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(this, JsonOptions));
            File.Move(tmp, FilePath, overwrite: true);
        }
    }

    private void ScheduleSave()
    {
        if (FilePath is null) return;
        _saveTimer ??= new Timer(_ =>
        {
            try { Save(); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        });
        _saveTimer.Change(400, Timeout.Infinite);
    }

    private void Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
        ScheduleSave();
    }

    private static string? Env(string name) => Environment.GetEnvironmentVariable(name) is { Length: > 0 } v ? v : null;

    private static string ProtectOrEmpty(string plain) => plain.Length == 0 ? "" : Protector.Protect(plain);

    private static string UnprotectOrEmpty(string stored)
    {
        if (string.IsNullOrEmpty(stored)) return "";
        try { return Protector.Unprotect(stored); }
        catch (Exception) { return ""; } // another user / machine: the key has to be entered again
    }
}
