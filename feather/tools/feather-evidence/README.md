# feather-evidence

Validate a Feather11 evidence manifest before a release claims a test level.

## Purpose

A release note can say "level 4: PASS" for free. This tool makes that claim
cost something: every level marked `PASS` must be backed by at least one real,
non-empty file under the evidence root, every screenshot must actually be a PNG
of a plausible size, and every benchmark must exist.

It is a build and analysis tool. It is **never installed into the Windows
image** and has nothing to do with the image payload; it only inspects files on
the machine that prepares a release.

It validates files and structure, not the truth of a claim. It cannot tell
whether a screenshot really shows a desktop, whether a benchmark was produced by
the image it names, or whether a level was honestly tested. See
[Limitations](#limitations).

## Usage

```
feather-evidence validate <manifest> --root <dir> [--json]
feather-evidence summarize <manifest>
```

Examples:

```
feather-evidence validate evidence/v0.3.0/manifest.json --root evidence/v0.3.0
feather-evidence validate evidence/v0.3.0/manifest.json --root evidence/v0.3.0 --json
feather-evidence summarize evidence/v0.3.0/manifest.json
```

- `validate` checks the manifest schema and every file it references under
  `--root`. Relative paths in the manifest are resolved against that directory,
  never against the manifest's own location.
- `summarize` prints a Markdown table of levels and statuses. It runs the
  schema checks only (there is no `--root`, so files are not inspected).

Exit codes:

| Code | Meaning |
| --- | --- |
| 0 | Valid (warnings allowed), or the summary was printed |
| 1 | The manifest has validation errors |
| 2 | Usage error (unknown command or option, missing argument) |
| 3 | The manifest file could not be read |

`validate --json` prints:

```json
{
  "valid": false,
  "errors": ["levels[0]: status PASS requires at least one evidence path"],
  "warnings": []
}
```

## Manifest schema

`schemaVersion` 1. All fields are required unless marked optional.

```json
{
  "schemaVersion": 1,
  "project": "Feather11",
  "version": "v0.3.0",
  "commit": "0123456789abcdef0123456789abcdef01234567",
  "runId": "51071753768",
  "iso": {
    "path": "feather11-ultra.iso",
    "sha256": "6230b1e8503e5d65ab7aa42ba35fa2bfb61b1594f5135efb8a93f2c7ad3fb084",
    "bytes": 6330802176
  },
  "levels": [
    { "level": 1, "status": "PASS", "evidence": ["screenshots/desktop.png"], "note": "Desktop reached." },
    { "level": 2, "status": "PASS", "evidence": ["benchmarks/ram-4gb.json"], "note": "Idle RAM measured." },
    { "level": 3, "status": "FAIL", "evidence": [], "note": "Boot failed at 2 GB." },
    { "level": 4, "status": "BLOCKED", "evidence": [], "note": "No Hyper-V host." },
    { "level": 5, "status": "NOT TESTED", "evidence": [] }
  ],
  "screenshots": [
    {
      "path": "screenshots/desktop.png",
      "capturedAt": "2026-12-20T18:42:11Z",
      "width": 1024,
      "height": 768,
      "ramMb": 4096
    }
  ],
  "benchmarks": ["benchmarks/ram-4gb.json"]
}
```

| Field | Type | Rule |
| --- | --- | --- |
| `schemaVersion` | number | Must be the integer `1`. |
| `project` | string | Non-empty. A value other than `Feather11` is a warning. |
| `version` | string | Non-empty. |
| `commit` | string | Exactly 40 hexadecimal characters. |
| `runId` | string | Decimal digits only. |
| `iso.path` | string | Safe relative path. The ISO itself is not required to exist. |
| `iso.sha256` | string | Exactly 64 hexadecimal characters. |
| `iso.bytes` | number | Positive integer. |
| `levels[].level` | number | Integer `1`..`8`, unique. |
| `levels[].status` | string | `PASS`, `FAIL`, `BLOCKED` or `NOT TESTED`. |
| `levels[].evidence` | array | Required; may be `[]`. Each entry is a safe relative path. |
| `levels[].note` | string | Optional, but `FAIL` and `BLOCKED` require a non-empty one. |
| `screenshots[].path` | string | Safe relative path; must exist as a file. |
| `screenshots[].capturedAt` | string | Non-empty ISO-8601 timestamp. |
| `screenshots[].width` / `height` | number | Positive integers. |
| `screenshots[].ramMb` | number | Positive integer. |
| `benchmarks[]` | string | Safe relative path; must exist as a non-empty file. |

Unknown top-level fields are ignored with a warning.

## Rules enforced

Every path in the manifest (ISO, evidence, screenshots, benchmarks):

- must be relative to `--root`: absolute paths and drive-qualified paths
  (`/x`, `\x`, `C:\x`, `C:/x`) are rejected;
- must not contain a `..` segment;
- must not contain a NUL, a colon (alternate data streams) or a reserved
  Windows device name (`CON`, `NUL`, `COM1`, ...);
- is normalized (`.` removed, `/` and `\` unified) before use;
- additionally, an existing file whose canonical location is outside the
  canonical root is rejected, so a link inside the root cannot escape it.

Levels:

- `1`..`8`, unique, status from the fixed set.
- `FAIL` and `BLOCKED` need a non-empty note.
- `PASS` needs at least one evidence path, and at least one of them must exist
  under `--root` and be non-empty. A missing, empty or unreadable evidence file
  is an error for every listed path.
- `FAIL`, `BLOCKED` and `NOT TESTED` may have no evidence. An evidence file that
  is listed but empty is only a warning for them.

Screenshots, each one:

- must exist as a regular file;
- must start with the PNG signature `89 50 4E 47 0D 0A 1A 0A`;
- must be more than 100 bytes;
- must have `capturedAt`, `width`, `height` and `ramMb` as described above.

Benchmarks: each path must exist and be non-empty.

### Desktop/graphics claims

A level is treated as claiming desktop/graphics when it is `PASS` **and** either
its note mentions `desktop`, `graphics`, `gui`, `screenshot`, `screen`, `visual`,
`display` or `explorer`, or its evidence lists a declared screenshot. This is a
deliberate heuristic, documented so it can be argued with: the manifest has no
domain field.

When such a level exists:

- the manifest must declare at least one screenshot;
- the claiming level must list a screenshot in its own evidence;
- every declared screenshot must appear in some level's evidence.

Without a claiming level, an unreferenced screenshot is only a warning.

## Fixtures

`tests/fixtures/` contains:

| File | Purpose |
| --- | --- |
| `valid-manifest.json` | Passes every rule against `tests/fixtures` as root. |
| `claim-without-evidence.json` | `PASS` with no evidence and a missing evidence file. |
| `invalid-manifest.json` | Many schema violations: bad version, commit, runId, hash, levels, screenshot fields, escaping paths. |
| `real.png` | A real 64x64 PNG used as the valid screenshot. |
| `fake.png` | Text with a `.png` extension and no PNG signature. |

The unit tests live in `src/lib.rs` and cover the valid manifest, a claim
without evidence, path escapes, a fake PNG, a too-small PNG, benchmark files,
the graphics-claim cross-check, the summary and the JSON report.

## Limitations

- It validates files and structure, **not the truth of a screenshot**: the PNG
  signature and size are checked, but the image is not decoded, and
  `width`/`height`/`capturedAt`/`ramMb` are trusted as written.
- It does not verify `iso.sha256` or `iso.bytes` against a real ISO; it only
  checks their shape.
- It cannot prove a file was produced by the run it is attached to. A copied
  screenshot satisfies it.
- Level numbers carry no meaning of their own; the tool knows nothing about
  what level 1 or 8 is supposed to test.
- The desktop/graphics claim detection is a keyword heuristic (see above).
- Existence checks follow links; a link is accepted only if its target stays
  under the canonical root. It is not a sandbox against a hostile manifest.
- `summarize` does not touch the file system beyond reading the manifest.

## Build and test

```
cd feather/tools/feather-evidence
cargo test
cargo build --release
```

The only dependencies are `serde` (with `derive`) and `serde_json`. The binary
is written to `target/release/feather-evidence` (`.exe` on Windows).

## Library

`src/lib.rs` exposes:

- `validate_manifest(text, root) -> Report` - schema plus file checks.
- `validate_schema(text) -> Report` - schema and path safety only.
- `summarize_manifest(text) -> Summary` and
  `render_summary_markdown(&Summary) -> String`.
- `render_json(&Report) -> String`.
- Constants `SUPPORTED_SCHEMA_VERSION`, `MIN_LEVEL`, `MAX_LEVEL`,
  `MIN_SCREENSHOT_BYTES` and `PNG_SIGNATURE`.
