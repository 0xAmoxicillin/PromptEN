using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Speech.Recognition;
using System.Text;
using System.Windows.Threading;
using Windows.Globalization;
using Windows.Media.SpeechRecognition;

namespace PromptEN.App.Voice;

public enum VoiceErrorKind { MicDenied, OnlineSpeechOff, LanguageMissing, NoMicrophone, Network, NothingHeard, Failed }

public sealed record VoiceError(VoiceErrorKind Kind, string Detail = "")
{
    /// Short enough for the capsule.
    public string Short => Kind switch
    {
        VoiceErrorKind.MicDenied => "麦克风未授权",
        VoiceErrorKind.OnlineSpeechOff => "请开联机语音识别",
        VoiceErrorKind.LanguageMissing => "未装中文语音包",
        VoiceErrorKind.NoMicrophone => "没有可用麦克风",
        VoiceErrorKind.Network => "语音识别需联网",
        VoiceErrorKind.NothingHeard => "没听清，再说一次",
        _ => "语音识别失败",
    };

    public string Message => Kind switch
    {
        VoiceErrorKind.MicDenied => "请在 设置 › 隐私和安全性 › 麦克风 中打开「允许桌面应用访问麦克风」。",
        VoiceErrorKind.OnlineSpeechOff => "Windows 听写需要在 设置 › 隐私和安全性 › 语音 中打开「联机语音识别」；也可以安装中文语音识别包，使用离线识别。",
        VoiceErrorKind.LanguageMissing => "请在 设置 › 时间和语言 › 语言和区域 › 中文(简体) › 语言选项 中安装「语音识别」后重试。",
        VoiceErrorKind.NoMicrophone => "没有检测到麦克风，请连接耳机或外接麦克风。",
        VoiceErrorKind.Network => "Windows 听写需要网络连接，请检查网络后再试。",
        VoiceErrorKind.NothingHeard => "没有识别到语音，靠近麦克风再说一次。",
        _ => $"语音识别失败：{Detail}",
    };

    public string? SettingsUri => Kind switch
    {
        VoiceErrorKind.MicDenied => "ms-settings:privacy-microphone",
        VoiceErrorKind.OnlineSpeechOff => "ms-settings:privacy-speech",
        VoiceErrorKind.LanguageMissing => "ms-settings:regionlanguage",
        _ => null,
    };
}

/// Windows dictation for one session at a time: partial text while speaking, final text at the end.
/// Hands-free sessions stop after a 10 s pause with no new text; push-to-talk sessions stop on Stop().
///
/// Primary engine is the in-box desktop speech recognizer (System.Speech / SAPI): it works offline and
/// does not need MSIX package identity, so it runs in this unpackaged single-exe app. If no desktop
/// recognizer matches the language (or it cannot start), it falls back to Windows.Media.SpeechRecognition
/// (the Win+H online dictation engine) for systems where that API is available.
public sealed class VoiceInputEngine
{
    public enum Phase { Idle, Starting, Listening, Finishing }

    private readonly Dispatcher _dispatcher;
    private readonly StringBuilder _committed = new();

    // WinRT (online dictation) backend
    private Windows.Media.SpeechRecognition.SpeechRecognizer? _recognizer;

    // SAPI desktop backend
    private SpeechRecognitionEngine? _sapi;
    private DispatcherTimer? _sapiWatch;
    private DateTime _startedAt;
    private DateTime _lastActivityAt;
    private bool _sapiHandsFree;

    private Action<string?, VoiceError?>? _completion;
    private DispatcherTimer? _deadline;
    private string _hypothesis = "";
    private int _session;
    private bool _simulated;

    public Phase Current { get; private set; } = Phase.Idle;
    public bool IsActive => Current != Phase.Idle;
    public string Transcript => (_committed + _hypothesis).Trim();

    public event Action<string>? Partial;

    public VoiceInputEngine(Dispatcher dispatcher) => _dispatcher = dispatcher;

    /// `completion` runs on the UI thread with either the text or an error (never both).
    public void Start(string locale, bool handsFree, Action<string?, VoiceError?> completion)
    {
        if (Current != Phase.Idle) return;
        var id = ++_session;
        Current = Phase.Starting;
        _committed.Clear();
        _hypothesis = "";
        _completion = completion;
        if (Environment.GetEnvironmentVariable("PROMPTEN_FAKE_TRANSCRIPT") is { Length: > 0 } fake)
        {
            Simulate(fake, handsFree, id);
            return;
        }
        var sapiError = TryStartSapi(locale, handsFree, id);
        if (sapiError is null) return; // listening on the desktop recognizer already
        _ = BeginWinRtAsync(locale, handsFree, id, sapiError);
    }

