using System.IO;
using System.Windows;
using PromptEN.App.Native;
using PromptEN.App.Services;
using PromptEN.Core;

namespace PromptEN.App;

/// Composition root: settings, the capsule (dynamic island) and the panel, global hotkeys, the
/// right-Ctrl voice key, clipboard / foreground tracking and the tray icon.
public partial class App : Application
{
    private const int HotkeyToggle = 1, HotkeyQuick = 2, HotkeyVoice = 3, HotkeyScreenshot = 4;

    private Mutex? _singleInstance;
    private EventWaitHandle? _showSignal;
    private MessageWindow? _messages;
    private ForegroundTracker? _foreground;
    private readonly ClipboardTracker _clipboard = new();
    private VoiceKeyHook? _voiceKey;
    private TrayIcon? _tray;
    private bool _capsuleShownForVoice;
    private bool _wasCapsuleVisible = true;

    internal AppSettings Settings { get; private set; } = null!;
    internal MainViewModel Vm { get; private set; } = null!;
    internal CapsuleWindow Capsule { get; private set; } = null!;
    internal PanelWindow Panel { get; private set; } = null!;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        var selfTestDir = e.Args.Length >= 2 && e.Args[0] == "--selftest" ? Path.GetFullPath(e.Args[1]) : null;
        if (selfTestDir is null && !ClaimSingleInstance()) return;

        // First launch on this PC: no settings file yet (checked before loading).
        var firstRun = selfTestDir is null && !File.Exists(AppSettings.DefaultPath);
        AppSettings.Protector = new DpapiProtector();
        Settings = selfTestDir is null ? AppSettings.Load() : AppSettings.Load(Path.Combine(selfTestDir, "settings.json"));
        var history = new HistoryStore(selfTestDir is null ? HistoryStore.DefaultPath : null);
        _foreground = new ForegroundTracker();
        Vm = new MainViewModel(Settings, history, _foreground, _clipboard, Dispatcher);
        Capsule = new CapsuleWindow(Vm, Settings);
        Panel = new PanelWindow(Vm, Settings);
        WireWindows();

        if (selfTestDir is not null)
        {
            SelfTest.Run(this, selfTestDir);
            return;
        }

        _messages = new MessageWindow();
        _messages.Hotkey += OnHotkey;
        _messages.ClipboardChanged += _clipboard.OnClipboardChanged;
        _voiceKey = new VoiceKeyHook(Dispatcher);
        _voiceKey.Pressed += () => VoiceKey(pressed: true);
        _voiceKey.Released += () => Vm.VoiceKeyReleased();
        _voiceKey.Tapped += () =>
        {
            var intoPanel = VoiceGoesIntoPanel;
            ShowCapsuleForVoice();
            Vm.ToggleVoice(intoPanel);
        };
        _voiceKey.Spoiled += () => Vm.VoiceKeySpoiled();
        _tray = new TrayIcon(this);
        RegisterHotkeys();
        Settings.PropertyChanged += (_, args) =>
        {
            switch (args.PropertyName)
            {
                case nameof(AppSettings.ToggleHotkey) or nameof(AppSettings.QuickHotkey) or nameof(AppSettings.VoiceHotkey):
                    RegisterHotkeys();
                    break;
                case nameof(AppSettings.LaunchAtStartup):
                    StartupRegistration.Apply(Settings.LaunchAtStartup);
                    break;
            }
        };
        StartupRegistration.Apply(Settings.LaunchAtStartup);

