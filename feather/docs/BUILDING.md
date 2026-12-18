# Building Feather11

## Recommended: GitHub Actions

The repository ships a complete pipeline:

1. Push the repository to GitHub (the default branch should contain the
   workflows).
2. Run **Feather11 Build** from the Actions tab (`workflow_dispatch`).
3. Choose `feather11-balanced` or `feather11-low-ram`.
4. Download the `Feather11-reports-<run>` artifact. It contains the build
   report, ISO verification, the offline benchmark and the Markdown summary.
5. Select `keep_iso` only if your plan has room for a multi-GB artifact. The
   ISO itself is generated and verified on every run, but it is deleted from
   the ephemeral runner unless kept.

The build uses `D:\feather` on the runner, never the repository directory, and
deletes it in an `always()` cleanup step.

### Source image

The build resolves Microsoft's current Windows 11 ISO through Microsoft's own
download catalog. If Microsoft blocks the runner's region or the catalog
changes, add a repository secret:

| Secret | Meaning |
| --- | --- |
| `SOURCE_ISO_URL` | A direct `https://...microsoft.com/...iso` link from Microsoft's download page |
| `SOURCE_ISO_SHA256` | Optional published hash |

Signed Microsoft links expire (usually within a day), so this secret must be
refreshed for each run. Third-party mirrors are rejected by
`OfficialImageDownloader.ValidateUrl`.

### Artifact storage

Multi-GB artifacts count against the account's Actions storage allowance.
Keeping an ISO is therefore opt-in. Reports are a few MB and always upload.

## Windows host

Requirements:

- Windows 10 2004+ or Windows 11 (the host release is not the image release).
- Administrator PowerShell.
- .NET 8 SDK (the CLI targets `net8.0-windows`).
- A current Microsoft DISM (inbox on Windows 11; ADK Deployment Tools if the
  inbox provider is too old for the chosen image).
- NTFS scratch space: at least twice the source ISO size, plus the output ISO
  and working image. 25 GB is a practical minimum for a 5 GB source; more is
  safer.

```powershell
dotnet build .\src\Feather11.Cli\Feather11.Cli.csproj -c Release
$cli = ".\src\Feather11.Cli\bin\Release\net8.0-windows\feather11.exe"

# 1. Acquire Microsoft media (or use your own official ISO path)
& $cli download --arch x64 --directory D:\feather\source

# 2. List editions and note the index of Windows 11 Pro
& $cli inspect --source D:\feather\source\<name>.iso

# 3. Build
& $cli build --recipe feather\recipes\feather11-balanced.json `
    --source D:\feather\source\<name>.iso --index <pro-index> `
    --workspace D:\feather\work --output D:\feather\out\Feather11.iso `
    --tools D:\feather\tools --report D:\feather\out\build-report.json

# 4. Verify
& $cli verify --iso D:\feather\out\Feather11.iso
```

`oscdimg.exe` is acquired automatically from Microsoft's symbol server and is
accepted only when its SHA-256 matches the pinned value.

### CLI reference

```
download [--arch x64|arm64] [--directory DIR] [--resolve-only]
         [--url MICROSOFT_ISO_URL] [--sha256 HEX] [--filename NAME]
inspect  --source ISO|DIR [--json] [--dism PATH]
build    --recipe FILE [--source ISO] [--auto-source] [--source-directory DIR]
         [--index N] [--workspace DIR] [--output ISO] [--dism PATH]
         [--oscdimg PATH] [--tools DIR] [--report FILE] [--turbo] [--keep-working]
verify   --iso ISO|DIR [--dism PATH]
tools    [--directory DIR]
```

### WinUI app

The upstream app still builds normally (`docs/usage.md`). It can load Feather
recipes through **Custom → Load recipe**. It is not required for the cloud
pipeline.

## What never goes into git

`.gitignore` excludes ISOs, WIM/ESD/SWM files, VHD/VHDX images, `bin`, `obj`,
`artifacts`, test results and workspace output. Keep it that way.
