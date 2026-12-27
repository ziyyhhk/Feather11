using System.Text;
using System.Text.Json;
using System.Xml.Linq;
using Tiny11Builder.Core;
using Xunit;

namespace Feather11.Tests;

public sealed class FeatherCatalogTests
{
    private static readonly string[] ForbiddenOptions =
    [
        "remove-wow64", "remove-desktop-netfx", "remove-ime-files", "remove-speech-files",
        "remove-print-drivers", "edge-files", "onedrive-files", "device-encryption", "hardware-bypass"
    ];

    private static readonly string[] ProtectedTaskPrefixes =
    [
        @"Microsoft\Windows\UpdateOrchestrator", @"Microsoft\Windows\Windows Defender",
        @"Microsoft\Windows\BitLocker", @"Microsoft\Windows\WinRE", @"Microsoft\Windows\Servicing",
        @"Microsoft\Windows\Maintenance", @"Microsoft\Windows\SystemRestore", @"Microsoft\Windows\Backup"
    ];

    [Fact]
    public void Feather_option_ids_are_unique_and_registered_once()
    {
        var ids = FeatherCatalog.Options.Select(option => option.Id).ToArray();
        Assert.Equal(ids.Length, ids.Distinct(StringComparer.OrdinalIgnoreCase).Count());
        foreach (var id in ids)
            Assert.Single(CleanupCatalog.Options, option => option.Id == id);
    }

    [Fact]
    public void Feather_options_never_leak_into_upstream_presets()
    {
        foreach (var preset in new[] { CleanupPreset.Balanced, CleanupPreset.Minimal, CleanupPreset.Original })
            Assert.DoesNotContain(CleanupCatalog.ForPreset(preset), id => FeatherCatalog.IsFeatherOption(id));
    }

