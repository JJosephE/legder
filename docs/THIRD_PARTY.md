# Third-party items

Versions and licences are **not filled in by guesswork**. Each row says where to look; fill it in after installing.

| Item | Used for | Version | Source | Licence: where to look it up |
|------|----------|---------|--------|------------------------------|
| Alire (`alr`) | Toolchain and build manager | 2.1.1 (Windows installer) | github.com/alire-project/alire releases | _Not yet checked:_ see the `LICENSE` file in that repository |
| GNAT native compiler (`gnat_native` crate) | Compiler + Ada runtime | 16.1.0 | Fetched by Alire from github.com/alire-project/GNAT-FSF-builds | `GPL-3.0-or-later AND GPL-3.0-or-later WITH GCC-exception-3.1`, as shown by `alr show gnat_native=16.1.0` (2026-11-20) |
| GPRbuild (`gprbuild` crate) | Build tool | 26.0.1 | Fetched by Alire from github.com/alire-project/GNAT-FSF-builds | `GPL-3.0-only WITH GCC-exception-3.1`, as shown by `alr show gprbuild=26.0.1` (2026-11-20) |
| MSYS2 | Unix-style tools Alire uses on Windows; installed by `alr` on its first run, under `%LOCALAPPDATA%\alire\cache\msys64` | Installed 2026-11-20 | msys2.org, via Alire | _Not yet checked:_ see msys2.org. Not used by our code or build output |
| GNATprove (`gnatprove` crate) | SPARK proofs; development tool only, not linked into `ledger.exe` | 16.1.0 (`gnatprove = "^16.1.0"` in `alire.toml`) | Fetched by Alire (`alr with gnatprove`, 2026-11-20) | `GPL-3.0-or-later`, as shown by `alr show gnatprove=16.1.0` (2026-11-20) |
| `GNAT.OS_Lib`, `Interfaces.C` | File descriptors, C types | Comes with the GNAT runtime | — | Same as the GNAT runtime (row 2) |
| Microsoft C runtime `_commit`, `_chsize` | Force to disk, truncate | Comes with Windows | Part of the OS | Documented on Microsoft Learn ("_commit", "_chsize"); system component, not redistributed by us |

## Algorithms (no code copied)

- **Adler-32 checksum:** written from the algorithm's description in RFC 1950 (ZLIB format specification). Only the algorithm is used; no source code was copied.
