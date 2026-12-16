namespace PromptEN.Core;

/// One skin of the dynamic island. Colours are #AARRGGBB, generated from the macOS `AppSkin`.
public sealed record SkinPalette(
    string Id,
    string Title,
    string BgTop,
    string BgBottom,
    string AccentStart,
    string AccentEnd,
    string Amber,
    string[] RimIdle,
    string[] Working,
    string WorkingGlow);

public static partial class Skins
{
    public static SkinPalette Get(string? id) => All.FirstOrDefault(s => s.Id == id) ?? All[0];

    // Shared status colours (ObsidianTheme on macOS).
    public const string Emerald = "#FF38F0AD";
    public const string Coral = "#FFFA6B6B";
    public const string Rose = "#FFFF5C78";
    public const string Tangerine = "#FFFFA154";
}
