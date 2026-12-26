using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace Tiny11Builder.Core;

/// <summary>
/// Feather11-owned offline changes. Every option here is opt-in from a Feather
/// recipe; the upstream Tiny11 presets never select them. Policies are applied
/// after the upstream policy set so the final value does not depend on the
/// order of IDs inside a recipe.
/// </summary>
public static class FeatherCatalog
{
    public sealed record Option(string Id, string Title, string Description);

    /// <summary>A scheduled task that an option disables in place (the file is kept and stays restorable).</summary>
    public sealed record TaskTarget(string OptionId, string RelativePath, string Reason);

    public static IReadOnlyList<Option> Options { get; } =
    [
        new("feather-telemetry-off", "Feather: reduce optional diagnostics",
            "Lower diagnostic data to the minimum policy value, disable feedback prompts, Error Reporting, application-compatibility inventory and the telemetry/WAP-push services. Security and update servicing are not touched."),
        new("feather-background-apps", "Feather: stop background app activity",
            "Turn off Delivery Optimization peering, Edge background mode and startup boost, and message sync. Foreground apps and notifications keep working."),
        new("feather-deny-background-apps", "Feather: deny background execution to apps",
            "Force-deny background execution to packaged apps and turn off the user background-apps setting. Low-RAM profile only: Microsoft documents that Search and some apps may not behave as expected."),
        new("feather-activity-history", "Feather: disable activity history and cross-device sync",
            "Stop publishing or uploading activity history, disable cross-device clipboard and message sync. Local clipboard history is kept."),
        new("feather-shell-responsiveness", "Feather: trim artificial shell delays",
            "Remove the startup-app delay and shorten the menu delay. Animations and visual effects are preserved."),
        new("feather-tasks", "Feather: disable telemetry and CEIP scheduled tasks",
            "Disable a reviewed allowlist of compatibility, CEIP and error-reporting tasks by setting Enabled=false in their XML. Task files are retained for a one-value restore."),
        new("feather-legacy-services", "Feather: disable legacy optional services",
            "Disable retail demo, remote registry, media sharing and fax when those features are not used. Each service is documented with its restore command."),
        new("feather-lowram-services", "Feather: disable Search indexing and SysMain",
            "Low-RAM profile only. Start-menu search still opens but local indexed results are degraded, and prefetching stops. Reversible from an elevated prompt."),
        new("feather-lowram-tasks", "Feather: disable extra background tasks",
            "Low-RAM profile only. Disable feedback and disk-diagnostic tasks in addition to the balanced task set."),
        new("feather-shell-instant", "Feather: make the shell open instantly",
            "Remove startup and menu delays, stop tracking recently used programs, and suppress search box suggestions so Explorer and the Start menu open sooner. Visual effects are preserved."),
        new("feather-browser-thorium", "Feather: set Thorium as the default browser",
            "Register Thorium as the default handler for http, https, .html and .htm so links open in Thorium. Requires Thorium to be installed; the recipe does not download it.")
    ];

    public static IReadOnlyList<TaskTarget> TaskTargets { get; } =
    [
        new("feather-tasks", @"Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser",
            "Compatibility telemetry used for upgrade rollout scoring"),
        new("feather-tasks", @"Microsoft\Windows\Application Experience\ProgramDataUpdater",
            "Application-experience data collection"),
        new("feather-tasks", @"Microsoft\Windows\Customer Experience Improvement Program\Consolidator",
            "Customer Experience Improvement Program upload"),
        new("feather-tasks", @"Microsoft\Windows\Customer Experience Improvement Program\UsbCeip",
            "USB CEIP inventory"),
        new("feather-tasks", @"Microsoft\Windows\Windows Error Reporting\QueueReporting",
            "Queued error-report upload"),
        new("feather-tasks", @"Microsoft\Windows\Autochk\Proxy",
            "Uploads disk-check telemetry"),
        new("feather-lowram-tasks", @"Microsoft\Windows\Feedback\Siuf\DmClient",
            "Feedback Hub scenario collection"),
        new("feather-lowram-tasks", @"Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload",
            "Feedback Hub scenario download"),
        new("feather-lowram-tasks", @"Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector",
            "Disk diagnostic telemetry"),
        new("feather-lowram-tasks", @"Microsoft\Windows\Application Experience\StartupAppTask",
            "Application-experience startup tracking"),
        new("feather-lowram-tasks", @"Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticResolver",
            "Disk diagnostic resolver telemetry")
    ];

