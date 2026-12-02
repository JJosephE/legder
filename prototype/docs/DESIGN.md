# Design

**Status:** Sprint 2 draft, 2026-11-20. Drafted by Claude (AI assistant, through Claude Code) from the code as it is on that date. The team still has to review it. It describes what the code does **today** (one leaf page, insert, delete, get, recover). The B-tree with several pages is planned, not built. See [REQUIREMENTS.md](REQUIREMENTS.md) for what is required and how it is checked, and [DECISIONS.md](DECISIONS.md) for why it is built this way.

Diagrams are written in Mermaid. GitHub draws them; in other viewers they appear as text.

## Overview

Ledger keeps key/value pairs (both 32-bit unsigned numbers) in two files in the current folder:
- `ledger.wal`, the **log**: every change, in order, never rewritten except to cut off a damaged end.
- `ledger.page`, the **page**: the current table of up to 32 keys.

Every change is written to the log and forced to disk **before** the page is touched. So whenever the two files disagree after a crash, the log is right, and recovery replays it onto the page. Every command runs recovery first.

## a. Modules

```mermaid
flowchart TD
    Main["Ledger_Main<br/>command-line driver"]

    subgraph NOSPARK["Not SPARK: tested only, not proved"]
        Engine["Ledger.Engine<br/>recovery, insert, delete, get"]
        OSL["Ledger.OS<br/>file I/O, force to disk, truncate"]
        Crash["Ledger.Crash<br/>crash-point hook for tests"]
    end

    subgraph YESSPARK["SPARK: proved by GNATprove"]
        Page["Ledger.Page<br/>leaf page: Apply, Find, Encode, Decode"]
        LogRec["Ledger.Log_Record<br/>24-byte log record: Encode, Decode"]
        Bytes["Ledger.Bytes<br/>4-byte integers, Adler-32 checksum"]
    end

    subgraph EXT["Not our code"]
        OSLib["GNAT.OS_Lib<br/>GNAT runtime"]
        CRT["Microsoft C runtime<br/>_commit, _chsize"]
    end

    Main -->|"Insert, Delete, Get, Recover"| Engine
    Main -->|"Arm"| Crash
    Main -.->|"catches IO_Error only"| OSL
    Engine -->|"Apply, Find, Encode, Decode,<br/>Contains, Has_Room_For"| Page
    Engine -->|"Encode, Decode"| LogRec
    Engine -->|"Open, Size, Read_At, Write_At,<br/>Commit, Truncate, Close"| OSL
    Engine -->|"Reached, Is_Armed"| Crash
    Page -->|"Get_U32, Put_U32, Adler32"| Bytes
    Page -.->|"uses the Log_Entry type"| LogRec
    LogRec -->|"Get_U32, Put_U32, Adler32"| Bytes
    OSL -.->|"uses the Byte_Array type"| Bytes
    OSL --> OSLib
    OSL --> CRT
    Crash --> OSLib
```

Solid arrows are calls; dotted arrows only use a type or an exception. The root package `Ledger` (in `src/ledger.ads`) is empty and only groups the others.

In plain words:
- The program is split into seven parts. The three in the "SPARK" box decide **what the bytes on disk mean**: how a log record and the page are laid out, and how a change is applied to the page.
- The three in the "Not SPARK" box decide **when things happen**: in which order files are written, and how to recover after a crash. They also talk to Windows.
- GNATprove, a proof tool, checked the SPARK box mathematically. Everything outside it is checked by running 19 automated tests instead.
- Only `Ledger.OS` talks to the operating system, so moving to Linux would mean changing that one part.

## b. One insert or delete, with crash points

Both operations use the same routine, `Log_Then_Apply` in [src/ledger-engine.adb](../src/ledger-engine.adb), so they share crash points CP1 to CP5. The line numbers are where `Crash.Reached (N)` is in that file. File writes go through `Ledger.OS`, which is left out of the diagram to keep it readable.

