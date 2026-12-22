using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using PromptEN.App.Services;
using PromptEN.Core;

namespace PromptEN.App;

/// The expanded window (macOS "compact window"): translator, history and settings.
public partial class PanelWindow : Window
{
    private static readonly Brush Faint = new SolidColorBrush(Color.FromArgb(0x73, 0xFF, 0xFF, 0xFF));
    private static readonly Brush Muted = new SolidColorBrush(Color.FromArgb(0x33, 0xFF, 0xFF, 0xFF));
    private static readonly Brush KeyIdle = new SolidColorBrush(Color.FromArgb(0xA6, 0xFF, 0xFF, 0xFF));

    private readonly MainViewModel _vm;
    private readonly AppSettings _settings;
    private string? _lastSubmitted;
    private bool _expanded;

    public event Action? CollapseRequested, HideRequested;

    internal PanelWindow(MainViewModel vm, AppSettings settings)
    {
        InitializeComponent();
        _vm = vm;
        _settings = settings;
        DataContext = vm;
        VersionText.Text = "v" + (Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.4.0");

        SourceChip.Click += (_, _) => OpenLanguageMenu(SourceChip, AppLanguageInfo.SourceChoices, () => _settings.SourceLanguage, l => _settings.SourceLanguage = l);
        TargetChip.Click += (_, _) => OpenLanguageMenu(TargetChip, AppLanguageInfo.TargetChoices, () => _settings.TargetLanguage, l => _settings.TargetLanguage = l);
        SwapKey.Click += (_, _) => _vm.SwapDirection();
        ModeChip.Click += (_, _) =>
        {
            _settings.Mode = _settings.Mode == TranslationMode.Precise ? TranslationMode.Structured : TranslationMode.Precise;
            RetranslateIfNeeded();
        };
        AgentChip.Click += (_, _) => OpenAgentMenu();
        MicKey.Click += (_, _) => _vm.ToggleVoice(intoPanel: true);
        PasteKey.Click += (_, _) => _vm.PasteFromClipboardAndTranslate();
        ShotKey.Click += (_, _) => _vm.RequestScreenshotTranslation();
        HistoryKey.Click += (_, _) => _vm.ActiveTab = _vm.ActiveTab == PanelTab.History ? PanelTab.Translator : PanelTab.History;
        SettingsKey.Click += (_, _) => _vm.ActiveTab = _vm.ActiveTab == PanelTab.Settings ? PanelTab.Translator : PanelTab.Settings;
        MinimizeKey.Click += (_, _) => CollapseRequested?.Invoke();
        CloseKey.Click += (_, _) => HideRequested?.Invoke();
        SendKey.Click += (_, _) => Submit();
        ExpandKey.Click += (_, _) => SetExpanded(!_expanded);
        CopyKey.Click += (_, _) =>
        {
            _vm.CopyToClipboard(_vm.TranslatedText);
            _vm.StatusMessage = $"✓ 已复制{_vm.LastResolvedPair.TargetNoun}";
        };
        ReturnKey.Click += (_, _) => _vm.CopyAndReturn();
        ClearHistoryKey.Click += (_, _) => _vm.History.Clear();
        HistoryList.MouseLeftButtonUp += (_, _) =>
        {
            if (HistoryList.SelectedItem is not TranslationHistoryItem item) return;
            _vm.LoadHistoryItem(item);
            HistoryList.SelectedItem = null;
            FocusInput();
        };
        TestKey.Click += (_, _) => _vm.TestConnection();
        UpdateKey.Click += (_, _) => _vm.UpdateAction();
        HideAllKey.Click += (_, _) => HideRequested?.Invoke();
        QuitKey.Click += (_, _) => ((App)Application.Current).Quit();
        DragArea.MouseLeftButtonDown += (_, e) =>
        {
            if (e.ButtonState == MouseButtonState.Pressed) DragMove();
        };

        SourceBox.PreviewKeyDown += OnSourceKey;
        SourceBox.TextChanged += (_, _) =>
        {
            if (SourceBox.IsKeyboardFocusWithin) _vm.OnSourceTextEdited();
            UpdateChrome();
        };
        DataObject.AddPastingHandler(SourceBox, (_, _) =>
        {
            if (_settings.AutoTranslateOnPaste) Dispatcher.BeginInvoke(() => Submit(), DispatcherPriority.Input);
        });

        BindKey(MagpieKeyBox, () => _settings.MagpieCustomApiKey, v => _settings.MagpieCustomApiKey = v);
        BindKey(OpenAIKeyBox, () => _settings.OpenAIApiKey, v => _settings.OpenAIApiKey = v);
        BindKey(GeminiKeyBox, () => _settings.GeminiApiKey, v => _settings.GeminiApiKey = v);
        BindKey(AnthropicKeyBox, () => _settings.AnthropicApiKey, v => _settings.AnthropicApiKey = v);
        OpenAIModelBox.ItemsSource = ApiProvider.OpenAICompatible.SuggestedModels();
        GeminiModelBox.ItemsSource = ApiProvider.Gemini.SuggestedModels();
        AnthropicModelBox.ItemsSource = ApiProvider.Anthropic.SuggestedModels();
        BuildSkinPicker();

        _vm.PropertyChanged += (_, _) => UpdateChrome();
        _vm.HistoryItems.CollectionChanged += (_, _) => UpdateChrome();
        _settings.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(AppSettings.Skin)) BuildSkinPicker();
            UpdateChrome();
        };
        Deactivated += (_, _) =>
        {
            if (_settings.AutoHideOnBlur && IsVisible) HideRequested?.Invoke();
        };
        UpdateChrome();
    }

    // ------------------------------------------------------------------ input

    /// Enter translates; Enter again on the same text pastes the result back. Ctrl+Enter always
    /// pastes back, Shift+Enter is a new line. (While an IME composes, Enter arrives as ImeProcessed.)
    private void DeleteHistoryItem_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: TranslationHistoryItem item }) _vm.DeleteHistoryItem(item);
        e.Handled = true;
    }

    private void OnSourceKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter)
        {
            if ((Keyboard.Modifiers & ModifierKeys.Shift) != 0) return;
            e.Handled = true;
            if ((Keyboard.Modifiers & ModifierKeys.Control) != 0) _vm.CopyAndReturn();
            else Submit();
        }
        else if (e.Key == Key.Escape)
        {
            e.Handled = true;
            if (_vm.HasResult || _vm.IsTranslating || _vm.IsStatusError) _vm.ClearAll();
            else if (_settings.AutoCollapseToCapsule) CollapseRequested?.Invoke();
            else HideRequested?.Invoke();
        }
    }

    private void Submit()
    {
        var text = _vm.SourceText.Trim();
        if (text.Length > 0 && text == _lastSubmitted && _vm.HasResult && !_vm.IsTranslating && !_vm.IsStatusError)
        {
            _vm.CopyAndReturn();
            return;
        }
        _lastSubmitted = text;
        _vm.TranslateNow();
    }

    private void RetranslateIfNeeded()
    {
        if (_vm.SourceText.Trim().Length == 0 || _vm.ActiveTab != PanelTab.Translator) return;
        _lastSubmitted = null;
        _vm.TranslateNow();
    }

    internal void FocusInput() => Dispatcher.BeginInvoke(() =>
    {
        if (_vm.ActiveTab != PanelTab.Translator) return;
        SourceBox.Focus();
        Keyboard.Focus(SourceBox);
        SourceBox.CaretIndex = SourceBox.Text.Length;
    }, DispatcherPriority.Input);

    /// 放大/还原 the result view: wider window, taller source box and a result box that takes most
    /// of the extra height so long translations can be read without endless scrolling.
    internal void SetExpanded(bool expanded)
    {
        if (_expanded == expanded) return;
        var oldWidth = ActualWidth > 0 ? ActualWidth : Width;
        var oldCenter = Left + oldWidth / 2;
        _expanded = expanded;
        var area = SystemParameters.WorkArea;
        Width = Math.Min(expanded ? 820 : 432, Math.Max(432, area.Width - 24));
        SourceGrid.Height = expanded ? 128 : 104;
        ResultBox.MaxHeight = expanded ? Math.Min(420, Math.Max(200, area.Height - 260)) : 132;
        ExpandKey.Content = expanded ? "还原" : "放大";
        ExpandKey.ToolTip = expanded ? "还原为小框" : "放大结果框，方便查看长译文";
        Left = oldCenter - Width / 2;
        Dispatcher.BeginInvoke(KeepOnScreen, DispatcherPriority.Loaded);
    }

    internal void ResetExpanded() => SetExpanded(false);

    private void KeepOnScreen()
    {
        var area = SystemParameters.WorkArea;
        var w = ActualWidth > 0 ? ActualWidth : Width;
        var h = ActualHeight > 0 ? ActualHeight : Height;
        Left = Math.Clamp(Left, area.Left, Math.Max(area.Left, area.Right - w));
        Top = Math.Clamp(Top, area.Top, Math.Max(area.Top, area.Bottom - h));
    }

    /// Opens where the capsule is, kept inside the screen.
    internal void PlaceNear(Window capsule)
    {
        var area = SystemParameters.WorkArea;
        var hasCapsule = capsule.ActualWidth > 0;
        var centerX = hasCapsule ? capsule.Left + capsule.ActualWidth / 2 : area.Left + area.Width / 2;
        var top = hasCapsule ? capsule.Top : area.Top + 2;
        Left = Math.Clamp(centerX - Width / 2, area.Left, Math.Max(area.Left, area.Right - Width));
        Top = Math.Clamp(top, area.Top, Math.Max(area.Top, area.Bottom - 260));
    }

    private static void BindKey(PasswordBox box, Func<string> get, Action<string> set)
    {
        box.Password = get();
        box.PasswordChanged += (_, _) => set(box.Password);
    }

    // ------------------------------------------------------------------ menus

    private void OpenLanguageMenu(Button anchor, IReadOnlyList<AppLanguage> choices, Func<AppLanguage> get, Action<AppLanguage> set)
    {
        var menu = new ContextMenu { PlacementTarget = anchor, Placement = PlacementMode.Bottom, MaxHeight = 420 };
        foreach (var language in choices)
        {
            var item = new MenuItem { Header = language.MenuTitle(), IsCheckable = true, IsChecked = get() == language };
            item.Click += (_, _) =>
            {
                set(language);
                RetranslateIfNeeded();
                if (language == AppLanguage.Custom) Dispatcher.BeginInvoke(() => CustomLanguageBox.Focus(), DispatcherPriority.Input);
            };
            menu.Items.Add(item);
        }
        menu.IsOpen = true;
    }

    private void OpenAgentMenu()
    {
        var menu = new ContextMenu { PlacementTarget = AgentChip, Placement = PlacementMode.Bottom };
        foreach (var agent in Enum.GetValues<TargetAgent>())
        {
            var item = new MenuItem { Header = agent.Title(), IsCheckable = true, IsChecked = _settings.TargetAgent == agent };
            item.Click += (_, _) =>
            {
                _settings.TargetAgent = agent;
                RetranslateIfNeeded();
            };
            menu.Items.Add(item);
        }
        menu.IsOpen = true;
    }

    private void BuildSkinPicker()
    {
        SkinPicker.Children.Clear();
        foreach (var skin in Skins.All)
        {
            var selected = skin.Id == _settings.Skin;
            var swatch = new Border
            {
                Width = 26,
                Height = 16,
                CornerRadius = new CornerRadius(8),
                Background = SkinBrushes.Surface(skin),
                BorderBrush = selected ? SkinBrushes.AccentPill(skin) : SkinBrushes.RimIdle(skin),
                BorderThickness = new Thickness(selected ? 2 : 1),
            };
            var label = new TextBlock
            {
                Text = skin.Title,
                FontSize = 11,
                Margin = new Thickness(5, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = selected ? Brushes.White : KeyIdle,
            };
            var content = new StackPanel { Orientation = Orientation.Horizontal };
            content.Children.Add(swatch);
            content.Children.Add(label);
            var button = new Button
            {
                Style = (Style)FindResource("FlatButton"),
                Content = content,
                Padding = new Thickness(6, 4, 8, 4),
                Margin = new Thickness(0, 0, 4, 0),
                ToolTip = $"皮肤：{skin.Title}",
            };
            var id = skin.Id;
            button.Click += (_, _) => _settings.Skin = id;
            SkinPicker.Children.Add(button);
        }
    }

    // ------------------------------------------------------------------ state -> chrome

    private void UpdateChrome()
    {
        var palette = Skins.Get(_settings.Skin);
        Card.Background = SkinBrushes.Surface(palette);
        Card.BorderBrush = _vm.IsVoiceActive ? SkinBrushes.Listening(Transform.Identity)
            : _vm.IsTranslating ? SkinBrushes.Working(palette, Transform.Identity)
            : _vm.IsStatusError ? SkinBrushes.Error
            : SkinBrushes.RimIdle(palette);

        var tab = _vm.ActiveTab;
        if (_expanded && (tab != PanelTab.Translator || (!_vm.IsTranslating && !_vm.HasResult && !_vm.IsStatusError)))
            SetExpanded(false);
        TranslatorTab.Visibility = Show(tab == PanelTab.Translator);
        HistoryTab.Visibility = Show(tab == PanelTab.History);
        SettingsTab.Visibility = Show(tab == PanelTab.Settings);
        var accent = SkinBrushes.Solid(palette.AccentStart);
        HistoryKey.Foreground = tab == PanelTab.History ? accent : KeyIdle;
        SettingsKey.Foreground = tab == PanelTab.Settings ? accent : KeyIdle;
        var voiceHere = _vm.IsVoiceActive && _vm.VoiceIntoPanel;
        MicKey.Content = voiceHere ? "" : "";
        MicKey.Foreground = voiceHere ? SkinBrushes.RoseBrush : KeyIdle;

        var hasInput = _vm.SourceText.Trim().Length > 0;
        var shotBadge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Screenshot, _settings.ScreenshotHotkey));
        ShotKey.ToolTip = $"截图翻译：框选屏幕上无法复制的文字，OCR 后自动翻译 ({shotBadge})";
        var pair = _vm.IsTranslating || _vm.HasResult ? _vm.LastResolvedPair : _vm.LivePair;
        var custom = _settings.CustomLanguageName;
        SourceChip.Content = (_settings.SourceLanguage == AppLanguage.Auto && hasInput
            ? $"自动·{pair.DetectedSource.ShortLabel(custom)}"
            : _settings.SourceLanguage.ShortLabel(custom)) + " ▾";
        TargetChip.Content = (_settings.TargetLanguage == AppLanguage.SmartAuto
            ? (hasInput ? $"智能·{pair.Target.ShortLabel(custom)}" : "智能互译")
            : (hasInput ? pair.Target.ShortLabel(custom) : _settings.TargetLanguage.ShortLabel(custom))) + " ▾";
        ModeChip.Content = _settings.Mode.ShortTitle(pair);
        ModeChip.ToolTip = $"点击切换：{TranslationMode.Precise.Title(pair)} / {TranslationMode.Structured.Title(pair)}";
        ModeChip.Background = _settings.Mode == TranslationMode.Structured ? SkinBrushes.AccentPill(palette) : Muted;
        AgentChip.Visibility = Show(tab == PanelTab.Translator && pair.Target == AppLanguage.EnUS);
        AgentChip.Content = (_settings.TargetAgent == TargetAgent.Universal ? "通用" : _settings.TargetAgent.Title()) + " ▾";
        CustomBar.Visibility = Show(tab == PanelTab.Translator
            && (_settings.SourceLanguage == AppLanguage.Custom || _settings.TargetLanguage == AppLanguage.Custom));

        Placeholder.Text = _settings.TargetLanguage == AppLanguage.SmartAuto
            ? "输入或粘贴任意语言文本，Enter 智能互译（中→英 / 外语→中）..."
            : $"输入或粘贴任意语言文本，Enter 秒译为{_settings.TargetLanguage.ShortLabel(custom)}...";
        Placeholder.Visibility = Show(!hasInput);
        SendKey.Background = SkinBrushes.AccentPill(palette);

        ResultDrawer.Visibility = Show(_vm.IsTranslating || _vm.HasResult || _vm.IsStatusError);
        StatusText.Text = _vm.StatusMessage.Length > 0 ? _vm.StatusMessage : $"{_settings.Provider.DisplayName()} · {_settings.ActiveModel}";
        StatusText.Foreground = _vm.IsStatusError ? SkinBrushes.CoralBrush : _vm.ShowCopiedToast ? SkinBrushes.EmeraldBrush : Faint;
        CopyKey.IsEnabled = ReturnKey.IsEnabled = _vm.HasResult;
        ReturnKey.Background = _vm.HasResult ? SkinBrushes.EmeraldBrush : Muted;

        HistoryEmpty.Visibility = Show(_vm.HistoryItems.Count == 0);
        TestResult.Text = _vm.TestResultMessage;
        TestResult.Foreground = _vm.TestResultSuccess ? SkinBrushes.EmeraldBrush : (_vm.IsTestingConnection ? Faint : SkinBrushes.CoralBrush);
        TestKey.IsEnabled = !_vm.IsTestingConnection;
        if (_settings.Provider == ApiProvider.Magpie && tab == PanelTab.Settings)
        {
            var info = MagpieDiscovery.Resolve();
            MagpieStatus.Text = info.IsGatewayDetected
                ? $"✓ 已发现本机 Magpie 网关 · {info.DynamicBaseUrl}"
                : $"未找到 Magpie 网关配置（%USERPROFILE%\\.config\\magpie），将尝试 {info.DynamicBaseUrl}";
            MagpieStatus.Foreground = info.IsGatewayDetected ? SkinBrushes.EmeraldBrush : Faint;
        }
    }

    private static Visibility Show(bool visible) => visible ? Visibility.Visible : Visibility.Collapsed;
}
