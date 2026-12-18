using System.Globalization;
using System.Security.Cryptography;
using System.Text.Json;
using Tiny11Builder.Core;

namespace Feather11.Cli;

internal static class FeatherCli
{
    public static async Task<int> RunAsync(string[] args, CancellationToken token)
    {
        try
        {
            if (args.Length == 0 || args[0] is "help" or "-h" or "--help")
            {
                PrintHelp();
                return 0;
            }
            var command = args[0].ToLowerInvariant();
            var options = CommandOptions.Parse(args[1..]);
            return command switch
            {
                "download" => await DownloadAsync(options, token),
                "inspect" => await InspectAsync(options, token),
                "build" => await BuildAsync(options, token),
                "verify" => await VerifyAsync(options, token),
                "tools" => await ToolsAsync(options, token),
                _ => throw new UsageException($"Unknown command: {command}")
            };
        }
        catch (UsageException error)
        {
            Console.Error.WriteLine(error.Message);
            PrintHelp();
            return 2;
        }
        catch (OperationCanceledException)
        {
            Console.Error.WriteLine("Cancelled.");
            return 130;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }

    private static async Task<int> DownloadAsync(CommandOptions options, CancellationToken token)
    {
        var media = options.Get("url") is { Length: > 0 } url
            ? new OfficialMedia(OfficialImageDownloader.ValidateUrl(url),
                options.Get("filename") ?? Uri.UnescapeDataString(Path.GetFileName(new Uri(url).AbsolutePath)),
                "Microsoft Windows image", "provided", options.Get("arch") ?? "x64",
                OfficialImageDownloader.ValidateHash(options.Get("sha256")))
            : await ResolveMediaAsync(options.Get("arch") ?? "x64", token);
        Console.WriteLine(JsonSerializer.Serialize(new
        {
            media.Description, media.Language, media.Architecture, SourceHost = media.Url.Host, media.Sha256, media.FileName
        }, JsonDefaults.Options));
        if (options.Has("resolve-only")) return 0;
        var result = await DownloadMediaAsync(media, options.Get("directory") ?? Path.GetFullPath("."), token);
        Console.WriteLine(JsonSerializer.Serialize(result, JsonDefaults.Options));
        return 0;
    }

    private static async Task<int> InspectAsync(CommandOptions options, CancellationToken token)
    {
        var source = options.Require("source");
        var dism = options.Get("dism") ?? ToolLocator.FindDism(message => Console.Error.WriteLine(message));
        var images = await CreateEngine().InspectAsync(source, dism, token);
        if (options.Has("json"))
        {
            Console.WriteLine(JsonSerializer.Serialize(images, JsonDefaults.Options));
            return 0;
        }
        foreach (var image in images)
            Console.WriteLine($"{image.Index}\t{image.Edition}\t{image.Architecture}\t" +
                $"{image.Version.Build}.{image.Version.Revision}\t{image.Name}\t{image.Size}");
        return 0;
    }

    private static async Task<int> BuildAsync(CommandOptions options, CancellationToken token)
    {
        var recipe = ApplyOverrides(BuildRecipe.Read(options.Require("recipe")), options);
        if (string.IsNullOrEmpty(recipe.WorkspacePath)) throw new UsageException("--workspace is required.");
        if (string.IsNullOrEmpty(recipe.OutputPath)) throw new UsageException("--output is required.");
        if (options.Has("auto-source") && string.IsNullOrEmpty(recipe.SourcePath))
        {
            var workspace = Path.GetFullPath(recipe.WorkspacePath);
            var parent = Path.GetDirectoryName(workspace.TrimEnd(Path.DirectorySeparatorChar)) ?? workspace;
            var media = await ResolveMediaAsync(options.Get("arch") ?? "x64", token);
            var download = await DownloadMediaAsync(media, options.Get("source-directory") ?? Path.Combine(parent, "source"), token);
            recipe = recipe with { SourcePath = download.Path };
        }
        if (string.IsNullOrEmpty(recipe.SourcePath))
            throw new UsageException("--source (or a SourcePath in the recipe) is required; --auto-source downloads Microsoft's current ISO.");
        recipe = recipe with
        {
            DismPath = string.IsNullOrEmpty(recipe.DismPath) ? ToolLocator.FindDism(Console.WriteLine) : recipe.DismPath,
            OscdimgPath = string.IsNullOrEmpty(recipe.OscdimgPath) ? await EnsureOscdimgAsync(options, token) : recipe.OscdimgPath
        };
        recipe.ValidateOptions();
        var result = await CreateEngine().BuildAsync(recipe, new ConsoleBuildProgress(), token);
        if (options.Get("report") is { Length: > 0 } report)
        {
            var full = Path.GetFullPath(report);
            Directory.CreateDirectory(Path.GetDirectoryName(full)!);
            File.Copy(result.ReportPath, full, overwrite: true);
        }
        Console.WriteLine(JsonSerializer.Serialize(result, JsonDefaults.Options));
        return 0;
    }

    private static async Task<int> VerifyAsync(CommandOptions options, CancellationToken token)
    {
        var iso = Path.GetFullPath(options.Require("iso"));
        if (!File.Exists(iso) && !Directory.Exists(iso)) throw new FileNotFoundException("ISO or extracted media not found.", iso);
        var dism = options.Get("dism") ?? ToolLocator.FindDism(message => Console.Error.WriteLine(message));
        using var media = new MediaSourceFactory().Open(iso);
        var install = FindInstallImage(media.RootPath);
        var images = await new DismClient(dism, new ProcessRunner()).GetImagesAsync(install, token);
        var bootFiles = new[] { @"boot\etfsboot.com", @"efi\microsoft\boot\efisys.bin", "bootmgr", @"sources\boot.wim" };
        var missing = bootFiles.Where(file => !File.Exists(Path.Combine(media.RootPath, file))).ToArray();
        string hash;
        if (File.Exists(iso))
        {
            await using var stream = File.OpenRead(iso);
            hash = Convert.ToHexString(await SHA256.HashDataAsync(stream, token));
        }
        else hash = "";
        var report = new
        {
            Iso = iso,
            Bytes = File.Exists(iso) ? new FileInfo(iso).Length : 0,
            Sha256 = hash,
            Images = images.Select(image => new { image.Index, image.Edition, image.Architecture, image.Version, image.Size }).ToArray(),
            BootFiles = bootFiles.ToDictionary(file => file, file => !missing.Contains(file)),
            MissingBootFiles = missing
        };
        Console.WriteLine(JsonSerializer.Serialize(report, JsonDefaults.Options));
        return missing.Length == 0 && images.Count > 0 ? 0 : 1;
    }

    private static async Task<int> ToolsAsync(CommandOptions options, CancellationToken token)
    {
        var directory = options.Get("directory") ?? Path.Combine(Path.GetFullPath("."), "tools");
        using var client = OfficialImageDownloader.CreateClient();
        var path = await new OscdimgAcquirer(client).EnsureAsync(directory, new ConsoleTextProgress(), token);
        Console.WriteLine(path);
        return 0;
    }

    private static BuildRecipe ApplyOverrides(BuildRecipe recipe, CommandOptions options) => recipe with
    {
        SourcePath = options.Get("source") ?? recipe.SourcePath,
        WorkspacePath = options.Get("workspace") ?? recipe.WorkspacePath,
        OutputPath = options.Get("output") ?? recipe.OutputPath,
        DismPath = options.Get("dism") ?? recipe.DismPath,
        OscdimgPath = options.Get("oscdimg") ?? recipe.OscdimgPath,
        ImageIndex = options.GetInt("index") ?? recipe.ImageIndex,
        TurboMode = options.Has("turbo") || recipe.TurboMode,
        KeepWorkingFiles = options.Has("keep-working") || recipe.KeepWorkingFiles
    };

    private static async Task<OfficialMedia> ResolveMediaAsync(string architecture, CancellationToken token)
    {
        using var client = LatestWindowsMedia.CreateClient();
        return await new LatestWindowsMedia(client).ResolveAsync(architecture, CultureInfo.GetCultureInfo("en-US"),
            new ConsoleTextProgress(), token);
    }

    private static async Task<DownloadResult> DownloadMediaAsync(OfficialMedia media, string directory, CancellationToken token)
    {
        Directory.CreateDirectory(directory);
        using var client = OfficialImageDownloader.CreateClient();
        return await new OfficialImageDownloader(client).DownloadAsync(media.Url.AbsoluteUri,
            Path.Combine(directory, SafeFileName(media.FileName)), media.Sha256, new ConsoleDownloadProgress(), token,
            new ConsoleTextProgress());
    }

    private static string SafeFileName(string name)
    {
        if (string.IsNullOrWhiteSpace(name) || name is "." or ".." ||
            Path.GetFileName(name) != name || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
            name.EndsWith('.') || name.EndsWith(' '))
            throw new UsageException($"Unsafe ISO filename: {name}");
        return name;
    }

    private static async Task<string> EnsureOscdimgAsync(CommandOptions options, CancellationToken token)
    {
        var directory = options.Get("tools") ?? Path.Combine(Path.GetTempPath(), "feather-tools");
        using var client = OfficialImageDownloader.CreateClient();
        return await new OscdimgAcquirer(client).EnsureAsync(directory, new ConsoleTextProgress(), token);
    }

    private static string FindInstallImage(string root)
    {
        foreach (var name in new[] { "install.wim", "install.esd" })
        {
            var path = Path.Combine(root, "sources", name);
            if (File.Exists(path)) return path;
        }
        throw new FileNotFoundException("The media has no sources\\install.wim or sources\\install.esd.");
    }

    private static BuildEngine CreateEngine() =>
        new(new ProcessRunner(), new MediaSourceFactory(), new OfflineRegistry(), new ImageOperations(), new BuildHost());

    private static void PrintHelp() => Console.WriteLine("""
        feather11 - headless Feather11 image builder

        Commands:
          download   [--arch x64|arm64] [--directory DIR] [--resolve-only]
                     [--url MICROSOFT_ISO_URL] [--sha256 HEX] [--filename NAME]
          inspect    --source ISO|DIR [--json] [--dism PATH]
          build      --recipe FILE [--source ISO] [--auto-source] [--source-directory DIR]
                     [--index N] [--workspace DIR] [--output ISO] [--dism PATH] [--oscdimg PATH]
                     [--tools DIR] [--report FILE] [--turbo] [--keep-working]
          verify     --iso ISO|DIR [--dism PATH]
          tools      [--directory DIR]

        Source media must come from Microsoft. No activation or licensing changes are made.
        """);
}
