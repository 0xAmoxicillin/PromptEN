using System.Runtime.InteropServices;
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
        VoiceErrorKind.OnlineSpeechOff => "Windows 听写需要在 设置 › 隐私和安全性 › 语音 中打开「联机语音识别」。",
        VoiceErrorKind.LanguageMissing => "请在 设置 › 时间和语言 › 语言和区域 › 中文(简体) › 语言选项 中安装「语音识别」。",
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

/// Windows dictation (Windows.Media.SpeechRecognition, the engine behind Win+H) for one session at a
/// time: partial text while speaking, final text at the end. Hands-free sessions stop after a
/// 10 s pause with no new text; push-to-talk sessions stop when Stop() is called.
public sealed class VoiceInputEngine
{
    public enum Phase { Idle, Starting, Listening, Finishing }

    private readonly Dispatcher _dispatcher;
    private readonly StringBuilder _committed = new();
    private SpeechRecognizer? _recognizer;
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
        _ = BeginAsync(locale, handsFree, id);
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

    private async Task BeginAsync(string locale, bool handsFree, int id)
    {
        try
        {
            var recognizer = new SpeechRecognizer(new Language(locale));
            recognizer.Constraints.Add(new SpeechRecognitionTopicConstraint(SpeechRecognitionScenario.Dictation, "dictation"));
            var compiled = await recognizer.CompileConstraintsAsync();
            if (compiled.Status != SpeechRecognitionResultStatus.Success)
            {
                recognizer.Dispose();
                Post(id, () => Finish(id, FromStatus(compiled.Status)));
                return;
            }
            recognizer.Timeouts.InitialSilenceTimeout = TimeSpan.FromSeconds(10);
            recognizer.ContinuousRecognitionSession.AutoStopSilenceTimeout = handsFree ? TimeSpan.FromSeconds(10) : TimeSpan.FromMinutes(2);
            recognizer.HypothesisGenerated += (_, e) => Post(id, () =>
            {
                _hypothesis = e.Hypothesis.Text;
                Partial?.Invoke(Transcript);
            });
            recognizer.ContinuousRecognitionSession.ResultGenerated += (_, e) => Post(id, () =>
            {
                if (e.Result.Status == SpeechRecognitionResultStatus.Success
                    && e.Result.Confidence != SpeechRecognitionConfidence.Rejected
                    && e.Result.Text.Length > 0)
                {
                    _committed.Append(e.Result.Text);
                }
                _hypothesis = "";
                Partial?.Invoke(Transcript);
            });
            recognizer.ContinuousRecognitionSession.Completed += (_, e) => Post(id, () =>
                Finish(id, e.Status is SpeechRecognitionResultStatus.Success or SpeechRecognitionResultStatus.UserCanceled
                           or SpeechRecognitionResultStatus.TimeoutExceeded
                    ? null
                    : FromStatus(e.Status)));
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
            Post(id, () => Finish(id, FromException(e)));
        }
    }

    private static async Task StopSessionAsync(SpeechRecognizer recognizer)
    {
        try { await recognizer.ContinuousRecognitionSession.StopAsync(); }
        catch (Exception e) when (e is InvalidOperationException or COMException) { }
    }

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
