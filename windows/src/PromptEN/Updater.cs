using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using System.Windows.Threading;
using PromptEN.Core;

namespace PromptEN.App;

/// In-app updater for the single-file Windows build: reads the latest GitHub Release, downloads the
/// matching Windows zip, verifies it against SHA256SUMS.txt, extracts PromptEN.exe and swaps it in with
/// a tiny PowerShell helper after this process exits, then relaunches.
public sealed class Updater
{
    public const string RepoOwner = "0xAmoxicillin";
    public const string RepoName = "PromptEN";
    public const string ReleasesUrl = "https://github.com/0xAmoxicillin/PromptEN/releases/latest";

    private static readonly HttpClient Http = CreateHttp();
    private readonly Dispatcher _dispatcher;
    private string _status = "";
    private bool _busy, _error, _checking, _autoPrompted;
    private string? _readyVersion, _newExePath;

    public event Action? Changed;

    public string CurrentVersion => Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.4.0";
    public string Status => _status;
    public bool StatusIsError => _error;
    public bool IsBusy => _busy;
    public bool CanInstall => _readyVersion is not null && !_busy;
    public string? ReadyVersion => _readyVersion;
    public string ButtonText => CanInstall ? $"重启并更新到 v{_readyVersion}" : _busy ? "检查中…" : "检查更新";

    private static HttpClient CreateHttp()
    {
        var c = new HttpClient { Timeout = TimeSpan.FromSeconds(60) };
        var version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.4.0";
        c.DefaultRequestHeaders.UserAgent.ParseAdd($"PromptEN-Updater/{version}");
        c.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
        return c;
    }

    public Updater(Dispatcher dispatcher) => _dispatcher = dispatcher;

    private void Publish(Action mutate)
    {
        if (_dispatcher.CheckAccess())
        {
            mutate();
            Changed?.Invoke();
        }
        else
        {
            _dispatcher.BeginInvoke(() =>
            {
                mutate();
                Changed?.Invoke();
            });
        }
    }

    /// Runs once per launch, ~3 s after startup, when the setting is enabled.
    public void AutoCheckIfNeeded(AppSettings settings)
    {
        if (!settings.AutoCheckUpdates || _autoPrompted) return;
        var timer = new DispatcherTimer(DispatcherPriority.Background, _dispatcher) { Interval = TimeSpan.FromSeconds(3) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            _ = CheckAsync(manual: false);
        };
        timer.Start();
    }

