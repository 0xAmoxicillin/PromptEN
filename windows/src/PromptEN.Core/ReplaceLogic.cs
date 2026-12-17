using System.Globalization;

namespace PromptEN.Core;

/// How 秒译 hands the translation back, decided per app (see the macOS `ReplacePlan`).
public enum ReplacePlan
{
    /// Terminal input (Claude Code, Codex …): Backspace × n, then paste.
    DeleteThenPaste,
    /// An editable field still selects the original: paste over it.
    PasteOverSelection,
    /// No idea where the original is, but the user is typing here: insert only.
    PasteAtCaret,
    /// Leave the translation on the clipboard (the 1.0 behaviour).
    CopyOnly,
}

public static class ReplaceLogic
{
    /// Process names (without .exe) whose window is a terminal.
    public static readonly HashSet<string> TerminalProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "WindowsTerminal", "OpenConsole", "conhost", "cmd", "powershell", "pwsh", "wt", "wsl", "mintty",
        "alacritty", "wezterm-gui", "Tabby", "Hyper", "ConEmu", "ConEmu64", "warp", "kitty", "Termius", "MobaXterm",
    };

    /// Editors with a built-in terminal, where Claude Code / Codex often run.
    public static readonly HashSet<string> CodeEditorProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "Code", "Code - Insiders", "Cursor", "Windsurf", "VSCodium", "Zed", "Trae", "Trae CN", "Kiro",
        "Qoder", "Antigravity", "Antigravity IDE", "CodeBuddy", "CodeBuddy CN",
    };

    public static bool IsTerminal(string? processName) => processName is not null && TerminalProcesses.Contains(processName);

    public static bool IsCodeEditor(string? processName) => processName is not null && CodeEditorProcesses.Contains(processName);

    /// Every VS Code fork (Cursor, Trae, Kiro, Qoder, Antigravity, CodeBuddy …) keeps the workbench here
    /// next to its executable, so forks missing from the list above are still recognised as editors.
    public static bool IsCodeEditor(string? processName, string? processPath)
    {
        if (IsCodeEditor(processName)) return true;
        if (string.IsNullOrEmpty(processPath)) return false;
        try
        {
            var dir = Path.GetDirectoryName(processPath);
            return !string.IsNullOrEmpty(dir) && Directory.Exists(Path.Combine(dir!, "resources", "app", "out", "vs", "workbench"));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
        {
            return false;
        }
    }

    /// Characters to erase in a terminal input (grapheme clusters, like Backspace counts them).
    /// Over-counting box padding or soft-wrap breaks is harmless: extra Backspaces at the start of an
    /// input do nothing.
    public static int DeleteCount(string original) => new StringInfo(original.Trim()).LengthInTextElements;

    /// Strips what a terminal selection drags along from a TUI input box: box-drawing borders,
    /// the prompt marker (Claude Code `>`, Codex `›`, `❯`) and pad spaces.
    public static string CleanTerminalSelection(string raw)
    {
        var kept = new List<string>();
        foreach (var line in raw.Replace("\r\n", "\n").Split('\n'))
        {
            var hadBorder = false;
            var chars = new System.Text.StringBuilder(line.Length);
            foreach (var c in line)
            {
                if (c is >= '─' and <= '╿') hadBorder = true;
                else chars.Append(c);
            }
            var cleaned = chars.ToString().Trim(' ', '\t', ' ', '　');
            if (cleaned.Length == 0 && hadBorder) continue;
            kept.Add(cleaned);
        }
        if (kept.Count > 0)
        {
            foreach (var marker in new[] { "> ", "❯ ", "› " })
            {
                if (kept[0].StartsWith(marker, StringComparison.Ordinal))
                {
                    kept[0] = kept[0][marker.Length..];
                    break;
                }
            }
        }
        return string.Join("\n", kept).Trim();
    }

    public static string Normalized(string s) => s.Replace("\r\n", "\n").Trim();

    /// Copied text already in the target language is not an original being translated (an English
    /// reply copied from the terminal, say): never delete anything for it.
    public static bool IsAlreadyInTarget(string original, ResolvedLanguagePair pair) =>
        LanguageDetector.Detect(original) == pair.Target;
}
