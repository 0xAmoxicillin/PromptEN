using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.CompilerServices;
using System.Windows.Threading;
using PromptEN.App.Native;
using PromptEN.App.Voice;
using PromptEN.Core;

namespace PromptEN.App;

public enum PanelTab { Translator, History, Settings }

public enum CapsuleMood { Idle, Working, Success, Error, Listening }

/// Where a finished translation goes besides the panel (macOS `TranslationDelivery`).
internal sealed record Delivery(Delivery.Kinds Kind, string Original = "", IntPtr Window = default, string? ProcessName = null, bool CopiedInside = false, bool IsEditor = false)
{
    public enum Kinds { Standard, ReplaceInPlace, Insert }

    public static readonly Delivery Standard = new(Kinds.Standard);
}

/// Windows twin of the macOS TranslatorViewModel: 秒译 with replace-in-place, streaming translation
/// with a typing pre-flight, voice input, history and the settings actions.
public sealed class MainViewModel : INotifyPropertyChanged
{
    private readonly Dispatcher _dispatcher;
    private readonly ForegroundTracker _foreground;
    private readonly ClipboardTracker _clipboard;
    private readonly ApiClient _api;
    private readonly DispatcherTimer _capsuleReset;
    private readonly DispatcherTimer _preflightDebounce;

    private CancellationTokenSource? _cts;
    private int _generation;
    private string? _inFlightSignature;
    private string? _lastOwnClipboardText;
    private Preflight? _preflight;
    private DateTime? _voicePressedAt;
    private IntPtr _voiceTarget;

    public AppSettings Settings { get; }
    public HistoryStore History { get; }
    public ObservableCollection<TranslationHistoryItem> HistoryItems { get; } = [];
    public VoiceInputEngine Voice { get; }
    public Updater Updater { get; }

    public event PropertyChangedEventHandler? PropertyChanged;
    public event Action? RequestShowPanel, RequestCollapse, RequestHideAll, VoiceSessionEnded, RequestScreenshot;

