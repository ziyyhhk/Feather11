using System.Globalization;
using Tiny11Builder.Core;

namespace Feather11.Cli;

internal sealed class UsageException(string message) : Exception(message);

internal sealed class CommandOptions
{
    private static readonly HashSet<string> Flags = new(StringComparer.OrdinalIgnoreCase)
    {
        "resolve-only", "json", "turbo", "keep-working", "auto-source"
    };

    private readonly Dictionary<string, string?> values = new(StringComparer.OrdinalIgnoreCase);

    public static CommandOptions Parse(string[] args)
    {
        var options = new CommandOptions();
        for (var index = 0; index < args.Length; index++)
        {
            var argument = args[index];
            if (!argument.StartsWith("--", StringComparison.Ordinal))
                throw new UsageException($"Unexpected argument: {argument}");
            var raw = argument[2..];
            if (raw.Length == 0) throw new UsageException("Empty option name.");
            string key;
            string? value;
            var equals = raw.IndexOf('=');
            if (equals > 0)
            {
                key = raw[..equals];
                value = raw[(equals + 1)..];
            }
            else
            {
                key = raw;
                value = null;
                if (index + 1 < args.Length && !args[index + 1].StartsWith("--", StringComparison.Ordinal))
                    value = args[++index];
                else if (!Flags.Contains(key))
                    throw new UsageException($"--{key} requires a value.");
            }
            options.values[key] = value;
        }
        return options;
    }

    public string? Get(string name) => values.TryGetValue(name, out var value) ? value : null;

    public bool Has(string name) => values.ContainsKey(name);

    public string Require(string name) =>
        Get(name) is { Length: > 0 } value ? value : throw new UsageException($"--{name} is required.");

    public int? GetInt(string name)
    {
        if (!values.TryGetValue(name, out var text)) return null;
        if (text is null) throw new UsageException($"--{name} requires an integer value.");
        return int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out var value)
            ? value
            : throw new UsageException($"--{name} must be an integer.");
    }
}

internal sealed class ConsoleBuildProgress : IProgress<BuildProgress>
{
    public void Report(BuildProgress value)
    {
        var percent = value.Percent is double number ? $" ({number:F0}%)" : "";
        Console.WriteLine($"[{value.Stage}] {value.Message}{percent}");
    }
}

internal sealed class ConsoleTextProgress : IProgress<string>
{
    public void Report(string value) => Console.WriteLine(value);
}

internal sealed class ConsoleDownloadProgress : IProgress<DownloadProgress>
{
    private DateTime lastReport = DateTime.MinValue;

    public void Report(DownloadProgress value)
    {
        var now = DateTime.UtcNow;
        if (value.Total is long total && value.Bytes < total && (now - lastReport).TotalSeconds < 5) return;
        lastReport = now;
        var totalText = value.Total is long length ? $" / {Mib(length)}" : "";
        var percent = value.Percent is double number ? $" ({number:F1}%)" : "";
        Console.WriteLine($"{Mib(value.Bytes)}{totalText}{percent} at {Mib(value.BytesPerSecond)}/s");
    }

    private static string Mib(double bytes) => $"{bytes / 1024 / 1024:F1} MiB";
}
