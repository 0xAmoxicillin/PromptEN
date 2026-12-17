using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Threading;
using static PromptEN.App.Native.Win32;

namespace PromptEN.App.Native;

/// Hidden message-only window: receives WM_HOTKEY and WM_CLIPBOARDUPDATE.
internal sealed class MessageWindow : IDisposable
{
    private readonly HwndSource _source;

    public event Action<int>? Hotkey;
    public event Action? ClipboardChanged;

    public MessageWindow()
    {
        _source = new HwndSource(new HwndSourceParameters("PromptEN.Messages")
        {
            ParentWindow = HWND_MESSAGE,
            Width = 0,
            Height = 0,
            WindowStyle = 0,
        });
        _source.AddHook(WndProc);
        AddClipboardFormatListener(_source.Handle);
    }

    public IntPtr Handle => _source.Handle;

    public bool Register(int id, uint modifiers, uint vk) => RegisterHotKey(Handle, id, modifiers | MOD_NOREPEAT, vk);

    public void Unregister(int id) => UnregisterHotKey(Handle, id);

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == WM_HOTKEY)
        {
            Hotkey?.Invoke(wParam.ToInt32());
            handled = true;
        }
        else if (msg == WM_CLIPBOARDUPDATE)
        {
            ClipboardChanged?.Invoke();
        }
        return IntPtr.Zero;
    }

    public void Dispose()
    {
        RemoveClipboardFormatListener(Handle);
        _source.Dispose();
    }
}

/// The app the user is in (never PromptEN itself), kept current by a foreground WinEvent hook.
internal sealed class ForegroundTracker : IDisposable
{
    private readonly WinEventDelegate _callback;
    private readonly IntPtr _hook;
    private readonly uint _ownPid = (uint)Environment.ProcessId;

    public IntPtr Window { get; private set; }
    public uint ProcessId { get; private set; }
    public string? ProcessName { get; private set; }
    public string? ProcessPath { get; private set; }

    public ForegroundTracker()
    {
        _callback = (_, _, hwnd, _, _, _, _) => Note(hwnd);
        _hook = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, IntPtr.Zero, _callback, 0, 0,
            WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
        Note(GetForegroundWindow());
    }

    public void Note(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero) return;
        var pid = ProcessIdOf(hwnd);
        if (pid == 0 || pid == _ownPid) return;
        Window = hwnd;
        ProcessId = pid;
        ProcessName = NameOf(pid);
        ProcessPath = PathOf(pid);
    }

    public static string? NameOf(uint pid)
    {
        try
        {
            using var process = Process.GetProcessById((int)pid);
            return process.ProcessName;
        }
        catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception)
        {
            return null;
        }
    }

    /// Full path of the process executable (null when Windows will not tell us, e.g. elevated apps).
    public static string? PathOf(uint pid)
    {
        try
        {
            using var process = Process.GetProcessById((int)pid);
            return process.MainModule?.FileName;
        }
        catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception or NotSupportedException)
        {
            return null;
        }
    }

    public void Dispose() => UnhookWinEvent(_hook);
}

/// Who copied what: the foreground process at each clipboard change. Lets 秒译 tell "copied inside
/// this terminal" (safe to delete the original) from "copied somewhere else".
internal sealed class ClipboardTracker
{
    private uint _sequence;
    private uint _copierPid;

    public void OnClipboardChanged()
    {
        var sequence = GetClipboardSequenceNumber();
        if (ClipboardOps.IsOwnWrite(sequence)) return;
        _sequence = sequence;
        _copierPid = ProcessIdOf(GetForegroundWindow());
    }

    public bool WasCopiedInside(uint pid) => pid != 0 && _copierPid == pid && _sequence == GetClipboardSequenceNumber();
}

/// Voice key "右 Ctrl": the right Ctrl key on its own (Windows twin of the macOS right ⌥).
/// Held alone past 0.18 s = push-to-talk (Pressed, then Released); a quick tap = hands-free (Tapped);
/// pressed together with another key it was a shortcut, and nothing starts (or Spoiled).
internal sealed class VoiceKeyHook : IDisposable
{
    private readonly LowLevelKeyboardProc _proc;
    private readonly Dispatcher _dispatcher;
    private readonly DispatcherTimer _holdTimer;
    private IntPtr _hook;
    private bool _down, _spoiled, _fired;

    public event Action? Pressed, Released, Tapped, Spoiled;

    public VoiceKeyHook(Dispatcher dispatcher)
    {
        _dispatcher = dispatcher;
        _proc = HookProc;
        _holdTimer = new DispatcherTimer(TimeSpan.FromMilliseconds(180), DispatcherPriority.Input, (_, _) =>
        {
            _holdTimer!.Stop();
            if (!_down || _spoiled) return;
            _fired = true;
            Pressed?.Invoke();
        }, dispatcher);
        _holdTimer.Stop();
    }

    public bool Enabled
    {
        get => _hook != IntPtr.Zero;
        set
        {
            if (value == Enabled) return;
            if (value) _hook = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(null), 0);
            else
            {
                UnhookWindowsHookEx(_hook);
                _hook = IntPtr.Zero;
            }
            Reset();
        }
    }

    private IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            var info = Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(lParam);
            // Our own SendInput keys (Backspace, Ctrl+V) must never look like the voice key.
            if ((info.flags & LLKHF_INJECTED) == 0)
            {
                var msg = wParam.ToInt32();
                var isDown = msg is WM_KEYDOWN or WM_SYSKEYDOWN;
                var vk = info.vkCode;
                _dispatcher.BeginInvoke(() => Handle(vk, isDown));
            }
        }
        return CallNextHookEx(_hook, nCode, wParam, lParam);
    }

    private void Handle(uint vk, bool isDown)
    {
        if (vk == VK_RCONTROL)
        {
            if (isDown)
            {
                if (_down) return; // auto-repeat
                Reset();
                _down = true;
                if (IsKeyDown(VK_LCONTROL) || IsKeyDown(VK_SHIFT) || IsKeyDown(VK_MENU) || IsKeyDown(VK_LWIN) || IsKeyDown(VK_RWIN))
                {
                    _spoiled = true;
                    return;
                }
                _holdTimer.Start();
            }
            else if (_down)
            {
                var fired = _fired;
                var spoiled = _spoiled;
                Reset();
                if (spoiled) return;
                if (fired) Released?.Invoke();
                else Tapped?.Invoke();
            }
        }
        else if (_down && isDown && !_spoiled)
        {
            _spoiled = true;
            _holdTimer.Stop();
            if (_fired) Spoiled?.Invoke();
        }
    }

    private void Reset()
    {
        _holdTimer.Stop();
        _down = _spoiled = _fired = false;
    }

    public void Dispose() => Enabled = false;
}
