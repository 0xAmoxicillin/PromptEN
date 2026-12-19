using System.Text;

namespace PromptEN.Core;

/// Pure helpers for the in-app updater (version ordering, release asset naming, SHA256SUMS parsing),
/// shared by the Windows updater and unit tests.
public static class UpdateLogic
{
    public static string NormalizeVersion(string version)
    {
        var s = version.Trim();
        while (s.Length > 0 && (s[0] == 'v' || s[0] == 'V')) s = s[1..];
        return s;
    }

    public static int CompareVersions(string a, string b)
    {
        var pa = Numbers(a);
        var pb = Numbers(b);
        var n = Math.Max(pa.Count, pb.Count);
        for (var i = 0; i < n; i++)
        {
            var x = i < pa.Count ? pa[i] : 0;
            var y = i < pb.Count ? pb[i] : 0;
            if (x != y) return x < y ? -1 : 1;
        }
        return 0;
    }

    public static bool IsNewer(string current, string latest) => CompareVersions(latest, current) > 0;

    public static string AssetNameFor(string version, string arch) =>
        $"PromptEN-{NormalizeVersion(version)}-Windows-{arch}.zip";

    public static string? ChecksumFor(string sumsText, string fileName)
    {
        foreach (var raw in sumsText.Split('\n'))
        {
            var line = raw.Trim();
            if (line.Length == 0) continue;
            var parts = line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2) continue;
            var name = parts[1];
            if (name.StartsWith('*')) name = name[1..];
            if (string.Equals(name, fileName, StringComparison.Ordinal)) return parts[0];
        }
        return null;
    }

    private static List<long> Numbers(string s)
    {
        var list = new List<long>();
        long cur = 0;
        var inNumber = false;
        foreach (var c in s)
        {
            if (char.IsDigit(c))
            {
                inNumber = true;
                cur = cur * 10 + (c - '0');
            }
            else if (inNumber)
            {
                list.Add(cur);
                cur = 0;
                inNumber = false;
            }
        }
        if (inNumber) list.Add(cur);
        return list;
    }
}
