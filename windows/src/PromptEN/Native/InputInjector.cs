using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using static PromptEN.App.Native.Win32;

namespace PromptEN.App.Native;

/// Types into another app the way the macOS TextInjector does: paced Backspace, then Ctrl+V
/// through the clipboard. Each modified key is a real down/up pair, and a hotkey's modifiers are
/// released first, or they would merge into the injected keys (Ctrl+Alt+R -> Ctrl+Alt+V).
internal static class InputInjector
{
    /// Marks our own events so the low-level voice-key hook can ignore them.
    public static readonly IntPtr InjectedTag = new(0x50524E45);

    private static readonly ushort[] Modifiers = [VK_LSHIFT, VK_RSHIFT, VK_LCONTROL, VK_RCONTROL, VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN];

    private static INPUT Key(ushort vk, bool up)
    {
        var extended = vk is VK_RCONTROL or VK_RMENU or VK_RWIN or VK_LWIN;
        return new INPUT
        {
            type = INPUT_KEYBOARD,
            U = new InputUnion
            {
                ki = new KEYBDINPUT
                {
                    wVk = vk,
                    wScan = (ushort)MapVirtualKey(vk, 0),
                    dwFlags = (up ? KEYEVENTF_KEYUP : 0) | (extended ? KEYEVENTF_EXTENDEDKEY : 0),
                    dwExtraInfo = InjectedTag,
                },
            },
        };
    }

    private static void Send(params INPUT[] inputs) => SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<INPUT>());

    public static bool AnyModifierDown() => Modifiers.Any(vk => IsKeyDown(vk));

    /// Waits for the user to let go of a hotkey's modifiers; whatever is still "down" after the
    /// timeout is stale state and gets released, or it would merge into every injected key.
    public static async Task WaitForModifiersReleasedAsync(TimeSpan timeout)
    {
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline)
        {
            if (!AnyModifierDown()) return;
            await Task.Delay(25);
        }
        foreach (var vk in Modifiers.Where(vk => IsKeyDown(vk))) Send(Key(vk, up: true));
        await Task.Delay(30);
    }

    public static void TapBackspace() => Send(Key(VK_BACK, false), Key(VK_BACK, true));

    public static void PressPaste() => Send(Key(VK_CONTROL, false), Key(VK_V, false), Key(VK_V, true), Key(VK_CONTROL, true));

    /// Brings `hwnd` to the front. Allowed for us when PromptEN owns the foreground (the panel was
    /// just clicked); otherwise the classic AttachThreadInput dance makes Windows accept it.
    public static async Task<bool> BringToFrontAsync(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero || !IsWindow(hwnd)) return false;
        if (GetForegroundWindow() == hwnd) return true;
        if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
        ForceForeground(hwnd);
        for (var i = 0; i < 24; i++)
        {
            await Task.Delay(40);
            if (GetForegroundWindow() == hwnd)
            {
                await Task.Delay(120); // let its focused control settle
                return true;
            }
        }
        return false;
    }

    /// SetForegroundWindow, and if Windows refuses (PromptEN is not the foreground app, e.g. after a
    /// click on the never-activating capsule) the AttachThreadInput dance that makes it accept.
    public static void ForceForeground(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero || GetForegroundWindow() == hwnd || SetForegroundWindow(hwnd)) return;
        var fgThread = GetWindowThreadProcessId(GetForegroundWindow(), out _);
        var ours = GetCurrentThreadId();
        if (fgThread == 0 || fgThread == ours)
        {
            SetForegroundWindow(hwnd);
            return;
        }
        AttachThreadInput(ours, fgThread, true);
        SetForegroundWindow(hwnd);
        AttachThreadInput(ours, fgThread, false);
    }

    /// Puts `text` into the focused input of `target`: Backspace × deleteCount first, then Ctrl+V.
    /// The pasted text stays on the clipboard, so the user can paste it again later;
    /// `restoreClipboard: true` puts the previous clipboard back afterwards (temporary paste).
    public static async Task<bool> DeliverAsync(string text, IntPtr target, int deleteCount, bool restoreClipboard)
    {
        if (target != IntPtr.Zero && !await BringToFrontAsync(target)) return false;
        await WaitForModifiersReleasedAsync(TimeSpan.FromSeconds(1));
        var snapshot = restoreClipboard ? ClipboardSnapshot.Capture() : null;
        for (var i = 0; i < deleteCount; i++)
        {
            TapBackspace();
            // TUIs (Claude Code, Codex) may read a burst of Backspaces as one key: pace them.
            await Task.Delay(i % 10 == 9 ? 14 : 6);
        }
        if (deleteCount > 0) await Task.Delay(80);
        if (!ClipboardOps.SetText(text, transient: restoreClipboard)) return false;
        var written = GetClipboardSequenceNumber();
        PressPaste();
        if (snapshot is not null)
        {
            await Task.Delay(800);
            if (GetClipboardSequenceNumber() == written) snapshot.Restore();
        }
        return true;
    }
}

