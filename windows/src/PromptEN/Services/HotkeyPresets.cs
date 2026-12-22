using static PromptEN.App.Native.Win32;

namespace PromptEN.App.Services;

public sealed record HotkeyPreset(string Id, string Label, uint Modifiers, uint Key);

public sealed record VoiceLocale(string Id, string Label);

/// Windows key choices. Defaults avoid browser / VS Code shortcuts: Ctrl+Shift+R is a hard reload,
/// Ctrl+Shift+E the VS Code explorer, Alt+Space the window menu.
public static class HotkeyPresets
{
    public static readonly HotkeyPreset[] Toggle =
    [
        new("ctrl_alt_e", "Ctrl + Alt + E（推荐）", MOD_CONTROL | MOD_ALT, 0x45),
        new("ctrl_alt_t", "Ctrl + Alt + T", MOD_CONTROL | MOD_ALT, 0x54),
        new("alt_backtick", "Alt + `", MOD_ALT, 0xC0),
        new("disabled", "关闭", 0, 0),
    ];

    public static readonly HotkeyPreset[] Quick =
    [
        new("ctrl_alt_r", "Ctrl + Alt + R（推荐）", MOD_CONTROL | MOD_ALT, 0x52),
        new("ctrl_alt_q", "Ctrl + Alt + Q", MOD_CONTROL | MOD_ALT, 0x51),
        new("disabled", "关闭", 0, 0),
    ];

    /// "right_ctrl" is watched by the keyboard hook (hold to talk / tap for hands-free); the
    /// others are plain hotkeys that toggle listening.
    public static readonly HotkeyPreset[] Voice =
    [
        new("right_ctrl", "右 Ctrl（按住说话 / 轻按免提）", 0, 0),
        new("ctrl_alt_space", "Ctrl + Alt + Space", MOD_CONTROL | MOD_ALT, VK_SPACE),
        new("ctrl_alt_v", "Ctrl + Alt + V", MOD_CONTROL | MOD_ALT, 0x56),
        new("disabled", "关闭", 0, 0),
    ];

    /// Screenshot OCR translation shortcuts; the list avoids Ctrl+Shift+S (Save As) and other common ones.
    public static readonly HotkeyPreset[] Screenshot =
    [
        new("ctrl_alt_s", "Ctrl + Alt + S（推荐）", MOD_CONTROL | MOD_ALT, 0x53),
        new("ctrl_shift_x", "Ctrl + Shift + X", MOD_CONTROL | MOD_SHIFT, 0x58),
        new("ctrl_alt_x", "Ctrl + Alt + X", MOD_CONTROL | MOD_ALT, 0x58),
        new("alt_shift_s", "Alt + Shift + S", MOD_ALT | MOD_SHIFT, 0x53),
        new("ctrl_shift_2", "Ctrl + Shift + 2", MOD_CONTROL | MOD_SHIFT, 0x32),
        new("disabled", "关闭", 0, 0),
    ];

    /// Records, not tuples: WPF binds to properties, and tuple members are fields.
    public static readonly VoiceLocale[] VoiceLocales =
    [
        new("zh-CN", "普通话"), new("zh-HK", "粤语"), new("zh-TW", "台湾国语"), new("en-US", "English"), new("ja-JP", "日本語"), new("ko-KR", "한국어"),
    ];

    public static HotkeyPreset Find(HotkeyPreset[] list, string id) => list.FirstOrDefault(p => p.Id == id) ?? list[0];

    public static string ShortBadge(HotkeyPreset p) => p.Id switch
    {
        "right_ctrl" => "右 Ctrl",
        "disabled" => "无快捷键",
        _ => p.Label.Replace("（推荐）", "").Replace(" ", ""),
    };
}
