using System.Text.Json;

namespace PromptEN.Core;

public sealed record TranslationHistoryItem(
    Guid Id, string SourceText, string ResultText, string DirectionBadge, string Mode, string Agent, DateTime Timestamp)
{
    public static TranslationHistoryItem Create(string source, string result, ResolvedLanguagePair pair, TranslationMode mode, TargetAgent agent) =>
        new(Guid.NewGuid(), source, result, pair.Badge, mode.ShortTitle(pair), agent.Title(), DateTime.Now);
}

/// The 15 most recent translations, like the macOS history tab.
public sealed class HistoryStore
{
    public const int Capacity = 15;
    private readonly string? _path;
    private readonly List<TranslationHistoryItem> _items = [];

    public IReadOnlyList<TranslationHistoryItem> Items => _items;
    public event Action? Changed;

    public HistoryStore(string? path = null)
    {
        _path = path;
        if (path is null || !File.Exists(path)) return;
        try
        {
            _items.AddRange(JsonSerializer.Deserialize<List<TranslationHistoryItem>>(File.ReadAllText(path)) ?? []);
        }
        catch (JsonException) { }
        catch (IOException) { }
    }

    public static string DefaultPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PromptEN", "history.json");

    public void Add(TranslationHistoryItem item)
    {
        _items.Insert(0, item);
        if (_items.Count > Capacity) _items.RemoveRange(Capacity, _items.Count - Capacity);
        Persist();
        Changed?.Invoke();
    }

    public void Clear()
    {
        _items.Clear();
        Persist();
        Changed?.Invoke();
    }

    public void Remove(Guid id)
    {
        if (_items.RemoveAll(item => item.Id == id) == 0) return;
        Persist();
        Changed?.Invoke();
    }

    private void Persist()
    {
        if (_path is null) return;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
            File.WriteAllText(_path, JsonSerializer.Serialize(_items));
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