/// Clipboard access with the retries Windows needs (another app may hold it open for a moment).
internal static class ClipboardOps
{
    /// Sequence numbers of PromptEN's own writes, so they never count as "the user copied".
    public static readonly HashSet<uint> OwnWrites = [];

    public static string? GetText()
    {
        for (var attempt = 0; attempt < 6; attempt++)
        {
            try
            {
                return Clipboard.ContainsText() ? Clipboard.GetText() : null;
            }
            catch (COMException)
            {
                Thread.Sleep(30);
            }
        }
        return null;
    }

    public static bool SetText(string text, bool transient = false)
    {
        var data = new DataObject();
        data.SetData(DataFormats.UnicodeText, text);
        data.SetData(DataFormats.Text, text);
        if (transient)
        {
            // Keeps a temporary voice paste out of Win+V history, cloud clipboard and clipboard managers.
            data.SetData("ExcludeClipboardContentFromMonitorProcessing", new MemoryStream(new byte[] { 1 }));
            data.SetData("CanIncludeInClipboardHistory", new MemoryStream(BitConverter.GetBytes(0)));
            data.SetData("CanUploadToCloudClipboard", new MemoryStream(BitConverter.GetBytes(0)));
        }
        return SetDataObject(data);
    }

    public static bool SetDataObject(IDataObject data)
    {
        for (var attempt = 0; attempt < 8; attempt++)
        {
            try
            {
                Clipboard.SetDataObject(data, copy: true);
                lock (OwnWrites)
                {
                    OwnWrites.Add(Win32.GetClipboardSequenceNumber());
                    if (OwnWrites.Count > 32) OwnWrites.Remove(OwnWrites.Min());
                }
                return true;
            }
            catch (COMException)
            {
                Thread.Sleep(30);
            }
        }
        return false;
    }

    public static bool IsOwnWrite(uint sequence)
    {
        lock (OwnWrites) return OwnWrites.Contains(sequence);
    }
}

/// Every format on the clipboard, so a temporary paste can put the user's clipboard back.
internal sealed class ClipboardSnapshot
{
    private readonly DataObject? _data;

    private ClipboardSnapshot(DataObject? data) => _data = data;

    public static ClipboardSnapshot Capture()
    {
        try
        {
            var source = Clipboard.GetDataObject();
            if (source is null) return new ClipboardSnapshot(null);
            var copy = new DataObject();
            foreach (var format in source.GetFormats(false))
            {
                try
                {
                    if (source.GetData(format, false) is { } value) copy.SetData(format, value);
                }
                catch (Exception e) when (e is COMException or OutOfMemoryException or InvalidOperationException)
                {
                    // A format that cannot be rendered right now is skipped; text and files still come back.
                }
            }
            return new ClipboardSnapshot(copy);
        }
        catch (COMException)
        {
            return new ClipboardSnapshot(null);
        }
    }

    public void Restore()
    {
        if (_data is null) return;
        ClipboardOps.SetDataObject(_data);
    }
}
