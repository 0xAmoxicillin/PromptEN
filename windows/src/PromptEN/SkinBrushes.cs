using System.Windows;
using System.Windows.Media;
using PromptEN.Core;

namespace PromptEN.App;

/// Brushes for the dynamic island, built from the shared skin palettes (macOS `AppSkin`).
internal static class SkinBrushes
{
    public static Color C(string hex) => (Color)ColorConverter.ConvertFromString(hex);

    public static Color Alpha(Color c, double a) => Color.FromArgb((byte)Math.Round(a * 255), c.R, c.G, c.B);

    public static SolidColorBrush Solid(string hex, double alpha = 1) => Frozen(new SolidColorBrush(Alpha(C(hex), alpha * (C(hex).A / 255.0))));

    public static readonly Color Emerald = C(Skins.Emerald), Coral = C(Skins.Coral), Rose = C(Skins.Rose), Tangerine = C(Skins.Tangerine);
    public static readonly Brush EmeraldBrush = Frozen(new SolidColorBrush(Emerald));
    public static readonly Brush CoralBrush = Frozen(new SolidColorBrush(Coral));
    public static readonly Brush RoseBrush = Frozen(new SolidColorBrush(Rose));
    public static readonly Brush IdleText = Frozen(new SolidColorBrush(Color.FromArgb(0xE6, 0xFF, 0xFF, 0xFF)));
    public static readonly Brush DimText = Frozen(new SolidColorBrush(Color.FromArgb(0xBF, 0xFF, 0xFF, 0xFF)));

    public static Brush Surface(SkinPalette p) => Frozen(new LinearGradientBrush(Alpha(C(p.BgTop), 0.97), Alpha(C(p.BgBottom), 0.98), 90));

    public static Brush RimIdle(SkinPalette p) => Frozen(Gradient(p.RimIdle.Select(C).ToArray(), new Point(0, 0), new Point(1, 1)));

    /// Rotates with `rotation` (animated while working), standing in for the macOS angular gradient.
    public static Brush Working(SkinPalette p, Transform rotation) =>
        Rotating(p.Working.Select(C).ToArray(), rotation);

    public static Brush Listening(Transform rotation) =>
        Rotating([Rose, Tangerine, C("#FFFFDB94"), Rose], rotation);

    public static readonly Brush Success = Frozen(Gradient([C("#FF38F0AD"), C("#FF24B88A")], new Point(0, 0), new Point(1, 1)));
    public static readonly Brush Error = Frozen(Gradient([C("#FFFA6B6B"), C("#FFE6474F")], new Point(0, 0), new Point(1, 1)));

    public static Brush AccentPill(SkinPalette p) => Frozen(new LinearGradientBrush(C(p.AccentStart), C(p.AccentEnd), 45));

    private static Brush Rotating(Color[] colors, Transform rotation)
    {
        var brush = Gradient(colors, new Point(0, 0.5), new Point(1, 0.5));
        brush.RelativeTransform = rotation;
        return brush;
    }

    private static LinearGradientBrush Gradient(Color[] colors, Point start, Point end)
    {
        var stops = new GradientStopCollection();
        for (var i = 0; i < colors.Length; i++) stops.Add(new GradientStop(colors[i], colors.Length == 1 ? 0 : (double)i / (colors.Length - 1)));
        return new LinearGradientBrush(stops, start, end);
    }

    private static T Frozen<T>(T freezable) where T : Freezable
    {
        freezable.Freeze();
        return freezable;
    }
}
