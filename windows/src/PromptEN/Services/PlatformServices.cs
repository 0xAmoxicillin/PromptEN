using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Windows;
using Microsoft.Win32;
using PromptEN.Core;
using Forms = System.Windows.Forms;

namespace PromptEN.App.Services;

/// API keys at rest: DPAPI, bound to this Windows user (like the macOS Keychain).
internal sealed class DpapiProtector : ISecretProtector
{
    private const string Prefix = "dpapi:";
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("PromptEN.v1");

    public string Protect(string plain) =>
        Prefix + Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(plain), Entropy, DataProtectionScope.CurrentUser));

    public string Unprotect(string stored) => stored.StartsWith(Prefix, StringComparison.Ordinal)
        ? Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(stored[Prefix.Length..]), Entropy, DataProtectionScope.CurrentUser))
        : stored;
}

/// "开机自动启动": the per-user Run key, no admin rights needed.
internal static class StartupRegistration
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    public static void Apply(bool enabled)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey, writable: true);
            if (key is null) return;
            if (enabled && Environment.ProcessPath is { } exe) key.SetValue("PromptEN", $"\"{exe}\"");
            else if (key.GetValue("PromptEN") is not null) key.DeleteValue("PromptEN");
        }
        catch (Exception e) when (e is UnauthorizedAccessException or System.Security.SecurityException or System.IO.IOException)
        {
        }
    }
}

/// Notification-area icon: left click shows / hides, right click opens the menu (the macOS menu bar item).
internal sealed class TrayIcon : IDisposable
{
    private readonly Forms.NotifyIcon _icon;

    public TrayIcon(App app)
    {
        var stream = Application.GetResourceStream(new Uri("pack://application:,,,/Assets/PromptEN.ico"))!.Stream;
        _icon = new Forms.NotifyIcon
        {
            Icon = new System.Drawing.Icon(stream, new System.Drawing.Size(32, 32)),
            Text = "PromptEN · 左键显示/隐藏 · 右键更多",
            Visible = true,
        };
        var menu = new Forms.ContextMenuStrip();
        void Item(string text, Action action) => menu.Items.Add(text, null, (_, _) => app.Dispatcher.BeginInvoke(action));
        Item("展开输入框", app.ShowPanel);
        Item("显示灵动岛胶囊", app.ShowCapsule);
        Item("秒译剪贴板 · 替换原文", () =>
        {
            app.ShowCapsule();
            app.Vm.QuickTranslateClipboard();
        });
        Item("语音输入：说中文直接输入译文", () =>
        {
            app.ShowCapsule();
            app.Vm.ToggleVoice(intoPanel: false);
        });
        var shotBadge = HotkeyPresets.ShortBadge(HotkeyPresets.Find(HotkeyPresets.Screenshot, app.Settings.ScreenshotHotkey));
        Item($"截图翻译：框选屏幕文字翻译 ({shotBadge})", app.Vm.RequestScreenshotTranslation);
        menu.Items.Add(new Forms.ToolStripSeparator());
        Item("接口与快捷键设置...", () =>
        {
            app.Vm.ActiveTab = PanelTab.Settings;
            app.ShowPanel();
        });
        Item("彻底隐藏窗口", app.HideAll);
        menu.Items.Add(new Forms.ToolStripSeparator());
        Item("退出 PromptEN", app.Quit);
        _icon.ContextMenuStrip = menu;
        _icon.MouseUp += (_, e) =>
        {
            if (e.Button == Forms.MouseButtons.Left) app.Dispatcher.BeginInvoke(app.ToggleVisibility);
        };
    }

    public void Notify(string message) => _icon.ShowBalloonTip(4000, "PromptEN", message, Forms.ToolTipIcon.Info);

    public void Dispose()
    {
        _icon.Visible = false;
        _icon.Dispose();
    }
}
