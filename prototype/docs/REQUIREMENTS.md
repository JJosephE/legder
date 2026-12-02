# Requirements

**Status:** Sprint 2 draft, 2026-11-20. Drafted by Claude (AI assistant, through Claude Code) from the code as it is on that date. The team still has to review it. Every requirement below describes what the code **does today**, not what is planned. Planned work is listed under "Out of scope and planned work" at the end.

How to read the numbers:
- **FR** = functional requirement (what the program does).
- **NFR** = non-functional requirement (how well, or under what limits).
- **CP1 to CP5** = the crash points defined in [CRASH_POINTS.md](CRASH_POINTS.md).
- **V1 to V8** = the proof goals in [VERIFICATION.md](VERIFICATION.md).
- Test names are the exact keys of `$Tests` in [tests/crash_tests.ps1](../tests/crash_tests.ps1).

Words used with a fixed meaning:
- **Command:** one run of `bin\ledger.exe` (`insert`, `delete`, `get` or `recover`).
- **Committed:** an insert or delete whose log record was forced to disk with `_commit`. In the code, that is everything that got past CP4.
- **State:** the set of key/value pairs that `get` reports.

## Functional requirements

### Operations

- **FR1.** `insert <key> <value>` with a key that is not stored, on a page with a free slot, prints `OK`, exits 0, and afterwards `get <key>` prints `FOUND <value>`.
- **FR2.** `insert <key> <value>` with a key that is already stored replaces its value, prints `OK`, and does not use a new slot (DECISIONS D8).
- **FR3.** `get <key>` prints `FOUND <value>` if the key is stored and `NOT FOUND` if it is not, and exits 0 in both cases.
- **FR4.** `delete <key>` with a stored key prints `DELETED`, exits 0, and afterwards `get <key>` prints `NOT FOUND` while every other key keeps its value.
- **FR5.** `delete <key>` with a key that is not stored prints `NOT FOUND`, exits 0, and adds nothing to the log (DECISIONS D10, **not yet approved**).
- **FR6.** `insert` of a new key when all 32 slots are in use prints `PAGE FULL`, exits 3, and adds nothing to the log.
- **FR7.** After a `delete` on a full page, an insert of a new key succeeds.
- **FR8.** A command with a missing or non-numeric argument, an unknown command, an unknown option, or a crash point outside 1 to 5 prints a usage message and exits 2.

### Write path

- **FR9.** Each successful `insert` or `delete` adds exactly one 24-byte record to the log, with an LSN one higher than the previous record.
- **FR10.** The page file is written only after the operation's log record has been forced to disk (`_commit`) (write-ahead rule).
- **FR11.** `insert` and `delete` exit with an error (exit 2) instead of writing when the next LSN would overflow 32 bits.

### Recovery after a crash

These apply to both `insert` and `delete`. "Before the operation" means the state just before the command that crashed.

- **FR12 (CP1).** After a crash before any byte of the record is written, recovery gives the state before the operation, and the log holds only the earlier records.
- **FR13 (CP2).** After a crash with half a record (12 of 24 bytes) written, recovery gives the state before the operation and cuts the 12 bytes off the log.
- **FR14 (CP3).** After a crash with the whole record written but `_commit` not called, recovery gives the state with the operation applied. This holds only for a **process** crash; see NFR1.
- **FR15 (CP4).** After a crash with the record committed but the page not written, recovery replays the record, so the state has the operation applied.
- **FR16 (CP5).** After a crash with both files written, recovery gives the state with the operation applied exactly once.
- **FR17.** Killing the process from outside (`Stop-Process -Force`) at CP4 gives the same result as FR15.
- **FR18.** Running `recover` again after a recovery applies nothing and cuts nothing (`applied=0 truncated_bytes=0 page=page_ok`).
- **FR19.** After recovery from any of CP1 to CP5, a new `insert` or `delete` works and appends at the right place in the log.
- **FR20.** If the page file fails its checksum, recovery rebuilds the page from the whole log (LSN 1 onwards) and reports `page=page_rebuilt`.
- **FR21.** If the page file has a valid checksum but stores a key twice, recovery treats it as damaged and rebuilds it from the log (`Unique_Keys` rule, DECISIONS D10).
- **FR22.** If there is no page file, recovery starts from an empty page and reports `page=page_new`.
- **FR23.** Recovery stops at the first log record that is short, has the wrong magic number, fails its checksum, has an unknown operation code or non-zero reserved bytes, or does not have the next LSN, and cuts that record and everything after it off the log.
- **FR24.** Recovery exits with an error (exit 2) and writes nothing if the page's LSN is higher than the last valid log record's LSN.
- **FR25.** Recovery exits with an error (exit 2) if a logged insert does not fit on the page.
- **FR26.** Every command (`insert`, `delete`, `get`, `recover`) runs recovery first, so it always works on the recovered state.
- **FR27.** `recover` prints one line `RECOVERED records=<n> applied=<n> truncated_bytes=<n> page=<page_ok|page_new|page_rebuilt>`.