        Capsule.Show();
        if (!Settings.IsConfigured)
        {
            Vm.ActiveTab = PanelTab.Settings;
            ShowPanel();
        }
        else if (firstRun)
        {
            Vm.ShowFirstRunHintIfNeeded();
        }
        Vm.Prewarm();
        Vm.AutoCheckUpdatesIfNeeded();
    }

    /// A second launch only asks the running one to show its panel.
    private bool ClaimSingleInstance()
    {
        _singleInstance = new Mutex(true, @"Local\PromptEN.SingleInstance", out var created);
        _showSignal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\PromptEN.Show");
        if (!created)
        {
            _showSignal.Set();
            Shutdown();
            return false;
        }
        var signal = _showSignal;
        new Thread(() =>
        {
            while (signal.WaitOne()) Dispatcher.BeginInvoke(ShowPanel);
        }) { IsBackground = true, Name = "PromptEN.ShowSignal" }.Start();
        return true;
    }

    private void WireWindows()
    {
        Vm.RequestShowPanel += ShowPanel;
        Vm.RequestCollapse += CollapseToCapsule;
        Vm.RequestHideAll += HideAll;
        Vm.VoiceSessionEnded += OnVoiceSessionEnded;
        Vm.RequestScreenshot += () => _ = StartScreenshotTranslationAsync();
        Capsule.ComposeRequested += ShowPanel;
        Capsule.SettingsRequested += () =>
        {
            Vm.ActiveTab = PanelTab.Settings;
            ShowPanel();
        };
        Capsule.HideRequested += HideAll;
        Capsule.QuitRequested += Quit;
        Panel.CollapseRequested += CollapseToCapsule;
        Panel.HideRequested += HideAll;
    }

    // ------------------------------------------------------------------ hotkeys

    private void RegisterHotkeys()
    {
        if (_messages is null || _voiceKey is null) return;
        foreach (var id in new[] { HotkeyToggle, HotkeyQuick, HotkeyVoice, HotkeyScreenshot }) _messages.Unregister(id);
        var taken = new List<string>();
        void Register(int id, HotkeyPreset preset)
        {
            if (preset.Key == 0) return;
            if (!_messages.Register(id, preset.Modifiers, preset.Key)) taken.Add(HotkeyPresets.ShortBadge(preset));
        }
        Register(HotkeyToggle, HotkeyPresets.Find(HotkeyPresets.Toggle, Settings.ToggleHotkey));
        Register(HotkeyQuick, HotkeyPresets.Find(HotkeyPresets.Quick, Settings.QuickHotkey));
        var voice = HotkeyPresets.Find(HotkeyPresets.Voice, Settings.VoiceHotkey);
        _voiceKey.Enabled = voice.Id == "right_ctrl";
        Register(HotkeyVoice, voice);
        // Fixed shortcut Ctrl+Alt+S: 截图翻译 (frame a region, OCR it, translate).
        if (!_messages.Register(HotkeyScreenshot, Win32.MOD_CONTROL | Win32.MOD_ALT, 0x53)) taken.Add("Ctrl+Alt+S");
        if (taken.Count > 0) _tray?.Notify($"快捷键 {string.Join("、", taken)} 已被其他程序占用，可在设置里换一个。");
    }

    private void OnHotkey(int id)
    {
        switch (id)
        {
            case HotkeyToggle:
                TogglePanel();
                break;
            case HotkeyQuick:
                if (!Capsule.IsVisible && !Panel.IsVisible) Capsule.Show();
                Vm.QuickTranslateClipboard();
                break;
            case HotkeyVoice:
                var intoPanel = VoiceGoesIntoPanel;
                ShowCapsuleForVoice();
                Vm.ToggleVoice(intoPanel);
                break;
            case HotkeyScreenshot:
                Vm.RequestScreenshotTranslation();
                break;
        }
    }

    // ------------------------------------------------------------------ screenshot translation (截图翻译)

    private bool _capturingScreenshot;
    private bool _shotPanelWasVisible, _shotCapsuleWasVisible;

    /// Hides PromptEN, lets the user drag a region on the translucent overlay, OCRs it with
    /// Windows.Media.Ocr and translates the recognised text in the expanded panel.
    private async Task StartScreenshotTranslationAsync()
    {
        if (_capturingScreenshot) return;
        _capturingScreenshot = true;
        _shotPanelWasVisible = Panel.IsVisible;
        _shotCapsuleWasVisible = Capsule.IsVisible;
        Panel.Hide();
        Capsule.Hide();
        try
        {
            // Let our own windows disappear before the overlay freezes the screen.
            await Task.Delay(120);
            var text = await ScreenshotOcr.CaptureAndRecognizeAsync();
            if (text is null)
            {
                RestoreAfterScreenshot();
                return;
            }
            text = text.Trim();
            if (text.Length == 0)
            {
                RestoreAfterScreenshot();
                MessageBox.Show("没有识别到文字。请框选包含清晰文字的屏幕区域再试一次。", "PromptEN 截图翻译",
                    MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            Vm.ActiveTab = PanelTab.Translator;
            Vm.SourceText = text;
            ShowPanel();
            Vm.TranslateNow();
        }
        catch (Exception ex)
        {
            RestoreAfterScreenshot();
            var message = ex is InvalidOperationException ? ex.Message : $"截图识别失败：{ex.Message}";
            MessageBox.Show(message, "PromptEN 截图翻译", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        finally
        {
            _capturingScreenshot = false;
        }
    }

    private void RestoreAfterScreenshot()
    {
        if (_shotPanelWasVisible)
        {
            ShowPanel();
        }
        else if (_shotCapsuleWasVisible)
        {
            Capsule.Show();
        }
    }

    private void VoiceKey(bool pressed)
    {
        if (!pressed) return;
        var intoPanel = VoiceGoesIntoPanel;
        ShowCapsuleForVoice();
        Vm.VoiceKeyPressed(intoPanel);
    }

    /// Voice started while the user types in the panel fills the panel instead.
    private bool VoiceGoesIntoPanel => Panel.IsVisible && Panel.IsActive && Vm.ActiveTab == PanelTab.Translator;

    private void ShowCapsuleForVoice()
    {
        if (Vm.Voice.IsActive || Capsule.IsVisible || Panel.IsVisible) return;
        _capsuleShownForVoice = true;
        Capsule.Show();
    }

    /// A capsule shown only for a voice session goes away again once the text is delivered.
    private void OnVoiceSessionEnded()
    {
        if (!_capsuleShownForVoice) return;
        _capsuleShownForVoice = false;
        var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(3.4) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            if (!Panel.IsVisible && !Vm.IsTranslating && !Vm.Voice.IsActive) Capsule.Hide();
        };
        timer.Start();
    }

    // ------------------------------------------------------------------ windows

    internal void ShowPanel()
    {
        _wasCapsuleVisible = Capsule.IsVisible || !Panel.IsVisible;
        Panel.PlaceNear(Capsule);
        Capsule.Hide();
        Vm.IsPanelOpen = true;
        Panel.Show();
        // A click on the capsule never makes PromptEN the foreground app, so Activate() alone may
        // be refused by focus-stealing prevention: typing would still go to the previous window.
        if (!Panel.Activate()) InputInjector.ForceForeground(new System.Windows.Interop.WindowInteropHelper(Panel).Handle);
        Panel.FocusInput();
        Vm.Prewarm();
    }

    internal void CollapseToCapsule()
    {
        Vm.IsPanelOpen = false;
        Panel.ResetExpanded();
        Panel.Hide();
        Capsule.Show();
    }

    internal void HideAll()
    {
        Vm.IsPanelOpen = false;
        Panel.ResetExpanded();
        Panel.Hide();
        Capsule.Hide();
    }

    internal void ShowCapsule()
    {
        if (Panel.IsVisible) CollapseToCapsule();
        else Capsule.Show();
    }

    internal void TogglePanel()
    {
        if (Panel.IsVisible && Panel.IsActive)
        {
            if (Settings.AutoCollapseToCapsule) CollapseToCapsule();
            else HideAll();
        }
        else
        {
            ShowPanel();
        }
    }

    /// Tray left-click: visible -> hide everything; hidden -> show the panel.
    internal void ToggleVisibility()
    {
        if (Panel.IsVisible || Capsule.IsVisible) HideAll();
        else ShowPanel();
    }

    internal void Quit()
    {
        try
        {
            Settings.Save();
        }
        catch (IOException)
        {
        }
        _voiceKey?.Dispose();
        _messages?.Dispose();
        _foreground?.Dispose();
        _tray?.Dispose();
        Shutdown();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _tray?.Dispose();
        _singleInstance?.Dispose();
        base.OnExit(e);
    }
}
