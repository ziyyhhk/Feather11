# Attribution and distribution

This application is a native rewrite based on the behavior of
[ntdevlabs/tiny11builder](https://github.com/ntdevlabs/tiny11builder).
The original PowerShell builders and their notices are retained.
The [S9 WoA installer](https://github.com/ntdevlabs/exynos9810-woa) was a design
reference; its source is not bundled with this application.

This upstream checkout contains no standalone license file. No new license
has been assigned to the upstream material by this rewrite. Confirm permission
and choose an appropriate license for your own contributions before public
redistribution; a public GitHub repository alone does not grant redistribution
rights.

Release packages include the .NET and Windows App SDK runtime dependencies.
Their license texts, third-party notices, or NuGet license metadata are included
under `licenses`.
Windows installation media and ADK executables are not bundled. Windows
downloads, use and activation remain subject to Microsoft's terms.

## Feather11 fork

Feather11 is an independent fork maintained at
https://github.com/ziyyhhk/Feather11, based on the Tiny11 Builder repository
above. The original PowerShell builders, the WinUI application, the Core
engine and the upstream tests remain in this repository. Feather11 additions
live under `feather/`, `src/Feather11.Cli`, `tests/Feather11.Tests` and
`.github/workflows`.

No license is assigned to upstream material by this fork. Upstream has no
standalone license file, so redistribution rights remain unresolved (see the
section above). Microsoft Windows installation media and images produced from
it remain subject to Microsoft's terms; Feather11 grants no Windows license
and includes no activation bypass.

`feather/tools/feather-wiminfo` is original code with no third-party Rust
dependencies. The WIM header layout it reads is documented by wimlib (LGPL) and
Microsoft's WIM format documentation; no wimlib code is copied.
