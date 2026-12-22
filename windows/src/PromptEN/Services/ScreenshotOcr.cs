using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;

namespace PromptEN.App.Services;

/// 截图翻译: lets the user drag a rectangle over the screen, captures those pixels and runs
/// Windows' built-in OCR (Windows.Media.Ocr, fully on-device). Returns null when cancelled.
internal static class ScreenshotOcr
{
    public static async Task<string?> CaptureAndRecognizeAsync()
    {
        var overlay = new ScreenshotOverlayWindow();
        if (overlay.ShowDialog() != true) return null;
        var bounds = overlay.SelectedPixels;

        // Let the translucent picker disappear before copying pixels from the desktop.
        await Task.Delay(90);
        using var bitmap = new Bitmap(bounds.Width, bounds.Height, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bitmap))
        {
            g.CopyFromScreen(bounds.X, bounds.Y, 0, 0, new System.Drawing.Size(bounds.Width, bounds.Height), CopyPixelOperation.SourceCopy);
        }
        return await RecognizeTextAsync(bitmap);
    }

    public static async Task<string> RecognizeTextAsync(Bitmap source)
    {
        var engine = PickEngine();
        using var bitmap = FitToOcrLimitAndCopy(source);
        using var software = await ToSoftwareBitmapAsync(bitmap);
        var result = await engine.RecognizeAsync(software);
        return string.Join("\n", result.Lines.Select(line => line.Text.Trim()).Where(text => text.Length > 0));
    }

    /// Used by the self-test report so CI logs show which OCR languages the runner has.
    public static string AvailableLanguages()
    {
        try
        {
            return string.Join(", ", OcrEngine.AvailableRecognizerLanguages.Select(language => language.LanguageTag));
        }
        catch (Exception e)
        {
            return "error: " + e.Message;
        }
    }

    private static OcrEngine PickEngine()
    {
        var available = OcrEngine.AvailableRecognizerLanguages;
        string[] preferred = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"];
        foreach (var tag in preferred)
        {
            var language = available.FirstOrDefault(l => l.LanguageTag.StartsWith(tag, StringComparison.OrdinalIgnoreCase));
            if (language is null) continue;
            if (OcrEngine.TryCreateFromLanguage(language) is { } engine) return engine;
        }
        return OcrEngine.TryCreateFromUserProfileLanguages()
            ?? throw new InvalidOperationException("没有可用的 OCR 语言包。请在 Windows 设置 → 时间和语言 → 语言和区域 中为「中文(简体)」或 English 安装「光学字符识别」功能后重试。");
    }

    private static Bitmap FitToOcrLimitAndCopy(Bitmap source)
    {
        var max = (int)OcrEngine.MaxImageDimension;
        var scale = max > 0 ? Math.Min(1.0, Math.Min(max / (double)source.Width, max / (double)source.Height)) : 1.0;
        var width = Math.Max(1, (int)Math.Floor(source.Width * scale));
        var height = Math.Max(1, (int)Math.Floor(source.Height * scale));
        var copy = new Bitmap(width, height, PixelFormat.Format32bppArgb);
        using var g = Graphics.FromImage(copy);
        if (scale < 1.0)
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(source, 0, 0, width, height);
        }
        else
        {
            g.DrawImageUnscaled(source, 0, 0);
        }
        return copy;
    }

    private static async Task<SoftwareBitmap> ToSoftwareBitmapAsync(Bitmap bitmap)
    {
        var rect = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        var data = bitmap.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        var pixels = new byte[bitmap.Width * bitmap.Height * 4];
        try
        {
            if (data.Stride == bitmap.Width * 4)
            {
                Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
            }
            else
            {
                for (var y = 0; y < bitmap.Height; y++)
                    Marshal.Copy(data.Scan0 + y * data.Stride, pixels, y * bitmap.Width * 4, bitmap.Width * 4);
            }
        }
        finally
        {
            bitmap.UnlockBits(data);
        }

        using var stream = new InMemoryRandomAccessStream();
        var writer = new DataWriter(stream);
        writer.WriteBytes(pixels);
        await writer.StoreAsync();
        await writer.FlushAsync();
        writer.DetachStream();
        writer.Dispose();
        stream.Seek(0);
        var decoder = await BitmapDecoder.CreateAsync(stream);
        return await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied);
    }
}