    /// <summary>Services Feather11 must never disable: security, servicing, recovery, networking, audio, input, notifications and core boot. This is a minimum guard, not an exhaustive definition of protected.</summary>
    public static IReadOnlySet<string> ProtectedServices { get; } = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "WinDefend", "WdFilter", "WdNisSvc", "SecurityHealthService", "Sense",
        "wuauserv", "UsoSvc", "WaaSMedicSvc", "BITS", "TrustedInstaller", "msiserver", "sppsvc",
        "WinREAgent", "VSS",
        "RpcSs", "RpcEptMapper", "DcomLaunch", "BrokerInfrastructure", "SystemEventsBroker",
        "gpsvc", "ProfSvc", "UserManager", "Power", "PlugPlay", "CoreMessagingRegistrar", "Themes",
        "CryptSvc", "Schedule", "LSM", "SamSs", "StateRepository", "AppXSvc", "ClipSVC", "Winmgmt",
        "Dhcp", "Dnscache", "NlaSvc", "netprofm", "Wcmsvc", "Nsi",
        "Audiosrv", "AudioEndpointBuilder", "TabletInputService", "camsvc",
        "WpnService", "WpnUserService", "EventLog", "mpssvc", "BFE"
    };

    /// <summary>Registry areas owned by Windows security, update, licensing and boot; Feather policies may not write there.</summary>
    public static IReadOnlyList<string> ProtectedRegistryFragments { get; } =
    [
        @"Policies\Microsoft\Windows Defender",
        @"Microsoft\Windows Defender",
        @"Policies\Microsoft\Windows\WindowsUpdate",
        @"Microsoft\Windows\WindowsUpdate",
        @"Microsoft\Windows NT\CurrentVersion\Winlogon",
        @"Microsoft\Windows NT\CurrentVersion\SoftwareProtectionPlatform",
        @"Microsoft\Windows NT\CurrentVersion\SPP",
        @"Microsoft\Windows NT\CurrentVersion\SL",
        @"Microsoft\Windows\CurrentVersion\Licensing",
        @"Microsoft\Windows\CurrentVersion\Component Based Servicing",
        @"Microsoft\Windows\CurrentVersion\WindowsUpdate",
        @"Policies\Microsoft\Windows\Installer"
    ];

    public static bool IsFeatherOption(string id) =>
        Options.Any(option => option.Id.Equals(id, StringComparison.OrdinalIgnoreCase));

    public static IReadOnlyList<PolicyValue> PoliciesFor(IEnumerable<string> selectedOptions)
    {
        var selected = selectedOptions.ToHashSet(StringComparer.OrdinalIgnoreCase);
        return Options.Where(option => selected.Contains(option.Id))
            .SelectMany(option => PoliciesForOption(option.Id))
            .ToArray();
    }

    public static IReadOnlyList<PolicyValue> PoliciesForOption(string id)
    {
        var values = new List<PolicyValue>();
        void Machine(string key, string name, object value) => values.Add(new(PolicyHive.Software, key, name, value));
        void User(string key, string name, object value) => values.Add(new(PolicyHive.DefaultUser, key, name, value));
        void Service(string name, int start) =>
            values.Add(new(PolicyHive.System, $@"{{ControlSet}}\Services\{name}", "Start", start));

        switch (id)
        {
            case "feather-telemetry-off":
                Machine(@"Policies\Microsoft\Windows\DataCollection", "AllowTelemetry", 0);
                Machine(@"Policies\Microsoft\Windows\DataCollection", "DoNotShowFeedbackNotifications", 1);
                Machine(@"Policies\Microsoft\Windows\DataCollection", "AllowDeviceNameInTelemetry", 0);
                Machine(@"Policies\Microsoft\Windows\Windows Error Reporting", "Disabled", 1);
                Machine(@"Policies\Microsoft\Windows\AppCompat", "AITEnable", 0);
                Machine(@"Policies\Microsoft\Windows\AppCompat", "DisableInventory", 1);
                Machine(@"Policies\Microsoft\Windows\AppCompat", "DisableUAR", 1);
                Service("DiagTrack", 4);
                break;
            case "feather-background-apps":
                Machine(@"Policies\Microsoft\Windows\DeliveryOptimization", "DODownloadMode", 0);
                Machine(@"Policies\Microsoft\Edge", "StartupBoostEnabled", 0);
                Machine(@"Policies\Microsoft\Edge", "BackgroundModeEnabled", 0);
                Machine(@"Policies\Microsoft\Windows\Messaging", "AllowMessageSync", 0);
                User(@"Software\Microsoft\Messaging", "CloudServiceSyncEnabled", 0);
                break;
            case "feather-deny-background-apps":
                Machine(@"Policies\Microsoft\Windows\AppPrivacy", "LetAppsRunInBackground", 2);
                User(@"Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications", "GlobalUserDisabled", 1);
                break;
            case "feather-activity-history":
                Machine(@"Policies\Microsoft\Windows\System", "EnableActivityFeed", 0);
                Machine(@"Policies\Microsoft\Windows\System", "PublishUserActivities", 0);
                Machine(@"Policies\Microsoft\Windows\System", "UploadUserActivities", 0);
                Machine(@"Policies\Microsoft\Windows\System", "AllowCrossDeviceClipboard", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Privacy", "PublishUserActivities", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Privacy", "UploadUserActivities", 0);
                break;
            case "feather-shell-responsiveness":
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize", "StartupDelayInMSec", 0);
                User(@"Control Panel\Desktop", "MenuShowDelay", "200");
                break;
            case "feather-shell-instant":
                User(@"Control Panel\Desktop", "MouseShowDelay", "0");
                User(@"Control Panel\Desktop", "ActiveWindowTracking", "0");
                User(@"Control Panel\Desktop", "UserPreferencesMask", Convert.ToString(0x3E, 16));
                User(@"Software\Policies\Microsoft\Windows\Explorer", "DisableSearchBoxSuggestions", 1);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\RecentDocs", "MaxRecentDocs", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers", "DisableAutoplay", 1);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", "Start_TrackProgs", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", "Start_ShowRecent", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", "Start_TrackDocs", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", "Start_ShowRecentlyAdded", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", "Start_ShowMostUsed", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager", "SubscribedContentEnabled", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager", "SubscribedContent-310093Enabled", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager", "OemPreInstalledAppsEnabled", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager", "PreInstalledAppsEnabled", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager", "SilentInstalledAppsEnabled", 0);
                User(@"Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager", "ContentDeliveryAllowed", 0);
                break;
            case "feather-browser-thorium":
                Machine(@"Policies\Microsoft\Edge", "DefaultBrowserSettingEnabled", 1);
                User(@"Software\Policies\Microsoft\Edge", "DefaultBrowserSettingEnabled", 1);
                User(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http", "UserChoice", "Thorium.URL");
                User(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https", "UserChoice", "Thorium.URL");
                User(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\.html", "UserChoice", "Thorium.URL");
                User(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\.htm", "UserChoice", "Thorium.URL");
                Machine(@"Policies\Microsoft\Thorium", "DefaultBrowserSettingEnabled", 1);
                break;
            case "feather-legacy-services":
                Service("RetailDemo", 4);
                Service("RemoteRegistry", 4);
                Service("WMPNetworkSvc", 4);
                Service("Fax", 4);
                Service("dmwappushservice", 4);
                break;
            case "feather-lowram-services":
                Service("WSearch", 4);
                Service("SysMain", 4);
                Service("DiagTrack", 4);
                Service("ALG", 4);
                Service("AJRouter", 4);
                Service("Browser", 4);
                Service("diagnosticshub.standardcollector.service", 4);
                Service("DPS", 4);
                Service("FontCache", 4);
                Service("lfsvc", 4);
                Service("lmhosts", 4);
                Service("MSDTC", 4);
                Service("NetTcpPortSharing", 4);
                Service("PcaSvc", 4);
                Service("PerfHost", 4);
                Service("PhoneSvc", 4);
                Service("PrintNotify", 4);
                Service("QWAVE", 4);
                Service("RemoteAccess", 4);
                Service("SCardSvr", 4);
                Service("seclogon", 4);
                Service("SEMgrSvc", 4);
                Service("SharedAccess", 4);
                Service("stisvc", 4);
                Service("TrkWks", 4);
                Service("WerSvc", 4);
                Service("wisvc", 4);
                Service("WpcMonSvc", 4);
                Service("WPDBusEnum", 4);
                Service("XboxGipSvc", 4);
                break;
        }
        return values;
    }

    /// <summary>
    /// Disables selected scheduled tasks in place. The XML is rewritten with its
    /// original encoding, preserving the task so a restore only flips Enabled.
    /// Missing tasks and unreadable task files are logged, never invented.
    /// </summary>
    public static void ApplyTasks(string mountDirectory, IEnumerable<string> selectedOptions, Action<string> log)
    {
        var selected = selectedOptions.ToHashSet(StringComparer.OrdinalIgnoreCase);
        var root = Path.Combine(mountDirectory, @"Windows\System32\Tasks");
        foreach (var target in TaskTargets.Where(target => selected.Contains(target.OptionId)))
        {
            var path = Path.Combine(root, target.RelativePath);
            if (!File.Exists(path))
            {
                log($"Feather task not present: {target.RelativePath}");
                continue;
            }
            try
            {
                DisableTask(path, log);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or XmlException)
            {
                log($"Feather task left unchanged ({target.RelativePath}): {error.Message}");
            }
        }
    }

    internal static void DisableTask(string path, Action<string> log)
    {
        var bytes = File.ReadAllBytes(path);
        var encoding = TaskEncoding(bytes);
        XDocument document;
        using (var stream = new MemoryStream(bytes))
            document = XDocument.Load(stream, LoadOptions.PreserveWhitespace);
        var settingsElement = document.Root?.Elements().FirstOrDefault(element => element.Name.LocalName == "Settings");
        var enabled = settingsElement?.Elements().FirstOrDefault(element => element.Name.LocalName == "Enabled");
        if (enabled is null)
        {
            log($"Feather task has no Settings/Enabled element; left unchanged: {path}");
            return;
        }
        if (bool.TryParse(enabled.Value, out var current) && !current)
        {
            log($"Feather task already disabled: {path}");
            return;
        }
        enabled.Value = "false";
        byte[] rewritten;
        using (var buffer = new MemoryStream())
        {
            var writerSettings = new XmlWriterSettings { Encoding = encoding, Indent = false, OmitXmlDeclaration = false };
            using (var writer = XmlWriter.Create(buffer, writerSettings)) document.Save(writer);
            rewritten = buffer.ToArray();
        }
        // Never replace a task with bytes that do not read back as Enabled=false.
        using (var checkStream = new MemoryStream(rewritten))
        {
            var check = XDocument.Load(checkStream, LoadOptions.PreserveWhitespace);
            var checkEnabled = check.Root?.Elements().FirstOrDefault(element => element.Name.LocalName == "Settings")
                ?.Elements().FirstOrDefault(element => element.Name.LocalName == "Enabled");
            if (checkEnabled is null || !bool.TryParse(checkEnabled.Value, out var checkValue) || checkValue)
                throw new InvalidDataException("The rewritten task XML did not verify; the original file is untouched.");
        }
        var temporary = path + ".feather-" + Guid.NewGuid().ToString("N");
        try
        {
            File.WriteAllBytes(temporary, rewritten);
            File.Replace(temporary, path, null);
        }
        finally
        {
            if (File.Exists(temporary)) File.Delete(temporary);
        }
        log($"Feather task disabled: {path}");
    }

    private static Encoding TaskEncoding(byte[] bytes)
    {
        if (bytes.Length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) return new UnicodeEncoding(false, true);
        if (bytes.Length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) return new UnicodeEncoding(true, true);
        // XML starts with '<': detect BOM-less UTF-16 from the first two bytes.
        if (bytes.Length >= 2 && bytes[0] == 0x3C && bytes[1] == 0x00) return new UnicodeEncoding(false, true);
        if (bytes.Length >= 2 && bytes[0] == 0x00 && bytes[1] == 0x3C) return new UnicodeEncoding(true, true);
        var hasBom = bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
        return new UTF8Encoding(hasBom);
    }
}
