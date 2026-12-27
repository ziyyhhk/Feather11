# Thorium integration — Feather11

Thorium (Alex193's Chromium fork) is the Feather11 default browser. This document
describes how Thorium is integrated, what the build does and does not do, how
default-browser associations are configured, how Edge/WebView2 is preserved, and
how to verify the result.

## 1. How Thorium gets installed

**The Feather11 recipe does not download or install Thorium.** The `feather-browser-thorium`
option only writes registry policy values that declare Thorium as the default
handler. Thorium itself must be present on the built image before the default
browser associations take effect. There are two supported ways to get it there:

### Option A — User installs Thorium manually (recommended)

After deploying the image, the user (or a post-deployment script) downloads and
runs the Thorium installer from https://github.com/Alex193/thorium-browser. The
installer:

- copies `thorium.exe` (and supporting DLLs) to its install location, and
- registers the `Thorium.URL` ProgId under `HKLM\Software\Classes` (or
  `HKCU\Software\Classes`) with `shell\open\command`, and
- writes/refreshes the `UserChoice` entries for http, https, ftp, .html and .htm,
  including the per-user hash values that Windows requires.

Once the installer has run, links and HTML files open in Thorium automatically.

### Option B — Add Thorium as a provisioned appx package in the recipe

Thorium is distributed as a standalone installer/zip, not as a signed MSIX/appx
package suitable for Windows provisioning (`Add-AppxProvisionedPackage`). Because
of that, **adding Thorium as a provisioned appx in the recipe is not practical**
without repackaging it yourself.

If you want unattended installation without user interaction, the practical
alternative is a post-build setup task or a provisioning script that:

1. downloads the Thorium installer to the image, and
2. runs it silently (`thorium-setup.exe /silent` or the installer's equivalent
   silent flags — verify the exact flags against the Thorium release you use),
   then
3. optionally re-applies the `feather-browser-thorium` registry values so the
   `UserChoice` hash is freshly computed by the shell.

**Recommendation:** document manual installation in the image's post-deployment
guide, and optionally ship a small post-install script that downloads and
silently installs Thorium. Do not attempt to provision Thorium as an appx unless
you have repackaged it as a signed MSIX.

## 2. Registry configuration (FeatherCatalog.cs)

The `feather-browser-thorium` option is defined in
`src/Tiny11Builder.Core/FeatherCatalog.cs` and applied by
`src/Tiny11Builder.Core/OfflineRegistry.cs`. OfflineRegistry loads the mounted
image's `SOFTWARE`, `Users\Default\NTUSER.DAT` and `SYSTEM` hives and writes
values with `RegSetValueEx`, then verifies each value read back.

Values written by `feather-browser-thorium`:

### Machine hive (`HKLM\SOFTWARE`)

| Key | Value name | Data | Purpose |
|-----|------------|------|---------|
| `Policies\Microsoft\Edge` | `DefaultBrowserSettingEnabled` | `1` (DWORD) | Allows Edge's default-browser setting to be managed (kept for compatibility with Edge policy). |
| `Policies\Microsoft\Thorium` | `DefaultBrowserSettingEnabled` | `1` (DWORD) | Signals Thorium default-browser policy is enabled. |
| `Software\Classes\Thorium.URL` | `(default)` | `Thorium URL` | ProgId friendly name. Overwritten by Thorium's installer. |
| `Software\Classes\Thorium.URL` | `FriendlyAppName` | `Thorium` | Display name for the ProgId. |
| `Software\Classes\Thorium.URL` | `ApplicationCompany` | `Alex193` | Publisher attribution. |
| `Software\Classes\Thorium.URL\shell\open\command` | `(default)` | `%ProgramFiles%\Thorium\Browser\thorium.exe "%1"` | Command used to open URLs/files. Verify the path matches Thorium's actual install location; the installer overwrites it. |

### User hive (`HKCU`, written to `Users\Default\NTUSER.DAT` so it propagates to new profiles)

| Key | Value name | Data |
|-----|------------|------|
| `Software\Policies\Microsoft\Edge` | `DefaultBrowserSettingEnabled` | `1` (DWORD) |
| `Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http` | `UserChoice` | `Thorium.URL` |
| `Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https` | `UserChoice` | `Thorium.URL` |
| `Software\Microsoft\Windows\Shell\Associations\UrlAssociations\ftp` | `UserChoice` | `Thorium.URL` |
| `Software\Microsoft\Windows\Shell\Associations\UrlAssociations\.html` | `UserChoice` | `Thorium.URL` |
| `Software\Microsoft\Windows\Shell\Associations\UrlAssociations\.htm` | `UserChoice` | `Thorium.URL` |

### UserChoice hash limitation

Windows 10/11 validates `UserChoice` associations with a per-user `Hash` value
under each `UserChoice` key. The hash is computed with a per-user/per-machine
salt that is not available to an offline builder, so Feather11 does **not** write
hash values. Consequence:

- The ProgId string values are written, but Windows may ignore them until a valid
  hash is present.
- The association becomes fully effective once Thorium's installer registers the
  ProgId (the installer computes valid hashes) or once the user sets Thorium as
  the default browser in Settings (`Apps > Default apps`), which writes valid
  hashes automatically.

Until then, opening a link may fall back to Edge or prompt the user to choose an
app. This is expected and documented; it is not a build defect.

## 3. Edge / WebView2 preservation

Edge and WebView2 are **kept** in the built image:

- `src/Tiny11Builder.Core/PolicyCatalog.cs` — the `edge` policy (selected in
  `feather11-low-ram.json`) only suppresses Edge first-run, the hubs sidebar,
  recommendations, startup boost and background mode. It does **not** remove
  Edge or WebView2 binaries.
- `src/Tiny11Builder.Core/CleanupCatalog.cs` — the `edge-files` cleanup option
  ("Remove Edge and WebView2") is **not selected** by any shipped recipe, so Edge
  and WebView2 files remain in the image.
- Windows components that depend on WebView2 (Settings, Widgets, Help, Win32
  apps embedding WebView2, etc.) continue to function.

Setting Thorium as the default browser does **not** remove Edge. Users can still
launch Edge explicitly, and WebView2-based components keep working.

## 4. Recipes

- `feather/recipes/feather11-low-ram.json` selects `feather-browser-thorium` and
  `edge`, but not `edge-files`. Thorium is the intended default browser; Edge is
  preserved.
- `feather/recipes/feather11-balanced.json` does **not** select
  `feather-browser-thorium`. It is opt-in; add it to a recipe's `SelectedOptions`
  to enable Thorium default-browser handling.

## 5. Verification checklist

Run these checks on the deployed image (or in a VM booted from the built ISO)
after Thorium has been installed:

### Thorium launches
- [ ] `thorium.exe` starts from its install location (Start menu > Thorium).
- [ ] Thorium opens without crashing and reaches `thorium://version` / `about:version`.

### http / https associations
- [ ] `Start > Default apps > Thorium` shows Thorium as default for http and https.
- [ ] `reg query "HKCU\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http" /v UserChoice` returns `Thorium.URL` (likewise for https).
- [ ] Clicking an http/https link from another app (e.g. a document or Settings) opens Thorium.

### ftp association
- [ ] `reg query "...\UrlAssociations\ftp" /v UserChoice` returns `Thorium.URL`.
- [ ] An ftp link opens in Thorium (or is offered as the default handler).

### .html / .htm associations
- [ ] `reg query "...\UrlAssociations\.html" /v UserChoice` returns `Thorium.URL` (likewise for .htm).
- [ ] Double-clicking a `.html` or `.htm` file opens in Thorium.

### WebView2 intact
- [ ] `Get-AppxPackage MicrosoftEdge.WebView2Runtime` (or the WebView2 runtime
  files under `Program Files (x86)\Microsoft\EdgeWebView\Application\`) is
  present.
- [ ] A WebView2-dependent component (e.g. Settings, Help, or a WebView2-enabled
  Win32 app) loads its web content without errors.

### Edge components functional
- [ ] Edge (`msedge.exe`) still launches from its install location.
- [ ] `shell:AppsFolder` still shows Microsoft Edge.
- [ ] Edge WebView2 runtime is registered and usable by other apps.

### Internet access
- [ ] Thorium can load `https://www.microsoft.com` and other external sites.
- [ ] DNS, DHCP and the Windows networking stack are functional (no network
  services disabled by the low-RAM profile).
- [ ] If behind a proxy/captive portal, Thorium's sign-in prompt appears and
  traffic flows after authentication.

### Offline registry verification (build time)
- [ ] Build log contains `Policy written: ...\UserChoice = Thorium.URL` for http,
  https, ftp, .html and .htm.
- [ ] No `Cannot write or verify offline registry value` errors for the Thorium
  keys.

If any `UserChoice` check returns a different ProgId or is missing, re-run the
Thorium installer or set Thorium as default in Settings to refresh the hash
values.

## 6. Files touched

- Created: `feather/docs/THORIUM-INTEGRATION.md` (this document)
- Modified: `src/Tiny11Builder.Core/FeatherCatalog.cs` — `feather-browser-thorium`
  now also sets the `ftp` UserChoice, registers `Thorium.URL` ProgId defaults
  (friendly name, company, shell open command), and documents the UserChoice hash
  limitation.

No recipe changes are required; `feather11-low-ram.json` already selects
`feather-browser-thorium` and `edge` while omitting `edge-files`.
