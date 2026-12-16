using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using PromptEN.App.Voice;
using PromptEN.Core;

namespace PromptEN.App;

/// `PromptEN.exe --selftest <dir>`: drives every surface through its states, renders each to a PNG
/// (CI uploads them, so the UI can be reviewed without a Windows machine) and exits 0 / 1.
internal static class SelfTest
{
    public static async void Run(App app, string dir)
    {
        var report = new List<string>();
        var ok = true;
        var watchdog = new DispatcherTimer { Interval = TimeSpan.FromSeconds(90) };
        watchdog.Tick += (_, _) =>
        {
            report.Add("TIMEOUT");
            File.WriteAllLines(Path.Combine(dir, "selftest.txt"), report);
            app.Shutdown(2);
        };
        watchdog.Start();
        try
        {
            Directory.CreateDirectory(dir);
            var vm = app.Vm;
            var capsule = app.Capsule;
            capsule.Left = 40;
            capsule.Top = 40;
            Show(capsule, report);
            await Settle();
            Render(capsule, dir, "capsule-1-idle", report);
            vm.SetCapsule(CapsuleMood.Working, "简中→英语...");
            await Settle();
            Render(capsule, dir, "capsule-2-working", report);
            vm.SetCapsule(CapsuleMood.Listening, "…把用户列表接口加上分页");
            await Settle();
            Render(capsule, dir, "capsule-3-listening", report);
            vm.SetCapsule(CapsuleMood.Success, "✓ 已替换为英语");
            await Settle();
            Render(capsule, dir, "capsule-4-success", report);
            vm.SetCapsule(CapsuleMood.Error, "请求失败");
            await Settle();
            Render(capsule, dir, "capsule-5-error", report);
            foreach (var skin in Skins.All)
            {
                app.Settings.Skin = skin.Id;
                vm.SetCapsule(CapsuleMood.Idle, null);
                await Settle();
                Render(capsule, dir, $"capsule-skin-{skin.Id}", report);
            }
            app.Settings.Skin = "obsidian";
            capsule.Hide();

            var panel = app.Panel;
            panel.Left = 40;
            panel.Top = 140;
            vm.IsPanelOpen = true;
            vm.ActiveTab = PanelTab.Translator;
            Show(panel, report);
            await Settle();
            Render(panel, dir, "panel-1-empty", report);
            vm.SourceText = "帮我检查一下登录接口为什么返回500错误，先别改代码";
            vm.TranslatedText = "Check why the login endpoint returns a 500 error. Don't change any code yet.";
            vm.StatusMessage = "✓ 已复制英语 · 0.8s";
            await Settle();
            Render(panel, dir, "panel-2-result", report);

            var pair = new ResolvedLanguagePair(AppLanguage.ZhHans, AppLanguage.EnUS, "");
            vm.History.Add(TranslationHistoryItem.Create("帮我把用户列表接口加上分页", "Add pagination to the user list endpoint.", pair, TranslationMode.Precise, TargetAgent.ClaudeCode));
            vm.History.Add(TranslationHistoryItem.Create("Race conditions only show up under load.", "竞态条件只在高负载下出现。", new ResolvedLanguagePair(AppLanguage.EnUS, AppLanguage.ZhHans, ""), TranslationMode.Precise, TargetAgent.Universal));
            vm.ActiveTab = PanelTab.History;
            await Settle();
            Render(panel, dir, "panel-3-history", report);
            vm.ActiveTab = PanelTab.Settings;
            await Settle();
            Render(panel, dir, "panel-4-settings", report);
            if (panel.FindName("SettingsStack") is FrameworkElement stack) RenderElement(stack, dir, "panel-5-settings-full", report);

            // Non-visual sanity checks that need Windows.
            report.Add($"voice engine idle: {vm.Voice.Current == VoiceInputEngine.Phase.Idle}");
            report.Add($"uia root: {System.Windows.Automation.AutomationElement.RootElement is not null}");
            report.Add($"dpapi roundtrip: {new Services.DpapiProtector().Unprotect(new Services.DpapiProtector().Protect("k")) == "k"}");
        }
        catch (Exception e)
        {
            ok = false;
            report.Add("EXCEPTION " + e);
        }
        watchdog.Stop();
        File.WriteAllLines(Path.Combine(dir, "selftest.txt"), report);
        app.Shutdown(ok ? 0 : 1);
    }

    private static void Show(Window window, List<string> report)
    {
        try
        {
            window.Show();
        }
        catch (Exception e)
        {
            report.Add($"show {window.GetType().Name} failed (rendering off-screen): {e.Message}");
        }
    }

    private static async Task Settle()
    {
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        await Task.Delay(180);
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
    }

    private static void Render(Window window, string dir, string name, List<string> report)
    {
        if (window.Content is FrameworkElement root) RenderElement(root, dir, name, report);
    }

    private static void RenderElement(FrameworkElement root, string dir, string name, List<string> report)
    {
        root.UpdateLayout();
        if (root.ActualWidth < 1 || root.ActualHeight < 1)
        {
            root.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            root.Arrange(new Rect(root.DesiredSize));
            root.UpdateLayout();
        }
        double w = Math.Ceiling(root.ActualWidth), h = Math.Ceiling(root.ActualHeight);
        const double scale = 2;
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            // A desktop-like backdrop, so the transparent margin and the shadow read correctly.
            dc.DrawRectangle(new SolidColorBrush(Color.FromRgb(0x2B, 0x2D, 0x36)), null, new Rect(0, 0, w, h));
            dc.DrawRectangle(new VisualBrush(root) { Stretch = Stretch.None, AlignmentX = AlignmentX.Left, AlignmentY = AlignmentY.Top }, null, new Rect(0, 0, w, h));
        }
        var bitmap = new RenderTargetBitmap((int)(w * scale), (int)(h * scale), 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using (var file = File.Create(Path.Combine(dir, name + ".png"))) encoder.Save(file);
        report.Add($"{name}: {w}x{h}");
    }
}