    public async Task CheckAsync(bool manual)
    {
        if (_checking || _busy) return;
        _checking = true;
        Publish(() =>
        {
            _busy = true;
            _error = false;
            _status = "正在检查更新…";
        });
        try
        {
            using var doc = JsonDocument.Parse(await Http.GetStringAsync(
                $"https://api.github.com/repos/{RepoOwner}/{RepoName}/releases/latest"));
            var root = doc.RootElement;
            var tag = UpdateLogic.NormalizeVersion(root.GetProperty("tag_name").GetString() ?? "");
            if (!UpdateLogic.IsNewer(CurrentVersion, tag))
            {
                Publish(() =>
                {
                    _busy = false;
                    _error = false;
                    _readyVersion = null;
                    _newExePath = null;
                    _status = $"已是最新版本 v{CurrentVersion}";
                });
                return;
            }

            var arch = RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? "arm64" : "x64";
            string? assetName = null, assetUrl = null, sumsUrl = null;
            if (root.TryGetProperty("assets", out var assets) && assets.ValueKind == JsonValueKind.Array)
            {
                foreach (var a in assets.EnumerateArray())
                {
                    var name = a.GetProperty("name").GetString() ?? "";
                    var url = a.GetProperty("browser_download_url").GetString() ?? "";
                    if (name == "SHA256SUMS.txt") sumsUrl = url;
                    if (name.StartsWith("PromptEN-", StringComparison.OrdinalIgnoreCase)
                        && name.EndsWith($"-Windows-{arch}.zip", StringComparison.OrdinalIgnoreCase))
                    {
                        assetName = name;
                        assetUrl = url;
                    }
                }
            }
            if (string.IsNullOrEmpty(assetName) || string.IsNullOrEmpty(assetUrl))
                throw new InvalidOperationException($"发布里没有找到 Windows {arch} 安装包");
            if (string.IsNullOrEmpty(sumsUrl))
                throw new InvalidOperationException("发布缺少 SHA256SUMS.txt");

            var sumsText = await Http.GetStringAsync(sumsUrl);
            var expected = UpdateLogic.ChecksumFor(sumsText, assetName!)
                           ?? throw new InvalidOperationException("SHA256SUMS.txt 中没有 " + assetName);

            var dir = Path.Combine(Path.GetTempPath(), "PromptEN-Update-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var zipPath = Path.Combine(dir, assetName!);
            Publish(() => _status = $"正在下载 v{tag}… 0%");
            using (var resp = await Http.GetAsync(assetUrl, HttpCompletionOption.ResponseHeadersRead))
            {
                resp.EnsureSuccessStatusCode();
                var total = resp.Content.Headers.ContentLength ?? 0;
                await using var input = await resp.Content.ReadAsStreamAsync();
                await using var file = File.Create(zipPath);
                var buffer = new byte[81920];
                long readTotal = 0;
                var lastPct = -1;
                int n;
                while ((n = await input.ReadAsync(buffer)) > 0)
                {
                    await file.WriteAsync(buffer.AsMemory(0, n));
                    readTotal += n;
                    if (total <= 0) continue;
                    var pct = (int)(readTotal * 100 / total);
                    if (pct < lastPct + 5) continue;
                    lastPct = pct;
                    Publish(() => _status = $"正在下载 v{tag}… {pct}%");
                }
            }

            var actual = await Task.Run(() => Sha256Hex(zipPath));
            if (!string.Equals(actual, expected, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("SHA-256 校验失败，已取消更新");

            Publish(() => _status = $"正在准备 v{tag}…");
            var exePath = Path.Combine(dir, "PromptEN.exe");
            await Task.Run(() =>
            {
                using var zip = ZipFile.OpenRead(zipPath);
                var entry = zip.Entries.FirstOrDefault(e => string.Equals(e.Name, "PromptEN.exe", StringComparison.OrdinalIgnoreCase))
                            ?? throw new InvalidOperationException("更新包里没有 PromptEN.exe");
                entry.ExtractToFile(exePath, overwrite: true);
            });

            Publish(() =>
            {
                _busy = false;
                _error = false;
                _readyVersion = tag;
                _newExePath = exePath;
                _status = $"已下载 v{tag} 并通过 SHA-256 校验，重启即可完成更新";
            });
            if (!manual && !_autoPrompted)
            {
                _autoPrompted = true;
                var prompt = MessageBox.Show(
                    $"发现新版本 v{tag}，已下载并通过 SHA-256 校验。\n\n是否立即重启并完成更新？",
                    "PromptEN 更新", MessageBoxButton.YesNo, MessageBoxImage.Information);
                if (prompt == MessageBoxResult.Yes) InstallAndRestart();
            }
        }
        catch (Exception ex)
        {
            Publish(() =>
            {
                _busy = false;
                _error = true;
                _status = manual ? $"检查更新失败：{ex.Message}" : "";
            });
        }
        finally
        {
            _checking = false;
        }
    }

    public void InstallAndRestart()
    {
        if (_busy) return;
        var newExe = _newExePath;
        var version = _readyVersion;
        if (newExe is null || version is null || !File.Exists(newExe)) return;

        var exe = Environment.ProcessPath;
        if (string.IsNullOrEmpty(exe) || !exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
        {
            Publish(() =>
            {
                _error = true;
                _status = "无法确定当前 PromptEN.exe 路径，请手动下载新版本";
            });
            return;
        }
        var exeDir = Path.GetDirectoryName(exe)!;
        try
        {
            var probe = Path.Combine(exeDir, ".prompten-update-test-" + Guid.NewGuid().ToString("N"));
            File.WriteAllText(probe, "x");
            File.Delete(probe);
        }
        catch (Exception)
        {
            Publish(() =>
            {
                _error = true;
                _status = $"没有写入 {exeDir} 的权限，请把 PromptEN.exe 移到可写目录或手动下载新版本";
            });
            return;
        }

        Publish(() =>
        {
            _busy = true;
            _error = false;
            _status = $"正在重启并更新到 v{version}…";
        });
        try
        {
            var dir = Path.GetDirectoryName(newExe)!;
            var script = Path.Combine(dir, "apply-update.ps1");
            File.WriteAllText(script, """
$ErrorActionPreference = 'SilentlyContinue'
$procId = [int]$args[0]
$exe = $args[1]
$new = $args[2]
$dir = Split-Path -Parent $new
try { Wait-Process -Id $procId -Timeout 30 -ErrorAction SilentlyContinue } catch {}
for ($i = 0; $i -lt 60; $i++) {
    try { Copy-Item -LiteralPath $new -Destination $exe -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 250 }
}
Start-Process -FilePath $exe
Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
""");
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
            };
            psi.ArgumentList.Add("-NoProfile");
            psi.ArgumentList.Add("-ExecutionPolicy");
            psi.ArgumentList.Add("Bypass");
            psi.ArgumentList.Add("-WindowStyle");
            psi.ArgumentList.Add("Hidden");
            psi.ArgumentList.Add("-File");
            psi.ArgumentList.Add(script);
            psi.ArgumentList.Add(Environment.ProcessId.ToString());
            psi.ArgumentList.Add(exe);
            psi.ArgumentList.Add(newExe);
            Process.Start(psi);
            _dispatcher.BeginInvoke(() => Application.Current?.Shutdown());
        }
        catch (Exception ex)
        {
            Publish(() =>
            {
                _busy = false;
                _error = true;
                _status = "启动更新脚本失败：" + ex.Message;
            });
        }
    }

    private static string Sha256Hex(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(stream)).ToLowerInvariant();
    }
}