```mermaid
sequenceDiagram
    participant M as Ledger_Main
    participant E as Ledger.Engine
    participant P as Ledger.Page (SPARK)
    participant W as ledger.wal (log)
    participant G as ledger.page (page)

    M->>E: Insert(key, value) or Delete(key)
    E->>E: Open_And_Recover (diagram c)
    E->>P: Has_Room_For(key) for insert, Contains(key) for delete
    opt refused: page full, or key not stored
        E-->>M: No_Room or Not_Present. Nothing is written. The command stops here.
    end
    Note over E: Log_Then_Apply. Next LSN = last LSN + 1, Log_Record.Encode gives 24 bytes
    Note over E,W: CP1 = Crash.Reached(1), line 126. Nothing written yet
    opt only when CP2 is armed (--crash-at=2 or --pause-at=2)
        E->>W: Write_At(end of log, first 12 bytes)
        Note over E,W: CP2 = Crash.Reached(2), line 129. Half a record on disk
    end
    E->>W: Write_At(end of log, all 24 bytes)
    Note over E,W: CP3 = Crash.Reached(3), line 132. Record written, not forced to disk
    E->>W: Commit (_commit), then Close
    Note over E,W: CP4 = Crash.Reached(4), line 136. Record on disk, page not changed
    E->>P: Apply(page, record), in memory
    P-->>E: Applied
    E->>G: Write_At(offset 0, all 272 bytes)
    E->>G: Commit (_commit), then Close
    Note over E,G: CP5 = Crash.Reached(5), line 149. Both files on disk
    E-->>M: Inserted or Deleted
    M->>M: print OK or DELETED, exit 0
```

In plain words:
- First the program checks that the change is possible (a free slot for a new key, or the key exists for a delete). If not, it says so and writes nothing.
- Then it writes the change to the log and forces it onto the disk. Only after that does it update the page and force that to disk too.
- The five crash points are places where a test can stop the program on purpose. Before CP4 the change is not safe yet; from CP4 on, the log has it, so recovery will bring it back.
- CP2 is special: the program writes only half of the 24-byte record and then stops, to imitate a crash in the middle of a write.

## c. Recovery (`Open_And_Recover`)

Every command (`insert`, `delete`, `get`, `recover`) runs this first. Code: `Open_And_Recover` in [src/ledger-engine.adb](../src/ledger-engine.adb), lines 17 to 93.

```mermaid
flowchart TD
    A(["Start recovery"]) --> B["Open ledger.wal and ledger.page<br/>create empty files if missing"]
    B --> C["Read up to 272 bytes of the page"]
    C --> D{"Got exactly<br/>272 bytes?"}
    D -- yes --> E["Page.Decode checks magic, checksum,<br/>Count at most 32, no key stored twice"]
    D -- no --> F
    E --> V{"Page valid?"}
    V -- yes --> L0
    V -- no --> F["Start from the empty page, to rebuild from LSN 1<br/>report page_new if 0 bytes, else page_rebuilt"]
    F --> L0["Last LSN = 0, Offset = 0"]
    L0 --> L1{"At least 24 more bytes<br/>in the log after Offset?"}
    L1 -- no --> X
    L1 -- yes --> L2["Read 24 bytes, Log_Record.Decode"]
    L2 --> L3{"Valid record and<br/>LSN = last LSN + 1?"}
    L3 -- "no: torn or damaged tail" --> X
    L3 -- yes --> L4["Page.Apply the record"]
    L4 --> L5{"Result?"}
    L5 -- "Applied" --> L6["count it as applied"]
    L5 -- "Already_Applied<br/>(LSN not above page LSN)" --> L7
    L5 -- "Page_Full" --> ERR1[/"Error: logged insert does not fit, exit 2"/]
    L6 --> L7["Last LSN = this LSN, Offset = Offset + 24"]
    L7 --> L1
    X{"Page LSN greater<br/>than last LSN?"} -- yes --> ERR2[/"Error: page is ahead of the log, exit 2"/]
    X -- no --> T{"Bytes left in the log<br/>after Offset?"}
    T -- "yes: torn tail" --> T1["Truncate the log at Offset, _commit<br/>report truncated_bytes"]
    T -- no --> WP
    T1 --> WP{"Page changed?"}
    WP -- yes --> W1["Write the 272-byte page, _commit"]
    WP -- no --> Z
    W1 --> Z(["Close both files, return the report"])
```

In plain words:
- Recovery first reads the page. If the page is missing or damaged, it is thrown away and rebuilt, because the log still has every change ever made.
- Then it reads the log from the start, one 24-byte record at a time. Each record carries a number (the LSN), and the page remembers the number of the last change it contains, so changes the page already has are skipped, not applied twice.
- The first record that is incomplete, damaged or out of order marks where a crash interrupted a write. That record and everything after it is cut off the log.
- Finally the repaired page is written back. Running recovery a second time finds nothing to do.

Two things the code does that are easy to miss:
- **`get` can write files.** It runs recovery, so after a crash a plain `get` may cut the log and rewrite the page. It never adds to the log.
- **The whole log is read on every command.** That is fine at this size (24 bytes per change), but the work grows with the log. Checkpoints are deferred (DECISIONS D3).

