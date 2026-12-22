using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using PromptEN.App.Native;
using PromptEN.App.Services;
using PromptEN.Core;

namespace PromptEN.App;

/// The dynamic island: 秒译 | 📷 | 🎙 | ✎ | ✕. Never takes keyboard focus, so a click leaves the user's
/// terminal or editor focused and the replace / dictation keystrokes land there.
public partial class CapsuleWindow : Window
{
    private const double DragThreshold = 6;

    private readonly MainViewModel _vm;
    private readonly AppSettings _settings;
    private readonly RotateTransform _rimRotation = new() { CenterX = 0.5, CenterY = 0.5 };
    private readonly RotateTransform _spinnerRotation = new();
    private bool _animating;
    private Point? _pressScreen;
    private Point _pressOrigin;
    private bool _dragging;

    public event Action? ComposeRequested, SettingsRequested, HideRequested, QuitRequested;

    internal CapsuleWindow(MainViewModel vm, AppSettings settings)
    {
        InitializeComponent();
        _vm = vm;
        _settings = settings;
        DataContext = vm;
        Spinner.RenderTransform = _spinnerRotation;

        PrimaryKey.Click += (_, _) => { if (!_dragging) _vm.CapsulePrimaryTapped(); };
        ShotKey.Click += (_, _) => _vm.RequestScreenshotTranslation();
        MicKey.Click += (_, _) => _vm.ToggleVoice(intoPanel: false);
        ComposeKey.Click += (_, _) => ComposeRequested?.Invoke();
        CloseKey.Click += (_, _) =>
        {
            if (_vm.IsVoiceActive) _vm.CancelVoice();
            else HideRequested?.Invoke();
        };
        Island.MouseRightButtonUp += (_, e) =>
        {
            BuildMenu().IsOpen = true;
            e.Handled = true;
        };
        PreviewMouseLeftButtonDown += OnPress;
        PreviewMouseMove += OnMove;
        PreviewMouseLeftButtonUp += OnRelease;

        vm.PropertyChanged += OnViewModelChanged;
        settings.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(AppSettings.Skin) or nameof(AppSettings.VoiceHotkey) or nameof(AppSettings.ShowMascot)
                or nameof(AppSettings.QuickHotkey) or nameof(AppSettings.ToggleHotkey) or nameof(AppSettings.ScreenshotHotkey)) UpdateVisuals();
        };
        SourceInitialized += (_, _) =>
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            Win32.MakeNoActivate(hwnd);
            HwndSource.FromHwnd(hwnd)?.AddHook(NoActivateHook);
        };
        Loaded += (_, _) => RestorePosition();
        IsVisibleChanged += (_, _) => UpdateVisuals();
        UpdateVisuals();
    }

    private static IntPtr NoActivateHook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg != Win32.WM_MOUSEACTIVATE) return IntPtr.Zero;
        handled = true;
        return new IntPtr(Win32.MA_NOACTIVATE);
    }

    private void OnViewModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(MainViewModel.Mood) or nameof(MainViewModel.IsVoiceActive)) UpdateVisuals();
    }

    // ------------------------------------------------------------------ visuals

    internal void UpdateVisuals()
    {
        var palette = Skins.Get(_settings.Skin);
        var mood = _vm.Mood;
        Island.Background = SkinBrushes.Surface(palette);
        Island.BorderBrush = mood switch
        {
            CapsuleMood.Working => SkinBrushes.Working(palette, _rimRotation),
            CapsuleMood.Listening => SkinBrushes.Listening(_rimRotation),
            CapsuleMood.Success => SkinBrushes.Success,
            CapsuleMood.Error => SkinBrushes.Error,
            _ => SkinBrushes.RimIdle(palette),
        };
        Island.BorderThickness = new Thickness(mood == CapsuleMood.Idle ? 1.2 : 1.65);
        Glow.Color = mood switch
        {
            CapsuleMood.Working => SkinBrushes.C(palette.WorkingGlow),
            CapsuleMood.Listening => SkinBrushes.Rose,
            CapsuleMood.Success => SkinBrushes.Emerald,
            CapsuleMood.Error => SkinBrushes.Coral,
            _ => Colors.Black,
        };
        Glow.Opacity = mood == CapsuleMood.Idle ? 0.5 : 0.45;
        Glow.BlurRadius = mood is CapsuleMood.Working or CapsuleMood.Listening ? 22 : 16;

        var amber = SkinBrushes.Solid(palette.Amber);
        Label.Foreground = mood switch
        {
            CapsuleMood.Working => amber,
            CapsuleMood.Success => SkinBrushes.EmeraldBrush,
            CapsuleMood.Error => SkinBrushes.CoralBrush,
            CapsuleMood.Listening => SkinBrushes.RoseBrush,
            _ => SkinBrushes.IdleText,
        };
        LogoMark.Visibility = Show(mood == CapsuleMood.Idle);
        Spinner.Visibility = Show(mood == CapsuleMood.Working);
        Spinner.Stroke = amber;
        RecordDot.Visibility = Show(mood == CapsuleMood.Listening);
        RecordHalo.Fill = RecordCore.Fill = SkinBrushes.RoseBrush;
        StateGlyph.Visibility = Show(mood is CapsuleMood.Success or CapsuleMood.Error);
        StateGlyph.Text = mood == CapsuleMood.Error ? "" : ""; // Error / Completed: both circled
        StateGlyph.Foreground = mood == CapsuleMood.Error ? SkinBrushes.CoralBrush : SkinBrushes.EmeraldBrush;

        var badge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Voice, _settings.VoiceHotkey));
        var quickBadge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Quick, _settings.QuickHotkey));
        var toggleBadge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Toggle, _settings.ToggleHotkey));
        var shotBadge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Screenshot, _settings.ScreenshotHotkey));
        PrimaryKey.ToolTip = $"秒译 ({quickBadge})：复制中文后点一下，自动翻译并替换原文；复制的是外语则译成中文写回剪贴板";
        ShotKey.ToolTip = $"截图翻译：框选屏幕上无法复制的文字（{shotBadge}）";
        ComposeKey.ToolTip = $"展开输入框 ({toggleBadge})";
        MicGlyph.Text = _vm.IsVoiceActive ? "" : "";
        MicGlyph.FontSize = _vm.IsVoiceActive ? 10 : 12;
        MicGlyph.Foreground = _vm.IsVoiceActive ? SkinBrushes.RoseBrush : SkinBrushes.DimText;
        MicKey.ToolTip = _vm.IsVoiceActive ? "结束并输入" : $"语音输入：说中文，直接输入译文（{badge}：按住说话，轻按一下免提）";
        SetAnimating(IsVisible && mood is CapsuleMood.Working or CapsuleMood.Listening);

        // Clawd + baby crab above the capsule (hidden when the mascot setting is off).
        Mascot.Visibility = Show(_settings.ShowMascot);
        MascotRow.Height = _settings.ShowMascot ? new GridLength(22) : new GridLength(0);
        Mascot.UpdateMood(mood);
        Mascot.SetShown(IsVisible && _settings.ShowMascot);
    }

    private static Visibility Show(bool visible) => visible ? Visibility.Visible : Visibility.Collapsed;

    /// Animations run only while working / listening: an idle capsule costs no CPU.
    private void SetAnimating(bool on)
    {
        if (on == _animating) return;
        _animating = on;
        if (on)
        {
            var spin = new DoubleAnimation(0, 360, TimeSpan.FromSeconds(1.6)) { RepeatBehavior = RepeatBehavior.Forever };
            _rimRotation.BeginAnimation(RotateTransform.AngleProperty, spin);
            _spinnerRotation.BeginAnimation(RotateTransform.AngleProperty, new DoubleAnimation(0, 360, TimeSpan.FromSeconds(0.9)) { RepeatBehavior = RepeatBehavior.Forever });
            RecordHalo.BeginAnimation(OpacityProperty, new DoubleAnimation(0.15, 0.5, TimeSpan.FromSeconds(0.7)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever });
        }
        else
        {
            _rimRotation.BeginAnimation(RotateTransform.AngleProperty, null);
            _spinnerRotation.BeginAnimation(RotateTransform.AngleProperty, null);
            RecordHalo.BeginAnimation(OpacityProperty, null);
        }
    }

    // ------------------------------------------------------------------ dragging (grip, or the label after a few px)

    private void OnPress(object sender, MouseButtonEventArgs e)
    {
        var source = e.OriginalSource as DependencyObject;
        if (IsInside(source, MicKey) || IsInside(source, ComposeKey) || IsInside(source, CloseKey)) return;
        _pressScreen = PointToScreen(e.GetPosition(this));
        _pressOrigin = new Point(Left, Top);
        _dragging = false;
        if (IsInside(source, Grip))
        {
            Grip.CaptureMouse();
            e.Handled = true;
        }
    }

    private void OnMove(object sender, MouseEventArgs e)
    {
        if (_pressScreen is not { } press || e.LeftButton != MouseButtonState.Pressed) return;
        var now = PointToScreen(e.GetPosition(this));
        var toDip = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice ?? Matrix.Identity;
        var delta = toDip.Transform(new Point(now.X - press.X, now.Y - press.Y));
        if (!_dragging && Math.Abs(delta.X) < DragThreshold && Math.Abs(delta.Y) < DragThreshold) return;
        if (!_dragging)
        {
            _dragging = true;
            // Taking capture away from the 秒译 key cancels its pending click.
            Mouse.Capture(Grip, CaptureMode.Element);
        }
        Left = _pressOrigin.X + delta.X;
        Top = _pressOrigin.Y + delta.Y;
    }

    private void OnRelease(object sender, MouseButtonEventArgs e)
    {
        if (_pressScreen is null) return;
        _pressScreen = null;
        if (Grip.IsMouseCaptured) Grip.ReleaseMouseCapture();
        if (!_dragging) return;
        _settings.CapsuleLeft = Left;
        _settings.CapsuleTop = Top;
        e.Handled = true;
        Dispatcher.BeginInvoke(() => _dragging = false);
    }

    private static bool IsInside(DependencyObject? node, DependencyObject target)
    {
        for (; node is not null; node = node is Visual or System.Windows.Media.Media3D.Visual3D ? VisualTreeHelper.GetParent(node) : LogicalTreeHelper.GetParent(node))
        {
            if (node == target) return true;
        }
        return false;
    }

    // ------------------------------------------------------------------ position & menu

    private void RestorePosition()
    {
        var area = SystemParameters.WorkArea;
        if (_settings.CapsuleLeft is { } left && _settings.CapsuleTop is { } top
            && left > SystemParameters.VirtualScreenLeft - 40 && left < SystemParameters.VirtualScreenLeft + SystemParameters.VirtualScreenWidth - 60
            && top > SystemParameters.VirtualScreenTop - 20 && top < SystemParameters.VirtualScreenTop + SystemParameters.VirtualScreenHeight - 30)
        {
            Left = left;
            Top = top;
            return;
        }
        // Like an island: centred at the top of the screen.
        Left = area.Left + (area.Width - ActualWidth) / 2;
        Top = area.Top + 2;
    }

    private ContextMenu BuildMenu()
    {
        var menu = new ContextMenu { PlacementTarget = Island };
        void Item(string header, Action action)
        {
            var item = new MenuItem { Header = header };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        var shotBadge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Screenshot, _settings.ScreenshotHotkey));
        Item("展开输入小框", () => ComposeRequested?.Invoke());
        Item($"截图翻译（{shotBadge}）", () => _vm.RequestScreenshotTranslation());
        Item(_vm.IsVoiceActive ? "结束语音并输入" : "🎙 语音输入", () => _vm.ToggleVoice(intoPanel: false));
        Item("打开设置...", () => SettingsRequested?.Invoke());
        menu.Items.Add(new Separator());
        Item("彻底隐藏到托盘", () => HideRequested?.Invoke());
        Item("退出 PromptEN", () => QuitRequested?.Invoke());
        return menu;
    }
}
