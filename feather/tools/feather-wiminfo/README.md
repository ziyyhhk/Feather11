# feather-wiminfo

Read the image metadata inside a WIM or ESD file without mounting it, without
DISM, and without administrator rights.

## Why it exists

`dism /Get-WimInfo` needs Windows, usually an elevated prompt, and the Windows
servicing stack. The WIM header already contains an uncompressed, UTF-16LE XML
document describing every image in the file, so listing editions, indexes,
architectures, versions and sizes only needs read access to the file.

That makes this tool useful for preflight checks on any operating system: see
what an ISO or ESD contains before copying it, slicing it, or handing it to a
fuller image tool.

## Usage

```
feather-wiminfo <path> [--json]
```

Examples:

```
feather-wiminfo install.wim
feather-wiminfo install.esd --json
```

Default table output:

```
INDEX  ARCH  BUILD       SIZE      NAME             DESCRIPTION
-----  ----  ----------  --------  ---------------  ---------------
1      x64   10.0.22621  2.33 GiB  Windows 11 Home  Windows 11 Home
2      x64   10.0.22631  2.79 GiB  Windows 11 Pro   Windows 11 Pro
```

`--json` prints an array with one object per image:

```json
[
  {
    "index": 1,
    "name": "Windows 11 Home",
    "description": "Windows 11 Home",
    "arch": "9",
    "build": "10.0.22621",
    "total_bytes": 2500000000
  }
]
```

`ARCH` is the raw WIM architecture ID (`0` x86, `5` ARM, `9` x64, `12` ARM64);
the table shows the friendly label while JSON keeps the stored value.

Exit codes:

| Code | Meaning |
| --- | --- |
| 0 | Metadata read and printed |
| 2 | Usage error |
| 3 | File is not a readable WIM (I/O error, bad signature, no XML, truncated, bad encoding) |

## Build and test

```
cd feather/tools/feather-wiminfo
cargo test
cargo build --release
```

There are no dependencies. The binary is written to
`target/release/feather-wiminfo` (`.exe` on Windows).

## Library

`src/lib.rs` exposes:

- `read_wim_xml(path) -> Result<String, WimError>` reads the XML document.
- `parse_images(xml) -> Vec<WimImage>` extracts index, name, description,
  architecture, version and size for each image.
- `WimImage` and `WimError`.

## How it works

1. Check the 8-byte `MSWIM\0\0\0` signature.
2. Read the 24-byte XML resource descriptor at offset `0x48` of the header:
   56-bit size in the file, 64-bit offset, 64-bit uncompressed size.
3. Reject an empty descriptor and bounds-check offset plus size against the
   real file length.
4. Read exactly that range and decode UTF-16LE (BOM optional) with
   `String::from_utf16_lossy`.
5. Split the XML on `<IMAGE>...</IMAGE>` entries and pull out the known fields,
   tolerating entries that omit some of them.

There is no `unsafe` code.

## Limitations

- XML metadata only: it does not list, extract or verify files, apply updates,
  or check hashes. It is not a replacement for DISM servicing.
- Encrypted ESDs: the payload is not decrypted. If the XML metadata is absent
  or encrypted, the tool reports an error instead of guessing.
- Split images (`.swm`): only the XML resource in the given file is read; parts
  are not reassembled.
- It reads the descriptor from a single file; it does not validate the rest of
  the WIM structure.
