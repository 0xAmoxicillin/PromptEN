using System;
using System.Globalization;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;

namespace PromptEN.App;

/// <summary>
/// Pixel-art "Clawd" crab + baby crab strolling on top of the capsule — the Windows twin of the macOS
/// ClaudeMascotRunwayView. Idle naps after ~14 s to keep CPU at zero; wakes on mood changes.
/// </summary>
public sealed class MascotView : FrameworkElement
{
    private const double TrackWidth = 246;
    private const double RunwayHeight = 22;
    private const double GroundMargin = 1;

    private readonly DispatcherTimer _timer;
    private CapsuleMood _mood = CapsuleMood.Idle;
    private double _posX = 56;
    private double _miniPosX = 34;
    private double _direction = 1;
    private double _jumpOffset;
    private int _walkTick;
    private bool _blinking;
    private bool _sleeping;
    private int _idleSteps;

    private static readonly Brush Body = Frozen(0xDE, 0x78, 0x59);       // rgb(0.87, 0.47, 0.35)
    private static readonly Brush Highlight = Frozen(0xF2, 0xA1, 0x85);  // rgb(0.95, 0.63, 0.52)
    private static readonly Brush Shadow = Frozen(0xB0, 0x54, 0x3B);     // rgb(0.69, 0.33, 0.23)
    private static readonly Brush Eye = Frozen(0x14, 0x14, 0x1C);        // rgb(0.08, 0.08, 0.11)
    private static readonly Brush MiniBody = Frozen(0xE6, 0x87, 0x69);   // rgb(0.90, 0.53, 0.41)
    private static readonly Brush MiniShadow = Frozen(0xB3, 0x59, 0x40); // rgb(0.70, 0.35, 0.25)
    private static readonly Brush SparkleGold = Frozen(0xFC, 0xC7, 0x52);
    private static readonly Brush SparkleMint = Frozen(0x38, 0xEB, 0xA3);
    private static readonly Brush SleepInk = Frozen(0x73, 0xFF, 0xFF, 0xFF);