### Test support

- **FR28.** `--crash-at=N` (N from 1 to 5) on `insert` or `delete` makes the process exit with code 99 at crash point N, with no cleanup.
- **FR29.** `--pause-at=N` prints `PAUSED AT CP<N>` at crash point N and waits 60 seconds, then exits 98 if nobody killed it.

## Non-functional requirements

- **NFR1. Durability (process crash).** Once an `insert` or `delete` has printed its result, the change survives a crash of the process. A power loss or OS crash is **not** covered: no test can cut the power, so `_commit` reaching the disk is an assumption (CRASH_POINTS "Known limits", DECISIONS D6).
- **NFR2. One file pair.** All data lives in two files in the current directory: `ledger.wal` (log) and `ledger.page` (page).
- **NFR3. Fixed sizes.** Every log record is exactly 24 bytes and the page file is exactly 272 bytes, so record N always starts at byte (N−1)·24 (DECISIONS D4).
- **NFR4. Windows-only flush.** Forcing data to disk uses `_commit`, and truncating uses `_chsize`, from the Microsoft C runtime, so the program builds and runs on Windows only (DECISIONS D6).
- **NFR5. No runtime errors in the SPARK units.** GNATprove proves that `Ledger.Bytes`, `Ledger.Log_Record` and `Ledger.Page` cannot raise a runtime error (index out of range, overflow, range check, division by zero).
- **NFR6. Contracts in the SPARK units.** GNATprove proves the postconditions of `Put_U32`, `Apply`, `Find` and `Decode` (page) listed as V2, V4, V5, V7 and V8.
- **NFR7. Reproducible build.** On a Windows machine with only Alire installed, the steps in [README.md](../README.md) build the program (`alr build`) with the toolchain versions recorded in [THIRD_PARTY.md](THIRD_PARTY.md), run the tests and run the proof.
- **NFR8. No network and synthetic data only.** The program makes no network calls, and the tests and demo use only made-up keys and values (CLAUDE.md rule 5).

## Traceability

"Covered" means a passing test or a discharged proof gives evidence. "Partial" means some of the sentence is covered and the rest is not; the gap is stated. Test results are from a run of `tests\crash_tests.ps1` on 2026-11-20 (19 passed, 0 failed). Proof results are from `obj\gnatprove\gnatprove.out` of 2026-11-20 (101 of 101 checks proved). Proof applies **only** to the three SPARK units; the engine and recovery loop are **tested, not proven**.