    /// Ends capture and delivers what was heard (waits up to 1.6 s for the final phrase).
    public void Stop()
    {
        switch (Current)
        {
            case Phase.Starting:
                Finish(_session, new VoiceError(VoiceErrorKind.NothingHeard));
                return;
            case Phase.Listening:
                Current = Phase.Finishing;
                var id = _session;
                if (_simulated)
                {
                    Finish(id, null);
                    return;
                }
                Arm(TimeSpan.FromSeconds(1.6), () => Finish(id, null));
                if (_sapi is { } sapi)
                {
                    try { sapi.RecognizeAsyncStop(); }
                    catch (Exception e) when (e is InvalidOperationException or COMException or ObjectDisposedException) { }
                    return;
                }
                if (_recognizer is { } recognizer) _ = StopSessionAsync(recognizer);
                return;
        }
    }

    public void Cancel()
    {
        if (Current == Phase.Idle) return;
        _completion = null;
        Teardown(cancel: true);
    }

    // ------------------------------------------------------------------ SAPI desktop backend

    private VoiceError? TryStartSapi(string locale, bool handsFree, int id)
    {
        SpeechRecognitionEngine? engine = null;
        try
        {
            var installed = SpeechRecognitionEngine.InstalledRecognizers();
            CultureInfo wanted;
            try { wanted = CultureInfo.GetCultureInfo(locale); }
            catch (CultureNotFoundException) { wanted = CultureInfo.GetCultureInfo("zh-CN"); }

            var info = installed.FirstOrDefault(r => string.Equals(r.Culture.Name, wanted.Name, StringComparison.OrdinalIgnoreCase))
                       ?? installed.FirstOrDefault(r => string.Equals(r.Culture.Name, wanted.Name.Replace('_', '-'), StringComparison.OrdinalIgnoreCase));
            if (info is null)
            {
                var names = installed.Count == 0 ? "无" : string.Join(", ", installed.Select(r => r.Culture.Name));
                return new VoiceError(VoiceErrorKind.LanguageMissing, $"SAPI: {names}");
            }

            engine = new SpeechRecognitionEngine(info);
            engine.LoadGrammar(new DictationGrammar());
            engine.InitialSilenceTimeout = TimeSpan.FromSeconds(10);
            engine.BabbleTimeout = TimeSpan.FromSeconds(10);
            engine.EndSilenceTimeout = TimeSpan.FromMilliseconds(handsFree ? 900 : 650);
            engine.EndSilenceTimeoutAmbiguous = TimeSpan.FromMilliseconds(handsFree ? 1400 : 1000);
            engine.SpeechHypothesized += (_, e) => OnSapiHypothesis(id, e.Result?.Text ?? "");
            engine.SpeechRecognized += (_, e) => OnSapiResult(id, e.Result);
            engine.RecognizeCompleted += (_, e) => OnSapiCompleted(id, e);
            engine.SetInputToDefaultAudioDevice();

            _sapi = engine;
            _sapiHandsFree = handsFree;
            _startedAt = DateTime.UtcNow;
            _lastActivityAt = _startedAt;
            engine.RecognizeAsync(RecognizeMode.Multiple);
            Current = Phase.Listening;
            StartSapiWatch();
            return null;
        }
        catch (Exception e)
        {
            try { engine?.Dispose(); } catch { /* ignore */ }
            _sapi = null;
            return FromSapiException(e);
        }
    }

    private void OnSapiHypothesis(int id, string text) => Post(id, () =>
    {
        if (Current != Phase.Listening || string.IsNullOrWhiteSpace(text)) return;
        _lastActivityAt = DateTime.UtcNow;
        _hypothesis = text.Trim();
        Partial?.Invoke(Transcript);
    });

    private void OnSapiResult(int id, RecognitionResult result)
    {
        var text = result?.Text?.Trim() ?? "";
        if (text.Length == 0 || result!.Confidence < 0.05f) return;
        Post(id, () =>
        {
            if (Current is not (Phase.Listening or Phase.Finishing)) return;
            _lastActivityAt = DateTime.UtcNow;
            AppendPhrase(text);
            _hypothesis = "";
            Partial?.Invoke(Transcript);
        });
    }

    private void OnSapiCompleted(int id, RecognizeCompletedEventArgs e) => Post(id, () =>
    {
        if (Current == Phase.Idle) return;
        if (e.Cancelled) { Finish(id, null); return; }
        Finish(id, e.Error is null ? null : FromSapiException(e.Error));
    });

    private void AppendPhrase(string text)
    {
        if (_committed.Length > 0 && IsAsciiWord(_committed[^1]) && IsAsciiWord(text[0])) _committed.Append(' ');
        _committed.Append(text);
    }