## d. On-disk layout

All numbers are 32-bit unsigned, little-endian (lowest byte first), as stated in `src/ledger-bytes.ads`. The 1-based positions are the ones in the `.ads` comments. The 0-based offsets are what a hex editor or the test script uses.

### Log record: 24 bytes ([src/ledger-log_record.ads](../src/ledger-log_record.ads))

Record N starts at byte offset (N−1)·24 in `ledger.wal`.

| Bytes (1-based) | Offset (0-based) | Size | Field | Meaning |
|-----------------|------------------|------|-------|---------|
| 1–4   | 0–3   | 4 | Magic | The text `LGR1` (value `16#3152_474C#`, in the `.adb`) |
| 5–8   | 4–7   | 4 | LSN | Log sequence number: 1, 2, 3, … LSN 0 is invalid |
| 9     | 8     | 1 | Operation | 1 = insert, 2 = delete. Any other value is invalid |
| 10–12 | 9–11  | 3 | Reserved | Must be 0 |
| 13–16 | 12–15 | 4 | Key | |
| 17–20 | 16–19 | 4 | Value | Always 0 for a delete |
| 21–24 | 20–23 | 4 | Checksum | Adler-32 of bytes 1–20 |

### Page: 272 bytes ([src/ledger-page.ads](../src/ledger-page.ads))

The `.ads` comment gives the order of the fields; the exact end positions (268, 269) follow from `Page_Size = 12 + 8 × 32 + 4` in the `.ads` and `Slot_Offset` in the `.adb`.

| Bytes (1-based) | Offset (0-based) | Size | Field | Meaning |
|-----------------|------------------|------|-------|---------|
| 1–4     | 0–3     | 4   | Magic | The text `LGP1` (value `16#3150_474C#`, in the `.adb`) |
| 5–8     | 4–7     | 4   | Page_LSN | LSN of the last log record applied to this page |
| 9–12    | 8–11    | 4   | Count | Slots in use, 0 to 32. More than 32 makes the page invalid |
| 13–268  | 12–267  | 256 | Slots | 32 slots of 8 bytes: key (4) then value (4). Slot i's key starts at byte 13 + (i−1)·8. Slots 1 to Count are in use, in no particular order. Unused slots are written as zeros but Decode does not check them |
| 269–272 | 268–271 | 4   | Checksum | Adler-32 of bytes 1–268 |

In plain words:
- Every log record has exactly the same size, so the program can find record number 5 by arithmetic, without reading records 1 to 4 first.
- Each record and the page end with a checksum: a number computed from all the other bytes. If even one byte is damaged, the checksum no longer matches and the program knows not to trust it.
- The page also records which log entry it is up to (Page_LSN). That is how recovery knows which log entries still need to be replayed.
- The magic text at the start (`LGR1`, `LGP1`) is a quick check that the file is really a Ledger file.

## What is proved and what is tested

- **Proved by GNATprove 16.1.0** (101 of 101 checks, 2026-11-20), and only in `Ledger.Bytes`, `Ledger.Log_Record` and `Ledger.Page`: no runtime errors (V1, V3), and the contracts V2, V4, V5, V7 and V8 listed in [VERIFICATION.md](VERIFICATION.md).
- **Not proved:** the engine, the recovery loop, the file layer and the command-line driver. The claim that recovery gives the right state after a crash rests on the 19 tests in `tests/crash_tests.ps1`, not on a proof. V6 (a log record decodes back to what was encoded) has no contract yet.
- **Assumed, not checked:** that `_commit` really puts data on the disk, and survives a power cut (DECISIONS D6, CRASH_POINTS "Known limits").

## Module ownership

To be filled in by the team.

| Module | Files | SPARK | Owner |
|--------|-------|-------|-------|
| `Ledger.Bytes` | `src/ledger-bytes.ads`, `.adb` | Yes (proved) | |
| `Ledger.Log_Record` | `src/ledger-log_record.ads`, `.adb` | Yes (proved) | |
| `Ledger.Page` | `src/ledger-page.ads`, `.adb` | Yes (proved) | |
| `Ledger.Engine` | `src/ledger-engine.ads`, `.adb` | No (tested) | |
| `Ledger.OS` | `src/ledger-os.ads`, `.adb` | No (tested) | |
| `Ledger.Crash` | `src/ledger-crash.ads`, `.adb` | No (tested) | |
| `Ledger_Main` (CLI) | `src/ledger_main.adb` | No (tested) | |
| Crash tests | `tests/crash_tests.ps1` | — | |
| Demo script | `demo/demo.ps1` | — | |
