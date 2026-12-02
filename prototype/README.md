# Ledger

Ledger is a small crash-safe storage engine in Ada/SPARK, built for the FIU CS capstone. Slice 1 covers one end-to-end path: insert a key, crash, restart, recover. Background and rules are in [CLAUDE.md](CLAUDE.md), and design choices are in [docs/DECISIONS.md](docs/DECISIONS.md).

> **Status (2026-11-20):** insert, delete and lookup work on a single page. The build passes all 19 tests, and GNATprove proves all 101 checks in the three SPARK units (Bytes, Log_Record, Page). The engine and recovery loop are **tested, not proven**. See [docs/VERIFICATION.md](docs/VERIFICATION.md).

## Requirements

- Windows 10 or 11. The disk-flush calls are Windows-specific (DECISIONS D6).
- Windows PowerShell 5.1, which comes with Windows.
- Alire. Everything else (compiler, GPRbuild, GNATprove) is fetched by Alire.

Nothing is assumed to be installed. To check, run:

```powershell
Get-Command alr, gprbuild, gnatprove -ErrorAction SilentlyContinue
```

## 1. Install Alire (once per machine)

1. From the Alire releases page (github.com/alire-project/alire/releases), download the **installer** `alr-<version>-installer-x86_64-windows.exe` under *Assets*. Do **not** use the green "Code → Download ZIP" button, which gives source code with no `alr.exe`.
2. Run the installer. The default Start-menu folder is fine.
3. Close and reopen your terminal (or VS Code), then run `alr version`. If `alr` is not found, the installer did not add it to PATH. Add it for your user account with:
   ```powershell
   [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path','User') + ';C:\Program Files\Alire\bin', 'User')
   ```
   Then reopen the terminal again.
4. The first `alr` run asks to install MSYS2; accept the default (yes). This takes a few minutes.
5. Run `alr toolchain --select` and choose `gnat_native` and `gprbuild`, the newest offered. Tested with gnat_native 16.1.0 and gprbuild 26.0.1.
6. If your versions differ, note them in [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).

## 2. Add GNATprove (once per clone)

```powershell
alr with gnatprove
```

This step is already done in this repository: `alire.toml` lists `gnatprove = "^16.1.0"`. A fresh clone only needs `alr build`, or the prove command in step 7, which downloads GNATprove on first use. The download is large, so allow a few minutes.

## 3. Build

```powershell
alr build
```

This produces `bin\ledger.exe`.

## 4. Run

The files `ledger.wal` (log) and `ledger.page` (page) are created in the current directory.

```powershell
bin\ledger.exe insert 1 100      # OK
bin\ledger.exe get 1             # FOUND 100
bin\ledger.exe get 2             # NOT FOUND
bin\ledger.exe recover           # RECOVERED records=1 applied=0 truncated_bytes=0 page=page_ok
bin\ledger.exe delete 1          # DELETED
bin\ledger.exe delete 1          # NOT FOUND (nothing logged)
bin\ledger.exe get 1             # NOT FOUND
```

**Exit codes:**
- 0: ok
- 2: usage or engine error
- 3: page full (32 keys)
- 99: injected crash
- 98: pause not killed

## 5. Crash and recover by hand

```powershell
bin\ledger.exe insert 2 200 --crash-at=4    # exits with code 99: logged, page not updated
bin\ledger.exe recover                      # RECOVERED records=2 applied=1 ...
bin\ledger.exe get 2                        # FOUND 200
```

`delete <key> --crash-at=N` works the same way. The crash points 1 to 5 are shared by insert and delete, and are listed in [docs/CRASH_POINTS.md](docs/CRASH_POINTS.md).

## 6. Run all tests (normal operation + every crash point)

```powershell
powershell -ExecutionPolicy Bypass -File tests\crash_tests.ps1
```

The script prints PASS or FAIL for each test and exits 1 if any test fails. Its work folders go in `tests\work\`.

## Demo (walk-through for an audience)

```powershell
powershell -ExecutionPolicy Bypass -File demo\demo.ps1
```

Press Enter to move through 9 steps: inserts, a delete, a crash at CP4 and its recovery, a torn log record (CP2) cut off, a damaged page rebuilt from the log, and the latest proof summary. After each step it draws the log file and the page file side by side, decoded from the real bytes on disk. Add `-NoPause` to run it straight through. Run step 7 below (Prove) first, so that step 9 has results to show.

## 7. Prove

```powershell
alr exec -- gnatprove -P ledger.gpr --level=2
```

Only units marked `SPARK_Mode` (On) are analysed. Expected result: `Success: all checks proved (101 checks).` The two "cannot unroll loop" info lines are normal. The full table is in `obj\gnatprove\gnatprove.out`. Record the results, including anything left unproven, in [docs/VERIFICATION.md](docs/VERIFICATION.md).

## Layout

```
src/     Ada/SPARK source (ledger-*.ads/.adb, ledger_main.adb)
tests/   crash_tests.ps1
docs/    DECISIONS, CRASH_POINTS, VERIFICATION, THIRD_PARTY
```

## Poster

The showcase poster (36 × 48 in, portrait) is [poster/Ledger_Poster_36x48.pdf](poster/Ledger_Poster_36x48.pdf). Its source is [poster/poster.html](poster/poster.html). After editing the source, rebuild the PDF and the preview image with Microsoft Edge:

```powershell
powershell -ExecutionPolicy Bypass -File poster\build.ps1
```

Every number on the poster comes from this repository (19 tests, 101 proved checks, re-run on 2026-11-30). Change it only after re-running the tests and the proof.

## AI assistance

This project is built with help from Claude, an AI assistant from Anthropic, through Claude Code. Claude drafted the slice-1 source code, the test script and these documents in the session of 2026-11-20, following the team's instructions in CLAUDE.md. Team members review, build, test and must be able to explain every part they own. Design choices that Claude proposed are listed in docs/DECISIONS.md; the team reviewed and approved them on 2026-11-20 (recorded there by a team member). Claude also drafted the poster in `poster/` (2026-11-30 to 2026-12-02).

Claude also drafted docs/REQUIREMENTS.md and docs/DESIGN.md on 2026-11-20 (Sprint 2 documentation), from the code as it was that day. The team has not yet reviewed them.