    private static bool IsAsciiWord(char c) => c is (>= 'a' and <= 'z') or (>= 'A' and <= 'Z') or (>= '0' and <= '9');

    private void StartSapiWatch()
    {
        _sapiWatch?.Stop();
        _sapiWatch = new DispatcherTimer(DispatcherPriority.Normal, _dispatcher) { Interval = TimeSpan.FromMilliseconds(250) };
        _sapiWatch.Tick += (_, _) =>
        {
            if (Current != Phase.Listening) return;
            var now = DateTime.UtcNow;
            if ((_sapiHandsFree && now - _lastActivityAt >= TimeSpan.FromSeconds(10))
                || now - _startedAt >= TimeSpan.FromSeconds(120))
            {
                Stop();
            }
        };
        _sapiWatch.Start();
    }

    private static VoiceError FromSapiException(Exception e)
    {
        if (e is InvalidOperationException or COMException)
        {
            var msg = e.Message;
            if (e is InvalidOperationException && msg.Contains("audio", StringComparison.OrdinalIgnoreCase))
                return new VoiceError(VoiceErrorKind.NoMicrophone, msg);
            if (e is COMException ce)
            {
                return (uint)ce.HResult switch
                {
                    0x80045509 => new VoiceError(VoiceErrorKind.OnlineSpeechOff, msg),
                    0x80070005 => new VoiceError(VoiceErrorKind.MicDenied, msg),
                    _ when msg.Contains("microphone", StringComparison.OrdinalIgnoreCase) || msg.Contains("audio", StringComparison.OrdinalIgnoreCase)
                        => new VoiceError(VoiceErrorKind.NoMicrophone, msg),
                    _ => new VoiceError(VoiceErrorKind.Failed, $"SAPI: {msg}"),
                };
            }
        }
        return new VoiceError(VoiceErrorKind.Failed, $"SAPI: {e.Message}");
    }

    // ------------------------------------------------------------------ WinRT dictation fallback

    private async Task BeginWinRtAsync(string locale, bool handsFree, int id, VoiceError sapiError)
    {
        try
        {
            var recognizer = new Windows.Media.SpeechRecognition.SpeechRecognizer(new Language(locale));
            recognizer.Constraints.Add(new SpeechRecognitionTopicConstraint(SpeechRecognitionScenario.Dictation, "dictation"));
            var compiled = await recognizer.CompileConstraintsAsync();
            if (compiled.Status != SpeechRecognitionResultStatus.Success)
            {
                recognizer.Dispose();
                Post(id, () => Finish(id, PreferError(FromStatus(compiled.Status), sapiError)));
                return;
            }
            recognizer.Timeouts.InitialSilenceTimeout = TimeSpan.FromSeconds(10);
            recognizer.ContinuousRecognitionSession.AutoStopSilenceTimeout = handsFree ? TimeSpan.FromSeconds(10) : TimeSpan.FromMinutes(2);
            recognizer.HypothesisGenerated += (_, e) => Post(id, () =>
            {
                if (Current is not (Phase.Listening or Phase.Starting or Phase.Finishing)) return;
                _hypothesis = e.Hypothesis.Text;
                Partial?.Invoke(Transcript);
            });
            recognizer.ContinuousRecognitionSession.ResultGenerated += (_, e) => Post(id, () =>
            {
                if (Current is not (Phase.Listening or Phase.Starting or Phase.Finishing)) return;
                if (e.Result.Status == SpeechRecognitionResultStatus.Success
                    && e.Result.Confidence != SpeechRecognitionConfidence.Rejected
                    && e.Result.Text.Length > 0)
                {
                    AppendPhrase(e.Result.Text.Trim());
                }
                _hypothesis = "";
                Partial?.Invoke(Transcript);
            });
            recognizer.ContinuousRecognitionSession.Completed += (_, e) => Post(id, () =>
                Finish(id, e.Status is SpeechRecognitionResultStatus.Success or SpeechRecognitionResultStatus.UserCanceled
                           or SpeechRecognitionResultStatus.TimeoutExceeded
                    ? null
                    : PreferError(FromStatus(e.Status), sapiError)));
            _recognizer = recognizer;
            await recognizer.ContinuousRecognitionSession.StartAsync();
            Post(id, () =>
            {
                if (Current == Phase.Starting) Current = Phase.Listening;
                Arm(TimeSpan.FromSeconds(120), Stop); // hard cap
            });
        }
        catch (Exception e)
        {
            Post(id, () => Finish(id, PreferError(FromException(e), sapiError)));
        }
    }

