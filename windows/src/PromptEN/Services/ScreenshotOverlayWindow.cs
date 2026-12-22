using System.Globalization;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;

namespace PromptEN.App.Services;

/// Full-virtual-screen picker for 截图翻译. The window is translucent: everything outside the drag
/// rectangle is dimmed, the selected area stays clear with a crisp dashed frame, size tag and hint.
internal sealed class ScreenshotOverlayWindow : Window
{
    private readonly OverlayCanvas _canvas = new();
    private Point? _startLocal;
    private Point _endLocal;
    private Point _startScreen;
    private Point _endScreen;
    private bool _dragging;

    /// Physical screen pixels of the chosen region, ready for Graphics.CopyFromScreen.
    public Int32Rect SelectedPixels { get; private set; }

    public ScreenshotOverlayWindow()
    {
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = false;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.Manual;
        Left = SystemParameters.VirtualScreenLeft;
        Top = SystemParameters.VirtualScreenTop;
        Width = SystemParameters.VirtualScreenWidth;
        Height = SystemParameters.VirtualScreenHeight;
        Cursor = Cursors.Cross;
        Focusable = true;
        Content = _canvas;
        Loaded += (_, _) =>
        {
            Activate();
            _canvas.Focus();
            Keyboard.Focus(_canvas);
        };
        MouseLeftButtonDown += OnMouseDown;
        MouseMove += OnMouseMove;
        MouseLeftButtonUp += OnMouseUp;
        MouseRightButtonDown += (_, e) =>
        {
            e.Handled = true;
            Cancel();
        };
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key != Key.Escape) return;
            e.Handled = true;
            Cancel();
        };
    }

    private void OnMouseDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton != MouseButton.Left) return;
        _startLocal = e.GetPosition(this);
        _endLocal = _startLocal.Value;
        _startScreen = PointToScreen(_startLocal.Value);
        _endScreen = _startScreen;
        _dragging = true;
        CaptureMouse();
        _canvas.Selection = Rect.Empty;
        _canvas.InvalidateVisual();
        e.Handled = true;
    }

    private void OnMouseMove(object sender, MouseEventArgs e)
    {
        if (!_dragging || _startLocal is not { } start) return;
        _endLocal = e.GetPosition(this);
        _endScreen = PointToScreen(_endLocal);
        _canvas.Selection = new Rect(start, _endLocal);
        _canvas.InvalidateVisual();
    }

    private void OnMouseUp(object sender, MouseButtonEventArgs e)
    {
        if (!_dragging || e.ChangedButton != MouseButton.Left) return;
        _dragging = false;
        ReleaseMouseCapture();
        var local = new Rect(_startLocal ?? default, _endLocal);
        var left = Math.Min(_startScreen.X, _endScreen.X);
        var top = Math.Min(_startScreen.Y, _endScreen.Y);
        var width = (int)Math.Round(Math.Abs(_endScreen.X - _startScreen.X));
        var height = (int)Math.Round(Math.Abs(_endScreen.Y - _startScreen.Y));
        if (local.Width < 4 || local.Height < 4 || width < 8 || height < 8)
        {
            Cancel();
            return;
        }
        SelectedPixels = new Int32Rect((int)Math.Round(left), (int)Math.Round(top), width, height);
        DialogResult = true;
    }

    private void Cancel()
    {
        _dragging = false;
        if (IsMouseCaptured) ReleaseMouseCapture();
        DialogResult = false;
    }

    private sealed class OverlayCanvas : FrameworkElement
    {
        public OverlayCanvas()
        {
            Focusable = true;
        }

        public Rect Selection { get; set; }

        private static readonly Brush Dim = Freeze(new SolidColorBrush(Color.FromArgb(0x86, 0, 0, 0)));
        private static readonly Brush HoleTint = Freeze(new SolidColorBrush(Color.FromArgb(0x22, 0x50, 0xA0, 0xFF)));
        private static readonly Brush Accent = Freeze(new SolidColorBrush(Color.FromRgb(0x78, 0xAA, 0xFF)));
        private static readonly Brush Pill = Freeze(new SolidColorBrush(Color.FromArgb(0xE8, 0x10, 0x12, 0x18)));
        private static readonly Typeface Ui = new(new FontFamily("Microsoft YaHei UI"), FontStyles.Normal, FontWeights.Normal, FontStretches.Normal);

        private static T Freeze<T>(T freezable) where T : Freezable
        {
            freezable.Freeze();
            return freezable;
        }

        protected override HitTestResult HitTestCore(PointHitTestParameters hitTestParameters) =>
            new PointHitTestResult(this, hitTestParameters.HitPoint);

        protected override void OnRender(DrawingContext dc)
        {
            var full = new Rect(0, 0, ActualWidth, ActualHeight);
            // Even a transparent fill makes the whole virtual screen hit-testable for the mouse.
            dc.DrawRectangle(Brushes.Transparent, null, full);
            var pixelsPerDip = VisualTreeHelper.GetDpi(this).PixelsPerDip;
            var hasSelection = !Selection.IsEmpty && Selection.Width > 0.5 && Selection.Height > 0.5;

            if (!hasSelection)
            {
                dc.DrawRectangle(Dim, null, full);
            }
            else
            {
                var outside = new CombinedGeometry(GeometryCombineMode.Exclude, new RectangleGeometry(full), new RectangleGeometry(Selection));
                dc.DrawGeometry(Dim, null, outside);
                dc.DrawRectangle(HoleTint, null, Selection);
                var border = new Pen(Accent, 1.6) { DashStyle = DashStyles.Dash };
                border.Freeze();
                dc.DrawRectangle(null, border, Selection);
                foreach (var corner in new[] { Selection.TopLeft, Selection.TopRight, Selection.BottomLeft, Selection.BottomRight })
                    dc.DrawEllipse(Accent, null, corner, 3.2, 3.2);

                var tag = MakeText($"{Selection.Width:0} × {Selection.Height:0}", 10.5, Brushes.White, pixelsPerDip);
                var tagX = Selection.X + 6;
                var tagY = Math.Max(4, Selection.Y - tag.Height - 8);
                dc.DrawRoundedRectangle(Pill, null, new Rect(tagX, tagY, tag.Width + 12, tag.Height + 6), 4, 4);
                dc.DrawText(tag, new Point(tagX + 6, tagY + 3));
            }

            var hint = MakeText("拖动框选要翻译的文字 · 右键 / Esc 取消", 11.5, Brushes.White, pixelsPerDip);
            var hintX = Math.Max(12, (ActualWidth - hint.Width - 24) / 2);
            dc.DrawRoundedRectangle(Pill, null, new Rect(hintX, 22, hint.Width + 24, hint.Height + 12), 6, 6);
            dc.DrawText(hint, new Point(hintX + 12, 28));
        }

        private static FormattedText MakeText(string text, double size, Brush brush, double pixelsPerDip) =>
            new(text, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, Ui, size, brush, pixelsPerDip);
    }
}