| Req | Test(s) in `tests/crash_tests.ps1` | Proof goal(s) | Status |
|-----|-----------------------------------|---------------|--------|
| FR1 | `normal: insert, get, overwrite, missing key`; the five `CPn` tests (insert of key 3 at the end) | V4 (after Applied, the key is on the page) | Covered |
| FR2 | `normal: insert, get, overwrite, missing key`; `page full: 33rd key refused, nothing logged` (overwrite of key 5 on a full page) | V4 shows the key is present, **not** that the value is the new one | Covered by test; value not proved |
| FR3 | `normal: insert, get, overwrite, missing key` | V5 (Found exactly when the key is present). V5 does **not** prove the returned value is right | Covered by test; value not proved |
| FR4 | `delete: remove, missing key not logged, re-insert` | V7 (key absent after a delete) | Covered. "Other keys keep their value" is tested only, not proved |
| FR5 | `delete: remove, missing key not logged, re-insert` (log length unchanged) | — | Covered by test |
| FR6 | `page full: 33rd key refused, nothing logged` | V4 (Page_Full leaves the page unchanged) | Covered |
| FR7 | `delete frees a slot on a full page` | — | Covered by test |
| FR8 | `bad arguments rejected` | — | Partial: non-numeric key, `--crash-at=9`, `delete` with no key, unknown command are tested. An unknown option (e.g. `--foo`) and `get` with the wrong number of arguments are NOT YET COVERED |
| FR9 | All `CPn` and `delete CPn` tests and `delete: remove, …` check the log length is a multiple of 24 | — | Partial: length tested; the LSN value of each record is not checked by any test |
| FR10 | `CP4 log committed, no page`, `delete CP4 log committed, no page` show the log can hold a record the page does not | — | Partial: shows the order at one point only. The ordering is in `Log_Then_Apply` and is not proved |
| FR11 | — | — | NOT YET COVERED |
| FR12 | `CP1 before log write`, `delete CP1 before log write` | — | Covered by test |
| FR13 | `CP2 half a log record written`, `delete CP2 half a log record written` | — | Covered by test |
| FR14 | `CP3 log written, not committed`, `delete CP3 log written, not committed` | — | Covered by test (process crash only; see NFR1) |
| FR15 | `CP4 log committed, no page`, `delete CP4 log committed, no page` | — | Covered by test |
| FR16 | `CP5 page written`, `delete CP5 page written` | V4 (Already_Applied leaves the page unchanged) | Covered |
| FR17 | `external kill (Stop-Process -Force) at CP4` | — | Covered by test (insert only; no external-kill test for delete) |
| FR18 | All `CPn` and `delete CPn` tests (second `recover`); `normal: …`; `delete: …` | V4 (Already_Applied) | Covered |
| FR19 | All `CPn` tests (insert key 3) and `delete CPn` tests (delete key 1) | — | Covered by test |
| FR20 | `corrupt page rebuilt from log`, `corrupt page with a delete rebuilt from log` | — | Covered by test |
| FR21 | `page with a key stored twice rejected and rebuilt` | V8 (every page Decode accepts has unique keys) | Covered |
| FR22 | — (every test starts in an empty folder, so this path runs, but no test checks `page=page_new`) | — | NOT YET COVERED |
| FR23 | `CP2 …` and `delete CP2 …` (short record only) | — | Partial: only the short-record case is tested. Wrong magic, bad checksum on a full-length record, unknown op code, non-zero reserved bytes and an out-of-order LSN are NOT YET COVERED |
| FR24 | — | — | NOT YET COVERED |
| FR25 | — | — | NOT YET COVERED |
| FR26 | — (every crash test runs `recover` explicitly before checking, so recovery inside `insert`/`delete`/`get` is exercised but its effect is never checked on its own) | — | NOT YET COVERED |
| FR27 | Most tests assert the exact `RECOVERED …` line | — | Covered by test (`page_new` value: see FR22) |
| FR28 | All `CPn` and `delete CPn` tests assert exit code 99 | — | Covered by test |
| FR29 | `external kill (Stop-Process -Force) at CP4` (waits for `PAUSED AT CP4`) | — | Partial: exit 98 when not killed is NOT YET COVERED |
| NFR1 | CP4, CP5 and external-kill tests (process crash only) | — | Partial: power loss / OS crash NOT YET COVERED |
| NFR2 | All tests read `ledger.wal` and/or `ledger.page` by name | — | Partial: no test checks that no other file is created |
| NFR3 | Log-length checks in the crash tests (multiples of 24); the forged-page test relies on the 272-byte layout | V1 (all byte positions in bounds) | Covered |
| NFR4 | — (tests are run on Windows only) | — | NOT YET COVERED by test or proof. Evidence is the code in `src/ledger-os.adb` and DECISIONS D6 |
| NFR5 | — | V1, V3 | Covered by proof (101/101 checks, three SPARK units only) |
| NFR6 | — | V2, V4, V5, V7, V8. V6 (log-record round trip) has no contract yet | Partial: V6 NOT YET COVERED |
| NFR7 | — | — | NOT YET COVERED by a test. Evidence: build record in VERIFICATION.md on one machine. Not yet repeated on a second, clean machine |
| NFR8 | — | — | NOT YET COVERED by test or proof. Evidence is reading the code: no network calls in `src/` |

### Gaps found while writing this

The NOT YET COVERED and Partial rows above are the list of missing tests. The most useful ones to add, in order:
1. FR23: a full-length log record with a bad checksum, and an out-of-order LSN (the checksum on log records is never tested today; CP2 is caught by length).
2. FR26: crash, then `get` with no `recover` first.
3. FR22 and FR24: `recover` in an empty folder, and a page whose LSN is ahead of the log.

## Out of scope and planned work

**Out of scope** (from CLAUDE.md, unless the team decides otherwise):
- concurrency
- networking
- SQL
- compression
- multi-file storage
- performance tuning

**Planned, not done:**
- **B-tree splits** (more than one page, internal nodes, new crash points in the middle of a split). Today there is exactly one leaf page of 32 slots, so Ledger is **not yet a B-tree**.
- **Range scan / iterate keys.** Cut first if time runs short.

**Deferred by decision** (DECISIONS D3): checkpoints and log truncation. The log grows by 24 bytes per operation.

**Known testing limits** (CRASH_POINTS "Known limits"): no crash point in the middle of a page write, no power-loss test, and only damage at the end of the log is handled.