    internal MainViewModel(AppSettings settings, HistoryStore history, ForegroundTracker foreground, ClipboardTracker clipboard, Dispatcher dispatcher, ApiClient? api = null)
    {
        Settings = settings;
        History = history;
        _foreground = foreground;
        _clipboard = clipboard;
        _dispatcher = dispatcher;
        _api = api ?? ApiClient.Shared;
        Voice = new VoiceInputEngine(dispatcher);
        Voice.Partial += OnVoicePartial;
        Updater = new Updater(dispatcher);
        Updater.Changed += () =>
        {
            Raise(nameof(UpdateButtonText));
            Raise(nameof(UpdateStatus));
            Raise(nameof(UpdateStatusIsError));
            Raise(nameof(UpdateBusy));
            Raise(nameof(UpdateCanInstall));
        };
        _capsuleReset = new DispatcherTimer(DispatcherPriority.Normal, dispatcher);
        _capsuleReset.Tick += (_, _) =>
        {
            _capsuleReset.Stop();
            if (!IsTranslating && !IsVoiceActive) SetCapsule(CapsuleMood.Idle, null);
        };
        _preflightDebounce = new DispatcherTimer(DispatcherPriority.Background, dispatcher) { Interval = TimeSpan.FromMilliseconds(750) };
        _preflightDebounce.Tick += (_, _) =>
        {
            _preflightDebounce.Stop();
            StartPreflight();
        };
        foreach (var item in history.Items) HistoryItems.Add(item);
        history.Changed += () => _dispatcher.BeginInvoke(() =>
        {
            HistoryItems.Clear();
            foreach (var item in History.Items) HistoryItems.Add(item);
        });
        settings.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(AppSettings.TargetLanguage) or nameof(AppSettings.CustomLanguageName)) Raise(nameof(CapsuleText));
        };
    }

    // ------------------------------------------------------------------ observable state

    private string _sourceText = "";
    public string SourceText { get => _sourceText; set => Set(ref _sourceText, value); }
    private string _translatedText = "";
    public string TranslatedText { get => _translatedText; set { if (Set(ref _translatedText, value)) Raise(nameof(HasResult)); } }
    public bool HasResult => TranslatedText.Trim().Length > 0;
    private bool _isTranslating;
    public bool IsTranslating { get => _isTranslating; private set => Set(ref _isTranslating, value); }
    private string _statusMessage = "";
    public string StatusMessage { get => _statusMessage; set => Set(ref _statusMessage, value); }
    private bool _isStatusError;
    public bool IsStatusError { get => _isStatusError; set => Set(ref _isStatusError, value); }
    private bool _showCopiedToast;
    public bool ShowCopiedToast { get => _showCopiedToast; private set => Set(ref _showCopiedToast, value); }
    private PanelTab _activeTab = PanelTab.Translator;
    public PanelTab ActiveTab { get => _activeTab; set => Set(ref _activeTab, value); }
    private bool _isPanelOpen;
    public bool IsPanelOpen { get => _isPanelOpen; set => Set(ref _isPanelOpen, value); }
    private ResolvedLanguagePair _lastPair = new(AppLanguage.ZhHans, AppLanguage.EnUS, "");
    public ResolvedLanguagePair LastResolvedPair { get => _lastPair; private set => Set(ref _lastPair, value); }

    private CapsuleMood _mood = CapsuleMood.Idle;
    public CapsuleMood Mood { get => _mood; private set => Set(ref _mood, value); }
    private string? _capsuleMessage;
    public string CapsuleText => _capsuleMessage ?? (Settings.TargetLanguage == AppLanguage.SmartAuto
        ? "秒译剪贴板"
        : $"秒译→{Settings.TargetLanguage.ShortLabel(Settings.CustomLanguageName)}");

    private bool _isVoiceActive;
    public bool IsVoiceActive { get => _isVoiceActive; private set => Set(ref _isVoiceActive, value); }
    private bool _voiceIntoPanel;
    public bool VoiceIntoPanel { get => _voiceIntoPanel; private set => Set(ref _voiceIntoPanel, value); }

    private bool _isTestingConnection;
    public bool IsTestingConnection { get => _isTestingConnection; private set => Set(ref _isTestingConnection, value); }
    private string _testResult = "";
    public string TestResultMessage { get => _testResult; private set => Set(ref _testResult, value); }
    private bool _testSuccess;
    public bool TestResultSuccess { get => _testSuccess; private set => Set(ref _testSuccess, value); }
    private IReadOnlyList<string> _magpieModels = ApiProvider.Magpie.SuggestedModels();
    public IReadOnlyList<string> MagpieModels { get => _magpieModels; private set => Set(ref _magpieModels, value); }

    public ResolvedLanguagePair LivePair => Settings.ResolvePair(SourceText);

    // ------------------------------------------------------------------ capsule

    internal void SetCapsule(CapsuleMood mood, string? message)
    {
        _capsuleReset.Stop();
        Mood = mood;
        // The capsule draws its own circled check for success, so the text drops its leading ✓.
        _capsuleMessage = mood == CapsuleMood.Success ? message?.TrimStart('✓', ' ') : message;
        Raise(nameof(CapsuleText));
    }

    private void Flash(CapsuleMood mood, string message, double seconds)
    {
        SetCapsule(mood, message);
        _capsuleReset.Interval = TimeSpan.FromSeconds(seconds);
        _capsuleReset.Start();
        if (mood == CapsuleMood.Success)
        {
            ShowCopiedToast = true;
            var timer = new DispatcherTimer(DispatcherPriority.Normal, _dispatcher) { Interval = TimeSpan.FromSeconds(seconds) };
            timer.Tick += (_, _) =>
            {
                timer.Stop();
                ShowCopiedToast = false;
            };
            timer.Start();
        }
    }

    // ------------------------------------------------------------------ 秒译 (capsule label / hotkey)

    /// Capsule label: finishes a running voice session, otherwise it is 秒译.
    public void CapsulePrimaryTapped()
    {
        if (Voice.IsActive) FinishVoice();
        else QuickTranslateClipboard();
    }

    public void QuickTranslateClipboard()
    {
        var clip = ClipboardOps.GetText()?.Trim();
        if (string.IsNullOrEmpty(clip))
        {
            Flash(CapsuleMood.Error, "剪贴板为空", 2.0);
            return;
        }
        var keepInCapsule = !IsPanelOpen;
        var text = clip;
        var delivery = Delivery.Standard;
        if (keepInCapsule && clip != _lastOwnClipboardText)
        {
            var process = _foreground.ProcessName;
            var copiedInside = _clipboard.WasCopiedInside(_foreground.ProcessId);
            var isEditor = ReplaceLogic.IsCodeEditor(process, _foreground.ProcessPath);
            if (copiedInside && (ReplaceLogic.IsTerminal(process) || isEditor))
            {
                var cleaned = ReplaceLogic.CleanTerminalSelection(clip);
                if (cleaned.Length > 0) text = cleaned;
            }
            delivery = new Delivery(Delivery.Kinds.ReplaceInPlace, clip, _foreground.Window, process, copiedInside, isEditor);
        }
        SourceText = text;
        TranslateInternal(text, null, keepInCapsule, delivery);
    }

    // ------------------------------------------------------------------ panel translation

    public void TranslateNow(ResolvedLanguagePair? forcedPair = null)
    {
        var trimmed = SourceText.Trim();
        if (trimmed.Length == 0)
        {
            StatusMessage = "请先输入或粘贴任意语言文本";
            IsStatusError = true;
            return;
        }
        TranslateInternal(trimmed, forcedPair, false, Delivery.Standard);
    }

    public void PasteFromClipboardAndTranslate()
    {
        var clip = ClipboardOps.GetText()?.Trim();
        if (string.IsNullOrEmpty(clip))
        {
            StatusMessage = "剪贴板为空";
            IsStatusError = true;
            return;
        }
        ActiveTab = PanelTab.Translator;
        SourceText = clip;
        TranslateNow();
    }

    private string Signature(string text, ResolvedLanguagePair pair, ProviderConfig cfg, bool spoken) =>
        $"{cfg.Provider.RawValue()}|{cfg.Model}|{pair.CacheSignature}|{cfg.Mode.RawValue()}|{cfg.Agent.RawValue()}|{spoken}|{text}";

    private async void TranslateInternal(string text, ResolvedLanguagePair? forcedPair, bool keepInCapsule, Delivery delivery, bool spoken = false)
    {
        if (!Settings.IsConfigured)
        {
            ShowSettingsWithError("请先配置 API Key");
            return;
        }
        var pair = forcedPair ?? Settings.ResolvePair(text);
        LastResolvedPair = pair;
        var cfg = Settings.ToProviderConfig();
        var signature = Signature(text, pair, cfg, spoken);
        // Enter again while this very request is still streaming: let it finish.
        if (IsTranslating && _inFlightSignature == signature) return;

        var generation = ++_generation;
        _inFlightSignature = signature;
        _preflightDebounce.Stop();
        _cts?.Cancel();
        var cts = _cts = new CancellationTokenSource();
        IsTranslating = true;
        IsStatusError = false;
        ShowCopiedToast = false;
        TranslatedText = "";
        StatusMessage = $"⚡ {pair.Badge} 转换中...";
        SetCapsule(CapsuleMood.Working, $"{pair.Badge}...");
        var watch = Stopwatch.StartNew();

        void ShowPartial(string partial)
        {
            if (generation != _generation || !IsTranslating) return;
            StatusMessage = $"⚡ 输出{pair.TargetNoun}...";
            SetCapsule(CapsuleMood.Working, "输出中...");
            TranslatedText = partial;
        }

        Task<string> Stream() => _api.StreamTranslateAsync(
            text, pair, cfg,
            onChunk: partial => _dispatcher.BeginInvoke(() => ShowPartial(partial)),
            onThinking: () => _dispatcher.BeginInvoke(() =>
            {
                if (generation != _generation || !IsTranslating || TranslatedText.Length > 0) return;
                StatusMessage = $"⚡ 极速推理 ({pair.Badge})...";
                SetCapsule(CapsuleMood.Working, "推理中...");
            }),
            spoken: spoken, ct: cts.Token);

        try
        {
            string result;
            if (_preflight is { } pre && pre.Signature == signature)
            {
                // The speculative request for this exact text is already streaming: mirror it.
                pre.Sink = ShowPartial;
                if (pre.Latest.Length > 0) ShowPartial(pre.Latest);
                try
                {
                    result = await pre.Task;
                }
                catch (Exception) when (!cts.IsCancellationRequested)
                {
                    result = await Stream();
                }
                finally
                {
                    if (_preflight == pre) _preflight = null;
                }
            }
            else
            {
                _preflight?.Cancel();
                _preflight = null;
                result = await Stream();
            }

            if (generation != _generation) return;
            _inFlightSignature = null;
            TranslatedText = result;
            IsTranslating = false;
            History.Add(TranslationHistoryItem.Create(text, result, pair, Settings.Mode, Settings.TargetAgent));

            if (delivery.Kind != Delivery.Kinds.Standard)
            {
                Deliver(result, pair, delivery);
                return;
            }
            var elapsed = $"{watch.Elapsed.TotalSeconds:0.0}s";
            if (Settings.AutoCopyResult || keepInCapsule)
            {
                CopyToClipboard(result);
                StatusMessage = $"✓ 已复制{pair.TargetNoun} · {elapsed}";
                Flash(CapsuleMood.Success, $"✓ 已复制{pair.TargetNoun}", 2.8);
            }
            else
            {
                StatusMessage = $"{pair.Badge} · {elapsed}";
                Flash(CapsuleMood.Success, "✓ 转换完成", 2.2);
            }
        }
        catch (OperationCanceledException)
        {
            if (generation != _generation) return;
            _inFlightSignature = null;
            IsTranslating = false;
            StatusMessage = "已取消";
            SetCapsule(CapsuleMood.Idle, null);
        }
        catch (Exception e)
        {
            // A newer request (or stop / clear) already owns the UI: stay silent.
            if (generation != _generation) return;
            _inFlightSignature = null;
            IsTranslating = false;
            IsStatusError = true;
            StatusMessage = e.Message;
            Flash(CapsuleMood.Error, "请求失败", 2.6);
        }
    }

    // ------------------------------------------------------------------ typing pre-flight

    private sealed class Preflight(string signature, CancellationTokenSource cts)
    {
        public string Signature { get; } = signature;
        public Task<string> Task { get; set; } = System.Threading.Tasks.Task.FromResult("");
        public string Latest { get; private set; } = "";
        public Action<string>? Sink { get; set; }

        public void Push(string partial)
        {
            Latest = partial;
            Sink?.Invoke(partial);
        }

        public void Cancel() => cts.Cancel();
    }

    /// Called by the panel when the user edits the input (not when PromptEN sets it).
    public void OnSourceTextEdited()
    {
        _preflightDebounce.Stop();
        if (Settings.EnableTypingPreFlight && IsPanelOpen && ActiveTab == PanelTab.Translator && Settings.IsConfigured)
        {
            _preflightDebounce.Start();
        }
    }

    private void StartPreflight()
    {
        if (IsTranslating) return;
        var text = SourceText.Trim();
        if (text.Length is < 4 or > 400) return;
        var pair = Settings.ResolvePair(text);
        var cfg = Settings.ToProviderConfig();
        var signature = Signature(text, pair, cfg, false);
        if (_preflight?.Signature == signature) return;
        _preflight?.Cancel();
        var cts = new CancellationTokenSource();
        var pre = new Preflight(signature, cts);
        pre.Task = _api.StreamTranslateAsync(text, pair, cfg, partial => _dispatcher.BeginInvoke(() => pre.Push(partial)), ct: cts.Token);
        pre.Task.ContinueWith(t => _ = t.Exception, TaskContinuationOptions.OnlyOnFaulted);
        _preflight = pre;
    }

    // ------------------------------------------------------------------ delivery (替换原文 / 语音直输)

    private async void Deliver(string result, ResolvedLanguagePair pair, Delivery delivery)
    {
        var noun = pair.TargetNoun;
        if (delivery.Kind == Delivery.Kinds.Insert)
        {
            // Re-resolve at delivery time: the user may have moved to another app while the
            // dictation was still being transcribed or translated.
            RunDelivery(result, LiveExternalWindow(delivery.Window), 0, false, $"✓ 已输入{noun}", "已复制 · Ctrl+V 粘贴");
            return;
        }
        // The translation stays on the clipboard either way (the 1.0 behaviour).
        CopyToClipboard(result);
        var alreadyTarget = ReplaceLogic.IsAlreadyInTarget(delivery.Original, pair);
        var wantsReplace = Settings.ReplaceOriginalOnQuickTranslate && !pair.IsToChinese && !alreadyTarget;
        var plan = wantsReplace
            ? await UiaProbe.PlanAsync(delivery.Original, delivery.ProcessName, delivery.CopiedInside, delivery.IsEditor)
            : ReplacePlan.CopyOnly;
        switch (plan)
        {
            case ReplacePlan.DeleteThenPaste:
                RunDelivery(result, delivery.Window, ReplaceLogic.DeleteCount(delivery.Original), false, $"✓ 已替换为{noun}", $"✓ 已复制{noun}");
                break;
            case ReplacePlan.PasteOverSelection:
                RunDelivery(result, delivery.Window, 0, false, $"✓ 已替换为{noun}", $"✓ 已复制{noun}");
                break;
            case ReplacePlan.PasteAtCaret:
                RunDelivery(result, delivery.Window, 0, false, $"✓ 已粘贴{noun}", $"✓ 已复制{noun}");
                break;
            default:
                StatusMessage = $"✓ 已复制{noun}";
                Flash(CapsuleMood.Success, $"✓ 已复制{noun}", 2.8);
                break;
        }
    }

    /// The window the user is in right now, falling back to the window captured when the action began.
    private IntPtr LiveExternalWindow(IntPtr fallback)
    {
        var live = _foreground.Window;
        return live != IntPtr.Zero && Win32.IsWindow(live) ? live : fallback;
    }

    private async void RunDelivery(string text, IntPtr window, int deleteCount, bool restoreClipboard, string done, string fallback)
    {
        SetCapsule(CapsuleMood.Working, deleteCount > 0 ? "替换中..." : "输入中...");
        var ok = await InputInjector.DeliverAsync(text, window, deleteCount, restoreClipboard);
        if (ok)
        {
            // The pasted text stays on the clipboard: remember it as ours so 秒译 does not
            // mistake it for something the user just copied.
            _lastOwnClipboardText = text.Trim();
            StatusMessage = done;
            Flash(CapsuleMood.Success, done, 2.6);
        }
        else
        {
            CopyToClipboard(text);
            StatusMessage = fallback;
            Flash(CapsuleMood.Success, fallback, 3.0);
        }
    }

    public void CopyToClipboard(string text)
    {
        var trimmed = text.Trim();
        if (trimmed.Length == 0) return;
        if (ClipboardOps.SetText(trimmed)) _lastOwnClipboardText = trimmed;
    }

    /// 切回粘贴: the original was typed in PromptEN, so nothing needs deleting: paste straight back.
    public async void CopyAndReturn()
    {
        var text = TranslatedText.Trim();
        if (text.Length == 0) return;
        CopyToClipboard(text);
        var noun = LastResolvedPair.TargetNoun;
        StatusMessage = $"✓ 已复制{noun}";
        var target = _foreground.Window;
        if (Settings.AutoCollapseToCapsule) RequestCollapse?.Invoke();
        else RequestHideAll?.Invoke();
        if (Settings.AutoPasteOnReturn)
        {
            if (await InputInjector.DeliverAsync(text, target, 0, false)) Flash(CapsuleMood.Success, $"✓ 已粘贴{noun}", 2.2);
        }
        else
        {
            await InputInjector.BringToFrontAsync(target);
        }
    }

    /// 截图翻译 entry: the app hides PromptEN, captures a screen region and OCRs it.
    public void RequestScreenshotTranslation() => RequestScreenshot?.Invoke();

    // ------------------------------------------------------------------ voice input (语音输入)

    /// Mic key / menu: tap to start (stops by itself after a pause), tap again to finish now.
    public void ToggleVoice(bool intoPanel)
    {
        if (Voice.IsActive) FinishVoice();
        else StartVoice(intoPanel, handsFree: true);
    }

    /// Right Ctrl held: push-to-talk until released.
    public void VoiceKeyPressed(bool intoPanel)
    {
        if (Voice.IsActive)
        {
            _voicePressedAt = null;
            FinishVoice();
            return;
        }
        _voicePressedAt = DateTime.UtcNow;
        StartVoice(intoPanel, handsFree: false);
    }

    public void VoiceKeyReleased()
    {
        if (_voicePressedAt is null) return;
        _voicePressedAt = null;
        if (Voice.IsActive) FinishVoice();
    }

    /// Right Ctrl turned out to be part of a shortcut: drop that session silently.
    public void VoiceKeySpoiled()
    {
        if (_voicePressedAt is null || !Voice.IsActive) return;
        _voicePressedAt = null;
        Voice.Cancel();
        EndVoiceSession();
    }

    public void FinishVoice()
    {
        if (!Voice.IsActive) return;
        SetCapsule(CapsuleMood.Working, "识别中...");
        Voice.Stop();
    }

    public void CancelVoice()
    {
        if (!Voice.IsActive) return;
        Voice.Cancel();
        EndVoiceSession();
        Flash(CapsuleMood.Error, "已取消语音", 1.4);
    }

    private void StartVoice(bool intoPanel, bool handsFree)
    {
        if (!intoPanel && Settings.VoiceTranslateBeforeInsert && !Settings.IsConfigured)
        {
            ShowSettingsWithError("请先配置 API Key");
            return;
        }
        VoiceIntoPanel = intoPanel;
        _voiceTarget = intoPanel ? IntPtr.Zero : LiveExternalWindow(IntPtr.Zero);
        IsVoiceActive = true;
        SetCapsule(CapsuleMood.Listening, "正在听…");
        if (intoPanel)
        {
            StatusMessage = "🎙 正在听…说完再点一次麦克风";
            IsStatusError = false;
        }
        Voice.Start(Settings.VoiceLocale, handsFree, VoiceFinished);
    }

    private void OnVoicePartial(string text)
    {
        if (!IsVoiceActive) return;
        var trimmed = text.Trim();
        SetCapsule(CapsuleMood.Listening, trimmed.Length <= 11 ? (trimmed.Length == 0 ? "正在听…" : trimmed) : "…" + trimmed[^11..]);
        if (VoiceIntoPanel) SourceText = text;
    }

    private void VoiceFinished(string? text, VoiceError? error)
    {
        var intoPanel = VoiceIntoPanel;
        var capturedTarget = _voiceTarget;
        EndVoiceSession();
        if (error is not null || text is null)
        {
            error ??= new VoiceError(VoiceErrorKind.NothingHeard);
            if (intoPanel)
            {
                StatusMessage = error.Message;
                IsStatusError = true;
            }
            Flash(CapsuleMood.Error, error.Short, 2.8);
            if (error.SettingsUri is { } uri) OpenUri(uri);
            return;
        }
        if (intoPanel)
        {
            SourceText = text;
            TranslateInternal(text, null, false, Delivery.Standard, spoken: true);
        }
        else if (Settings.VoiceTranslateBeforeInsert)
        {
            SourceText = text;
            TranslateInternal(text, null, true, new Delivery(Delivery.Kinds.Insert, Window: LiveExternalWindow(capturedTarget)), spoken: true);
        }
        else
        {
            RunDelivery(text, LiveExternalWindow(capturedTarget), 0, false, "✓ 已输入原话", "已复制 · Ctrl+V 粘贴");
        }
    }

    private void EndVoiceSession()
    {
        IsVoiceActive = false;
        VoiceIntoPanel = false;
        _voiceTarget = IntPtr.Zero;
        _voicePressedAt = null;
        if (Mood == CapsuleMood.Listening) SetCapsule(CapsuleMood.Idle, null);
        VoiceSessionEnded?.Invoke();
    }

    // ------------------------------------------------------------------ app updates

    public string UpdateVersionText => $"当前版本 v{Updater.CurrentVersion}";
    public string UpdateButtonText => Updater.ButtonText;
    public string UpdateStatus => Updater.Status;
    public bool UpdateStatusIsError => Updater.StatusIsError;
    public bool UpdateBusy => Updater.IsBusy;
    public bool UpdateCanInstall => Updater.CanInstall;

    public void UpdateAction()
    {
        if (Updater.CanInstall) Updater.InstallAndRestart();
        else _ = Updater.CheckAsync(manual: true);
    }

    public void AutoCheckUpdatesIfNeeded() => Updater.AutoCheckIfNeeded(Settings);

    // ------------------------------------------------------------------ misc actions

    public void SwapDirection()
    {
        var output = TranslatedText.Trim();
        if (output.Length > 0)
        {
            var reverse = new ResolvedLanguagePair(LastResolvedPair.Target, LastResolvedPair.DetectedSource, Settings.CustomLanguageName);
            if (Settings.TargetLanguage != AppLanguage.SmartAuto)
            {
                Settings.SourceLanguage = reverse.DetectedSource;
                Settings.TargetLanguage = reverse.Target;
            }
            SourceText = output;
            TranslatedText = "";
            TranslateNow(reverse);
            return;
        }
        if (Settings.SourceLanguage == AppLanguage.Auto && Settings.TargetLanguage == AppLanguage.SmartAuto)
        {
            Settings.SourceLanguage = AppLanguage.EnUS;
            Settings.TargetLanguage = AppLanguage.ZhHans;
        }
        else if (Settings.SourceLanguage == AppLanguage.Auto)
        {
            var previousTarget = Settings.TargetLanguage;
            Settings.SourceLanguage = previousTarget;
            Settings.TargetLanguage = previousTarget.IsChinese() ? AppLanguage.EnUS : AppLanguage.ZhHans;
        }
        else if (Settings.TargetLanguage == AppLanguage.SmartAuto)
        {
            var previousSource = Settings.SourceLanguage;
            Settings.SourceLanguage = AppLanguage.Auto;
            Settings.TargetLanguage = previousSource;
        }
        else
        {
            (Settings.SourceLanguage, Settings.TargetLanguage) = (Settings.TargetLanguage, Settings.SourceLanguage);
        }
        if (SourceText.Trim().Length > 0) TranslateNow();
    }

    public void StopTranslation()
    {
        _generation++;
        _inFlightSignature = null;
        _cts?.Cancel();
        _preflight?.Cancel();
        _preflight = null;
        IsTranslating = false;
        StatusMessage = "已停止";
        SetCapsule(CapsuleMood.Idle, null);
    }

    public void ClearAll()
    {
        _generation++;
        _inFlightSignature = null;
        _cts?.Cancel();
        _preflight?.Cancel();
        _preflight = null;
        IsTranslating = false;
        SourceText = "";
        TranslatedText = "";
        StatusMessage = "";
        IsStatusError = false;
        ShowCopiedToast = false;
        SetCapsule(CapsuleMood.Idle, null);
    }

    public void LoadHistoryItem(TranslationHistoryItem item)
    {
        ClearAll();
        SourceText = item.SourceText;
        TranslatedText = item.ResultText;
        ActiveTab = PanelTab.Translator;
    }

    public void DeleteHistoryItem(TranslationHistoryItem item) => History.Remove(item.Id);

    public async void TestConnection()
    {
        if (!Settings.IsConfigured)
        {
            TestResultSuccess = false;
            TestResultMessage = "请先填写 API Key";
            return;
        }
        IsTestingConnection = true;
        TestResultSuccess = false;
        TestResultMessage = "测试中...";
        var watch = Stopwatch.StartNew();
        try
        {
            var output = await _api.StreamTranslateAsync("先别改代码，检查鉴权中间件是否存在越权漏洞。",
                new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, ""), Settings.ToProviderConfig(), _ => { }, bypassCache: true);
            TestResultSuccess = true;
            TestResultMessage = $"✓ 连通 ({watch.ElapsedMilliseconds}ms)：{output}";
        }
        catch (Exception e)
        {
            TestResultMessage = e.Message;
        }
        finally
        {
            IsTestingConnection = false;
        }
    }

    public async void Prewarm()
    {
        if (!Settings.IsConfigured) return;
        var models = await _api.PrewarmAsync(Settings.ToProviderConfig());
        if (models is { Count: > 0 }) MagpieModels = models;
    }

    private void ShowSettingsWithError(string message)
    {
        ActiveTab = PanelTab.Settings;
        StatusMessage = message;
        IsStatusError = true;
        RequestShowPanel?.Invoke();
    }

    /// First launch on a PC without a Magpie gateway: open the settings with a hint instead of
    /// letting the first translation fail against the default provider.
    internal void ShowFirstRunHintIfNeeded()
    {
        if (Settings.Provider != ApiProvider.Magpie || Settings.HasCustomMagpieOverride) return;
        if (MagpieDiscovery.Resolve().IsGatewayDetected) return;
        ActiveTab = PanelTab.Settings;
        StatusMessage = "未检测到本机 Magpie：请选择服务商（OpenAI 兼容 / Gemini / Claude）并填入 API Key";
        IsStatusError = false;
        RequestShowPanel?.Invoke();
    }

    internal static void OpenUri(string uri)
    {
        try { Process.Start(new ProcessStartInfo(uri) { UseShellExecute = true }); }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { }
    }

    // ------------------------------------------------------------------ INotifyPropertyChanged

    private bool Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value;
        Raise(name);
        return true;
    }

    private void Raise(string? name) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}