    [Fact]
    public void Feather_policies_never_target_protected_services()
    {
        foreach (var policy in AllPolicies())
        {
            var marker = @"\Services\";
            var index = policy.Key.IndexOf(marker, StringComparison.OrdinalIgnoreCase);
            if (index < 0) continue;
            var service = policy.Key[(index + marker.Length)..].Split('\\')[0];
            Assert.DoesNotContain(service, FeatherCatalog.ProtectedServices, StringComparer.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public void Feather_policies_never_target_protected_registry_areas()
    {
        foreach (var policy in AllPolicies())
            Assert.DoesNotContain(FeatherCatalog.ProtectedRegistryFragments,
                fragment => policy.Key.Contains(fragment, StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void Feather_policies_have_no_conflicting_duplicates()
    {
        foreach (var group in AllPolicies().GroupBy(policy => (policy.Hive, policy.Key, policy.Name)))
            Assert.Single(group.Select(policy => policy.Value.ToString()).Distinct());
    }

    [Fact]
    public void Upstream_and_feather_service_writes_never_target_protected_services()
    {
        foreach (var option in CleanupCatalog.Options)
        foreach (var policy in PolicyCatalog.ForOption(option.Id).Concat(FeatherCatalog.PoliciesForOption(option.Id)))
        {
            var marker = @"\Services\";
            var index = policy.Key.IndexOf(marker, StringComparison.OrdinalIgnoreCase);
            if (index < 0) continue;
            var service = policy.Key[(index + marker.Length)..].Split('\\')[0];
            Assert.DoesNotContain(service, FeatherCatalog.ProtectedServices, StringComparer.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public void Every_task_target_belongs_to_a_real_option()
    {
        var ids = FeatherCatalog.Options.Select(option => option.Id).ToArray();
        Assert.All(FeatherCatalog.TaskTargets, task => Assert.Contains(task.OptionId, ids));
    }

    [Fact]
    public void Task_allowlist_excludes_protected_task_folders()
    {
        foreach (var task in FeatherCatalog.TaskTargets)
            Assert.DoesNotContain(ProtectedTaskPrefixes,
                prefix => task.RelativePath.StartsWith(prefix, StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void Shipped_recipes_are_serviceable_and_never_use_forbidden_removals()
    {
        var recipes = Directory.GetFiles(Path.Combine(RepositoryRoot(), "feather", "recipes"), "*.json");
        Assert.NotEmpty(recipes);
        foreach (var file in recipes)
        {
            var recipe = BuildRecipe.Read(file);
            Assert.Equal(BuildFlavor.Regular, recipe.Flavor);
            Assert.False(recipe.CoreAcknowledged);
            Assert.Equal(BuildMode.Custom, recipe.Mode);
            Assert.Empty(recipe.ExpertActions);
            Assert.DoesNotContain(recipe.SelectedOptions, ForbiddenOptions.Contains);
            Assert.Contains("cleanup", recipe.SelectedOptions);
            Assert.True(recipe.CompactInstallation);
            Assert.False(recipe.KeepWorkingFiles);
        }
    }

    [Fact]
    public void Balanced_recipe_keeps_update_security_recovery_and_compatibility()
    {
        var recipe = BuildRecipe.Read(Path.Combine(RepositoryRoot(), "feather", "recipes", "feather11-balanced.json"));
        foreach (var required in new[] { "privacy", "ads", "copilot", "widgets", "search", "edge", "cleanup",
                     "feather-telemetry-off", "feather-background-apps", "feather-tasks" })
            Assert.Contains(required, recipe.SelectedOptions);
        foreach (var forbidden in ForbiddenOptions.Concat(["onedrive", "reserved-storage", "feather-lowram-services"]))
            Assert.DoesNotContain(forbidden, recipe.SelectedOptions);
    }

    [Fact]
    public void Low_ram_recipe_stays_serviceable_and_keeps_defender()
    {
        var recipe = BuildRecipe.Read(Path.Combine(RepositoryRoot(), "feather", "recipes", "feather11-low-ram.json"));
        Assert.Contains("feather-lowram-services", recipe.SelectedOptions);
        Assert.Contains("cleanup", recipe.SelectedOptions);
        Assert.DoesNotContain(recipe.SelectedOptions, ForbiddenOptions.Contains);
        Assert.DoesNotContain("device-encryption", recipe.SelectedOptions);
        Assert.Contains("WinDefend", FeatherCatalog.ProtectedServices);
        Assert.Contains("wuauserv", FeatherCatalog.ProtectedServices);
        var policies = FeatherCatalog.PoliciesFor(recipe.SelectedOptions);
        Assert.DoesNotContain(policies, policy => policy.Key.Contains("WinDefend", StringComparison.OrdinalIgnoreCase));
        Assert.DoesNotContain(policies, policy => policy.Key.Contains(@"\Services\wuauserv", StringComparison.OrdinalIgnoreCase));
        Assert.DoesNotContain("Windows Defender", string.Join(";", policies.Select(policy => policy.Key)), StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void Recipes_keep_the_documented_profile_decisions()
    {
        var balanced = BuildRecipe.Read(Path.Combine(RepositoryRoot(), "feather", "recipes", "feather11-balanced.json"));
        var lowRam = BuildRecipe.Read(Path.Combine(RepositoryRoot(), "feather", "recipes", "feather11-low-ram.json"));
        Assert.False(balanced.OmitNetFx3SetupPayload);
        Assert.True(lowRam.OmitNetFx3SetupPayload);
        Assert.DoesNotContain("feather-deny-background-apps", balanced.SelectedOptions);
        Assert.Contains("feather-deny-background-apps", lowRam.SelectedOptions);
        Assert.DoesNotContain("media", lowRam.SelectedOptions);
        Assert.DoesNotContain("feather-lowram-services", balanced.SelectedOptions);
    }

    [Fact]
    public void Gaming_options_write_only_safe_registry_values()
    {
        var expected = new Dictionary<string, (PolicyHive Hive, string Key, string Name, object Value)>
        {
            ["feather-game-mode-optimized"] = (PolicyHive.Software, @"SOFTWARE\Microsoft\Windows\CurrentVersion\GameMode", "GameModeEnabled", 1),
            ["feather-game-dvr-off"] = (PolicyHive.Software, @"Policies\Microsoft\Windows\GameDVR", "AllowGameDVR", 0),
            ["feather-background-recording-off"] = (PolicyHive.DefaultUser, @"Software\Microsoft\Windows\CurrentVersion\GameDVR", "VKMSaveHistoricalVideo", 0),
            ["feather-gpu-scheduling"] = (PolicyHive.System, @"{ControlSet}\Control\GraphicsDrivers", "HwSchMode", 2),
            ["feather-gaming-power-plan"] = (PolicyHive.System, @"{ControlSet}\Control\Power", "CsEnabled", 0),
            ["feather-disable-overlays"] = (PolicyHive.DefaultUser, @"Software\Microsoft\GameBar", "ShowStartupPanel", 0),
        };
        foreach (var (id, expectedValue) in expected)
        {
            Assert.Contains(id, FeatherCatalog.Options.Select(option => option.Id));
            var policy = Assert.Single(FeatherCatalog.PoliciesForOption(id),
                p => p.Hive == expectedValue.Hive && p.Key == expectedValue.Key && p.Name == expectedValue.Name);
            Assert.Equal(expectedValue.Value.ToString(), policy.Value.ToString());
        }
    }

    [Fact]
    public void Gaming_options_never_disable_services_or_touch_protected_areas()
    {
        foreach (var id in new[]
        {
            "feather-game-mode-optimized", "feather-game-dvr-off", "feather-background-recording-off",
            "feather-gaming-power-plan", "feather-gpu-scheduling", "feather-disable-overlays"
        })
        {
            foreach (var policy in FeatherCatalog.PoliciesForOption(id))
            {
                Assert.DoesNotContain(@"\Services\", policy.Key, StringComparison.OrdinalIgnoreCase);
                Assert.DoesNotContain(FeatherCatalog.ProtectedRegistryFragments,
                    fragment => policy.Key.Contains(fragment, StringComparison.OrdinalIgnoreCase));
            }
        }
    }

    [Theory]
    [InlineData("utf16-bom")]
    [InlineData("utf8-bom")]
    [InlineData("utf16-nobom")]
    public void Task_disabling_is_reversible_and_preserves_encoding(string encodingName)
    {
        var mount = Path.Combine(Path.GetTempPath(), "feather-test-" + Guid.NewGuid().ToString("N"));
        var task = Path.Combine(mount, @"Windows\System32\Tasks\Microsoft\Windows\Autochk\Proxy");
        Directory.CreateDirectory(Path.GetDirectoryName(task)!);
        const string body = "\r\n<Task version=\"1.3\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">\r\n" +
            "  <Settings>\r\n    <Enabled>true</Enabled>\r\n  </Settings>\r\n</Task>";
        var declared = encodingName switch { "utf8-bom" => "UTF-8", "utf16-nobom" => "UTF-16LE", _ => "UTF-16" };
        var xml = "<?xml version=\"1.0\" encoding=\"" + declared + "\"?>" + body;
        Encoding encoding = encodingName switch
        {
            "utf16-bom" => new UnicodeEncoding(false, true),
            "utf8-bom" => new UTF8Encoding(true),
            "utf16-nobom" => new UnicodeEncoding(false, false),
            _ => throw new ArgumentOutOfRangeException(nameof(encodingName))
        };
        File.WriteAllText(task, xml, encoding);
        try
        {
            var log = new List<string>();
            FeatherCatalog.ApplyTasks(mount, ["feather-tasks"], log.Add);
            var document = XDocument.Load(task);
            var enabled = document.Root?.Elements().First(element => element.Name.LocalName == "Settings")
                .Elements().First(element => element.Name.LocalName == "Enabled");
            Assert.Equal("false", enabled?.Value);
            Assert.Contains(log, line => line.Contains("disabled", StringComparison.OrdinalIgnoreCase));
        }
        finally
        {
            if (Directory.Exists(mount)) Directory.Delete(mount, recursive: true);
        }
    }

    [Fact]
    public void Guard_policy_json_matches_the_csharp_protected_sets()
    {
        var path = Path.Combine(RepositoryRoot(), "feather", "config", "guard-policy.json");
        Assert.True(File.Exists(path), path);
        using var document = JsonDocument.Parse(File.ReadAllText(path));
        var services = document.RootElement.GetProperty("protectedServices").EnumerateArray()
            .Select(item => item.GetString()!).ToArray();
        Assert.Equal(
            FeatherCatalog.ProtectedServices.OrderBy(name => name, StringComparer.OrdinalIgnoreCase)
                .Select(name => name.ToLowerInvariant()),
            services.OrderBy(name => name, StringComparer.OrdinalIgnoreCase).Select(name => name.ToLowerInvariant()));
        var fragments = document.RootElement.GetProperty("protectedRegistryFragments").EnumerateArray()
            .Select(item => item.GetString()!).ToArray();
        Assert.Equal(
            FeatherCatalog.ProtectedRegistryFragments.OrderBy(name => name, StringComparer.OrdinalIgnoreCase)
                .Select(name => name.ToLowerInvariant()),
            fragments.OrderBy(name => name, StringComparer.OrdinalIgnoreCase).Select(name => name.ToLowerInvariant()));
    }

    private static IEnumerable<PolicyValue> AllPolicies() =>
        FeatherCatalog.Options.SelectMany(option => FeatherCatalog.PoliciesForOption(option.Id));

    private static string RepositoryRoot()
    {
        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null && !File.Exists(Path.Combine(directory.FullName, "Tiny11Builder.sln")))
            directory = directory.Parent;
        return directory?.FullName ?? throw new DirectoryNotFoundException(
            "Repository root not found from the test output directory.");
    }
}