    private static VoiceError PreferError(VoiceError winrt, VoiceError sapi)
    {
        if (winrt.Kind != VoiceErrorKind.Failed) return winrt;
        if (sapi.Kind != VoiceErrorKind.Failed) return sapi;
        return new VoiceError(VoiceErrorKind.Failed, $"Windows 听写：{winrt.Detail}；离线识别：{sapi.Detail}");
    }

    private static async Task StopSessionAsync(Windows.Media.SpeechRecognition.SpeechRecognizer recognizer)
    {
        try { await recognizer.ContinuousRecognitionSession.StopAsync(); }
        catch (Exception e) when (e is InvalidOperationException or COMException) { }
    }

    // ------------------------------------------------------------------ simulation & shared lifecycle

    private void Simulate(string text, bool handsFree, int id)
    {
        _simulated = true;
        Current = Phase.Listening;
        var shown = 0;
        var timer = new DispatcherTimer(DispatcherPriority.Normal, _dispatcher) { Interval = TimeSpan.FromMilliseconds(90) };
        timer.Tick += (_, _) =>
        {
            if (id != _session || Current != Phase.Listening)
            {
                timer.Stop();
                return;
            }
            shown = Math.Min(text.Length, shown + 3);
            _hypothesis = text[..shown];
            Partial?.Invoke(Transcript);
            if (shown < text.Length) return;
            timer.Stop();
            if (handsFree) Arm(TimeSpan.FromSeconds(10), () => Finish(id, null));
        };
        timer.Start();
    }

    private void Finish(int id, VoiceError? error)
    {
        if (id != _session || Current == Phase.Idle) return;
        var text = Transcript;
        var done = _completion;
        Teardown(cancel: false);
        if (error is null && text.Length == 0) error = new VoiceError(VoiceErrorKind.NothingHeard);
        done?.Invoke(error is null ? text : null, error);
    }

    private void Teardown(bool cancel)
    {
        _deadline?.Stop();
        _deadline = null;
        _sapiWatch?.Stop();
        _sapiWatch = null;
        if (_sapi is { } sapi)
        {
            _sapi = null;
            _ = Task.Run(() =>
            {
                try
                {
                    if (cancel) sapi.RecognizeAsyncCancel();
                    else sapi.RecognizeAsyncStop();
                }
                catch (Exception e) when (e is InvalidOperationException or COMException or ObjectDisposedException) { }
                try { sapi.Dispose(); } catch { /* ignore */ }
            });
        }
        if (_recognizer is { } recognizer)
        {
            _recognizer = null;
            _ = Task.Run(async () =>
            {
                try
                {
                    if (cancel) await recognizer.ContinuousRecognitionSession.CancelAsync();
                }
                catch (Exception e) when (e is InvalidOperationException or COMException) { }
                recognizer.Dispose();
            });
        }
        _completion = null;
        _simulated = false;
        Current = Phase.Idle;
        _session++;
    }

    private void Arm(TimeSpan after, Action action)
    {
        _deadline?.Stop();
        _deadline = new DispatcherTimer(DispatcherPriority.Normal, _dispatcher) { Interval = after };
        _deadline.Tick += (_, _) =>
        {
            _deadline?.Stop();
            action();
        };
        _deadline.Start();
    }

    private void Post(int id, Action action) => _dispatcher.BeginInvoke(() =>
    {
        if (id == _session) action();
    });

    private static VoiceError FromStatus(SpeechRecognitionResultStatus status) => status switch
    {
        SpeechRecognitionResultStatus.TopicLanguageNotSupported or SpeechRecognitionResultStatus.GrammarLanguageMismatch => new(VoiceErrorKind.LanguageMissing),
        SpeechRecognitionResultStatus.MicrophoneUnavailable => new(VoiceErrorKind.NoMicrophone),
        SpeechRecognitionResultStatus.NetworkFailure => new(VoiceErrorKind.Network),
        SpeechRecognitionResultStatus.AudioQualityFailure => new(VoiceErrorKind.NothingHeard),
        _ => new(VoiceErrorKind.Failed, status.ToString()),
    };

    private static VoiceError FromException(Exception e) => (uint)e.HResult switch
    {
        0x80045509 => new(VoiceErrorKind.OnlineSpeechOff),           // speech privacy policy not accepted
        0x80070005 => new(VoiceErrorKind.MicDenied),                 // E_ACCESSDENIED
        0x8004503A or 0x800455A0 => new(VoiceErrorKind.LanguageMissing),
        0xC00D36B4 or 0x80070490 => new(VoiceErrorKind.NoMicrophone),
        _ => new(VoiceErrorKind.Failed, e.Message),
    };
}
