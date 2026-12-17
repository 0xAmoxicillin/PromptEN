using System.Windows.Automation;
using System.Windows.Automation.Text;
using PromptEN.Core;

namespace PromptEN.App.Native;

/// UI Automation look at the focused control of another app (Windows twin of the macOS AX probe):
/// is the original still selected, can it be found and selected, is it a terminal inside an editor?
internal static class UiaProbe
{
    public static async Task<ReplacePlan> PlanAsync(string original, string? processName, bool copiedInside, bool isEditor = false)
    {
        var deleteThenPaste = copiedInside ? ReplacePlan.DeleteThenPaste : ReplacePlan.PasteAtCaret;
        if (ReplaceLogic.IsTerminal(processName)) return deleteThenPaste;
        var target = ReplaceLogic.Normalized(original);
        if (target.Length == 0) return ReplacePlan.CopyOnly;
        try
        {
            // UIA crosses into the other process: keep it off the UI thread and bounded in time.
            var probe = Task.Run(() => Probe(target, isEditor, deleteThenPaste, copiedInside));
            return await probe.WaitAsync(TimeSpan.FromMilliseconds(900));
        }
        catch (Exception e) when (e is TimeoutException or ElementNotAvailableException or InvalidOperationException
                                     or System.Runtime.InteropServices.COMException)
        {
            return ReplacePlan.CopyOnly;
        }
    }

    private static ReplacePlan Probe(string target, bool isEditor, ReplacePlan terminalPlan, bool copiedInside)
    {
        // When UIA cannot read the focused control, fall back to a plain paste: the user has just copied
        // inside this app, so the original is normally still selected and Ctrl+V replaces it. Nothing is
        // ever deleted in this case, and a readable control that does not hold the original stays CopyOnly.
        var blind = copiedInside ? ReplacePlan.PasteAtCaret : ReplacePlan.CopyOnly;
        var element = AutomationElement.FocusedElement;
        if (element is null) return blind;
        if (isEditor && LooksLikeTerminal(element)) return terminalPlan;
        if (!element.TryGetCurrentPattern(TextPattern.Pattern, out var pattern) || pattern is not TextPattern text)
        {
            return blind;
        }
        if (Normalize(text.GetSelection()) == target) return ReplacePlan.PasteOverSelection;
        var found = text.DocumentRange.FindText(target, true, false);
        if (found is null) return ReplacePlan.CopyOnly;
        found.Select();
        return Normalize(text.GetSelection()) == target ? ReplacePlan.PasteOverSelection : ReplacePlan.CopyOnly;
    }

    private static string Normalize(TextPatternRange[] ranges) =>
        ReplaceLogic.Normalized(string.Concat(ranges.Select(r => r.GetText(-1))));

    /// xterm.js in VS Code / Cursor names its input "Terminal 1, pwsh …".
    private static bool LooksLikeTerminal(AutomationElement element)
    {
        var current = element.Current;
        var hay = $"{current.Name} {current.ClassName} {current.AutomationId} {current.HelpText}".ToLowerInvariant();
        return hay.Contains("terminal") || hay.Contains("终端") || hay.Contains("xterm");
    }
}
