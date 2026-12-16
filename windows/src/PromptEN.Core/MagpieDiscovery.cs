using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text.Json;

namespace PromptEN.Core;

public sealed record MagpieEndpointInfo(string? LanIp, int Port, string ApiKey, bool IsGatewayDetected)
{
    public string DynamicBaseUrl => $"http://{LanIp ?? "127.0.0.1"}:{Port}/v1";
    public string LoopbackFallbackBaseUrl => $"http://127.0.0.1:{Port}/v1";
}

/// Finds the local Magpie gateway the same way the macOS app does: ~/.config/magpie/gateway.json
/// for the port, caller-keys.json for the key, and this machine's LAN address.
public static class MagpieDiscovery
{
    public const int DefaultPort = 3425;
    public const string DefaultModel = "auto/hy4flash-free";

    /// Overridable so tests never read the real configuration.
    public static string ConfigDirectory { get; set; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "magpie");

    private static readonly object Gate = new();
    private static (DateTime At, MagpieEndpointInfo Info)? _cached;

    private static readonly string[] VirtualAdapterMarkers =
    [
        "virtual", "vmware", "hyper-v", "vethernet", "virtualbox", "wireguard", "tailscale", "zerotier",
        "loopback", "bluetooth", "docker", "wsl", "wintun", "tap-windows", "clash", "meta tunnel"
    ];

    /// Cheap to call often: the file reads and the adapter scan are cached for three seconds.
    public static MagpieEndpointInfo Resolve()
    {
        lock (Gate)
        {
            if (_cached is { } c && DateTime.UtcNow - c.At < TimeSpan.FromSeconds(3)) return c.Info;
        }
        var (port, found) = ReadGatewayPort(ConfigDirectory);
        var info = new MagpieEndpointInfo(CurrentPrimaryLanIPv4(), port, ReadCallerSecret(ConfigDirectory) ?? "magpie", found);
        lock (Gate) _cached = (DateTime.UtcNow, info);
        return info;
    }

    public static void InvalidateCache()
    {
        lock (Gate) _cached = null;
    }

    internal static (int Port, bool Found) ReadGatewayPort(string dir)
    {
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(Path.Combine(dir, "gateway.json")));
            if (doc.RootElement.ValueKind != JsonValueKind.Object
                || !doc.RootElement.TryGetProperty("addr", out var addr)
                || addr.ValueKind != JsonValueKind.String)
            {
                return (DefaultPort, false);
            }
            var s = addr.GetString()!;
            var colon = s.LastIndexOf(':');
            if (colon >= 0 && int.TryParse(s[(colon + 1)..], out var port) && port is > 0 and <= 65535) return (port, true);
            return (DefaultPort, true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException)
        {
            return (DefaultPort, false);
        }
    }

    internal static string? ReadCallerSecret(string dir)
    {
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(Path.Combine(dir, "caller-keys.json")));
            if (doc.RootElement.ValueKind != JsonValueKind.Array) return null;
            var entries = doc.RootElement.EnumerateArray().Where(e => e.ValueKind == JsonValueKind.Object).ToList();
            static string? SecretOf(JsonElement e) =>
                e.TryGetProperty("secret", out var s) && s.ValueKind == JsonValueKind.String ? s.GetString() : null;
            var lanEntry = entries.FirstOrDefault(e => e.TryGetProperty("lan", out var lan) && lan.ValueKind == JsonValueKind.True);
            if (lanEntry.ValueKind == JsonValueKind.Object && SecretOf(lanEntry) is { Length: > 0 } lanSecret) return lanSecret;
            if (entries.Count > 0 && SecretOf(entries[0]) is { Length: > 0 } firstSecret) return firstSecret;
            return null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException)
        {
            return null;
        }
    }

    /// The address other machines on the LAN reach this one at: an up, physical adapter, preferring
    /// the one with a default gateway. Skips VPN / TUN / virtual-machine adapters and link-local ranges.
    public static string? CurrentPrimaryLanIPv4()
    {
        try
        {
            string? withGateway = null, fallback = null;
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up) continue;
                if (nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel or NetworkInterfaceType.Ppp) continue;
                var label = (nic.Name + " " + nic.Description).ToLowerInvariant();
                if (VirtualAdapterMarkers.Any(label.Contains)) continue;
                var props = nic.GetIPProperties();
                var hasGateway = props.GatewayAddresses.Any(g =>
                    g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any));
                foreach (var unicast in props.UnicastAddresses)
                {
                    if (unicast.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    var ip = unicast.Address.ToString();
                    if (ip.StartsWith("127.") || ip.StartsWith("169.254.") || ip.StartsWith("198.18.") || ip.StartsWith("198.19.")) continue;
                    if (hasGateway) withGateway ??= ip; else fallback ??= ip;
                }
            }
            return withGateway ?? fallback;
        }
        catch (NetworkInformationException)
        {
            return null;
        }
    }
}