    public MascotView()
    {
        Width = TrackWidth;
        Height = RunwayHeight;
        IsHitTestVisible = false;
        SnapsToDevicePixels = true;
        _timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(300) };
        _timer.Tick += OnTick;
        Loaded += (_, _) => { if (IsVisible) EnsureTimer(); };
        Unloaded += (_, _) => _timer.Stop();
        IsVisibleChanged += (_, _) =>
        {
            if (IsVisible) EnsureTimer();
            else _timer.Stop();
        };
    }

    /// <summary>Matches the capsule mood: working walks faster, success hops, listening stays awake.</summary>
    public void UpdateMood(CapsuleMood mood)
    {
        if (_mood == mood) return;
        _mood = mood;
        Wake(hop: mood == CapsuleMood.Success);
    }

    /// <summary>Call when the capsule is shown/hidden so the idle timer never runs off-screen.</summary>
    public void SetShown(bool shown)
    {
        if (!shown)
        {
            _timer.Stop();
            return;
        }
        if (_mood != CapsuleMood.Idle) Wake(hop: false);
        else EnsureTimer();
    }

    private void Wake(bool hop)
    {
        _sleeping = false;
        _idleSteps = 0;
        if (hop) _jumpOffset = 5.5;
        EnsureTimer();
        InvalidateVisual();
    }

    private void EnsureTimer()
    {
        _timer.Interval = TimeSpan.FromMilliseconds(_mood == CapsuleMood.Working ? 110 : 300);
        if (IsVisible && !_sleeping) _timer.Start();
    }

    private void OnTick(object? sender, EventArgs e)
    {
        if (!IsVisible)
        {
            _timer.Stop();
            return;
        }
        _walkTick++;
        if (_jumpOffset > 0) _jumpOffset = Math.Max(0, _jumpOffset - 2.8);
        _blinking = _walkTick % 13 == 0;

        const double minX = 26;
        var maxX = Math.Max(42, TrackWidth - 30);
        var step = _mood == CapsuleMood.Working ? 4.2 : 2.2;
        var next = _posX + _direction * step;
        if (next >= maxX) { next = maxX; _direction = -1; }
        else if (next <= minX) { next = minX; _direction = 1; }
        _posX = next;

        var desiredMini = Math.Max(minX - 6, Math.Min(maxX + 6, _posX - _direction * 20));
        _miniPosX += (desiredMini - _miniPosX) * 0.35;

        if (_mood == CapsuleMood.Idle)
        {
            _idleSteps++;
            if (_idleSteps >= 45 && _jumpOffset == 0)
            {
                _sleeping = true;
                _blinking = true;
                _timer.Stop(); // fully asleep: 0 timers, 0 % CPU until the mood changes
            }
        }
        else
        {
            _idleSteps = 0;
        }
        InvalidateVisual();
    }

    protected override void OnRender(DrawingContext dc)
    {
        var groundY = ActualHeight - GroundMargin;
        DrawMini(dc, _miniPosX, groundY, (_walkTick + 1) % 2, _sleeping);

        var armsUp = _mood is CapsuleMood.Working or CapsuleMood.Success || _jumpOffset > 0;
        DrawMain(dc, _posX, groundY - _jumpOffset, _walkTick % 2, armsUp, _blinking || _sleeping, _direction >= 0);

        if (_mood == CapsuleMood.Working)
        {
            DrawSparkle(dc, _posX + _direction * 11, groundY - 19 - (_walkTick % 2), SparkleGold);
        }
        else if (_mood == CapsuleMood.Success || _jumpOffset > 1)
        {
            DrawSparkle(dc, _posX, groundY - 21 - _jumpOffset, SparkleMint);
        }
        else if (_sleeping)
        {
            var text = new FormattedText("zZ", CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
                new Typeface("Consolas"), 8, SleepInk, VisualTreeHelper.GetDpi(this).PixelsPerDip);
            dc.DrawText(text, new Point(Math.Round(_posX + 11), Math.Round(groundY - 17)));
        }
    }

    private static void DrawMain(DrawingContext dc, double centerX, double groundY, int stepPhase, bool armsUp, bool blinking, bool facingRight)
    {
        const double px = 2.0;
        var grid = new Brush?[8, 13];
        var armRowTop = armsUp ? 1 : 3;
        var armRowTip = armsUp ? 0 : 2;
        var eyeShift = facingRight ? 1 : 0;

        for (var c = 3; c <= 9; c++) grid[0, c] = Highlight;
        for (var c = 2; c <= 10; c++) grid[1, c] = Body;
        grid[1, 2] = Highlight;
        for (var r = 2; r <= 5; r++)
            for (var c = 2; c <= 10; c++)
                grid[r, c] = r == 5 ? Shadow : Body;

        grid[armRowTop, 1] = Body;
        grid[armRowTop, 11] = Body;
        grid[armRowTip, 0] = Highlight;
        grid[armRowTip, 12] = Highlight;

        var leftEye = 4 + eyeShift;
        var rightEye = 7 + eyeShift;
        if (blinking)
        {
            grid[3, leftEye] = Eye;
            grid[3, rightEye] = Eye;
        }
        else
        {
            grid[2, leftEye] = Eye;
            grid[3, leftEye] = Eye;
            grid[2, rightEye] = Eye;
            grid[3, rightEye] = Eye;
        }

        int[] legs = [3, 5, 7, 9];
        for (var i = 0; i < legs.Length; i++)
        {
            var lc = legs[i];
            grid[6, lc] = Body;
            if ((i + stepPhase) % 2 == 0 || blinking) grid[7, lc] = Shadow;
        }

        var startX = Math.Round(centerX - 13.0 * px / 2.0);
        var startY = Math.Round(groundY - 8.0 * px);
        for (var r = 0; r < 8; r++)
            for (var c = 0; c < 13; c++)
                if (grid[r, c] is { } brush)
                    dc.DrawRectangle(brush, null, new Rect(startX + c * px, startY + r * px, px, px));
    }

    private static void DrawMini(DrawingContext dc, double centerX, double groundY, int stepPhase, bool sleeping)
    {
        const double px = 1.6;
        var grid = new Brush?[5, 7];
        for (var c = 1; c <= 5; c++)
        {
            grid[0, c] = MiniBody;
            grid[1, c] = MiniBody;
            grid[2, c] = MiniBody;
            grid[3, c] = MiniShadow;
        }
        grid[1, 0] = MiniBody;
        grid[1, 6] = MiniBody;
        if (!sleeping)
        {
            grid[1, 2] = Eye;
            grid[1, 4] = Eye;
        }
        grid[4, stepPhase == 0 ? 1 : 2] = MiniShadow;
        grid[4, stepPhase == 0 ? 4 : 5] = MiniShadow;

        var startX = Math.Round(centerX - 7.0 * px / 2.0);
        var startY = Math.Round(groundY - 5.0 * px);
        for (var r = 0; r < 5; r++)
            for (var c = 0; c < 7; c++)
                if (grid[r, c] is { } brush)
                    dc.DrawRectangle(brush, null, new Rect(startX + c * px, startY + r * px, px, px));
    }

    private static void DrawSparkle(DrawingContext dc, double x, double y, Brush brush)
    {
        const double p = 1.8;
        (int dx, int dy)[] cells = [(0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)];
        foreach (var (dx, dy) in cells)
            dc.DrawRectangle(brush, null, new Rect(Math.Round(x) + dx * p, Math.Round(y) + dy * p, p, p));
    }

    private static SolidColorBrush Frozen(byte r, byte g, byte b, byte a = 255)
    {
        var brush = new SolidColorBrush(Color.FromArgb(a, r, g, b));
        brush.Freeze();
        return brush;
    }
}
