# Verification record

**Status (2026-11-20, delete added): compiled, tested, and the SPARK units proved.** GNATprove 16.1.0 proved all 101 checks in `Ledger.Bytes`, `Ledger.Log_Record` and `Ledger.Page`, with 0 unproved and 0 justified (suppressed by hand). This covers **only those three units**. The engine, OS layer and CLI are not in SPARK and are **not proven**; they are covered by tests only (see the SPARK boundary below). Results are recorded here only after they are actually run, with the command and the GNATprove version.

## Proof results

| Date | Command | GNATprove | Result |
|------|---------|-----------|--------|
| 2026-11-20, first run | `alr exec -- gnatprove -P ledger.gpr --level=2` | 16.1.0 (prover CVC5) | 3 checks unproved, all in `Ledger.Bytes` (see "Problems found by the prover") |
| 2026-11-20, after fix | same | same | **86 / 86 proved**: 8 initialization, 37 run-time checks, 8 assertions (loop invariants), 26 functional contracts, 7 termination. 0 justified, 0 unproved |
| 2026-11-20, delete added | same | same | **101 / 101 proved** on the first run, 0 justified, 0 unproved. Full table in `obj\gnatprove\gnatprove.out` |

The two "cannot unroll loop" lines in the output are informational, not failures. They say GNATprove used the loop invariants instead of unrolling the 32-iteration loops in `ledger-page.adb`.

### Problems found by the prover (first run) and how they were fixed

1. **Overflow in the precondition of `Get_U32` and `Put_U32`** (`ledger-bytes.ads`). The precondition computed `B'Last - 3`. For an empty array, `B'Last` can be any Integer, even close to `Integer'First`, so the subtraction itself could overflow. GNATprove gave that counterexample. **Fix:** the precondition now checks `B'Length >= 4` first.
2. **`Put_U32` postcondition not provable** ("reading back gives V"). `Get_U32` had its code only in the package body, which the prover cannot see from the spec. **Fix:** `Get_U32` is now an expression function in the spec, so its formula is visible. No behaviour changed; the build and all 10 tests still pass after the fix.

## Build and test results

| Date | What | Toolchain | Result |
|------|------|-----------|--------|
| 2026-11-20 | `alr build` | GNAT native 16.1.0, GPRbuild 26.0.1 (Alire 2.1.1) | Success; no warnings with `-gnatwa` |
| 2026-11-20 | `tests\crash_tests.ps1`, run under both Windows PowerShell 5.1 and PowerShell 7 | same | 10 passed, 0 failed (normal operation, page full, bad arguments, CP1–CP5, corrupt page, external kill at CP4) |
| 2026-11-20, delete added | `alr build`, then `tests\crash_tests.ps1` (PowerShell 5.1) | same | Build clean. 19 passed, 0 failed: the 10 above plus delete basics, delete on a full page, delete at CP1–CP5, corrupt page with a delete, and a forged page with a duplicate key |

## SPARK boundary

| Unit | SPARK_Mode | Why |
|------|-----------|-----|
| `Ledger.Bytes` | On | Pure byte arithmetic |
| `Ledger.Log_Record` | On | Record format: encode, decode, validate |
| `Ledger.Page` | On | Page format and the apply/find logic |
| `Ledger.OS` | Off | Calls the OS and C functions; outside what GNATprove can reason about |
| `Ledger.Crash` | Off | Test hook: process exit, delay |
| `Ledger.Engine`, `Ledger_Main` | Off | Use `Ledger.OS` and exceptions. Moving the recovery loop into SPARK is a later goal |

## Planned proof goals for slice 1

| # | Goal | Where | Status |
|---|------|-------|--------|
| V1 | No runtime errors (index, range, overflow, division) | Bytes, Log_Record, Page | **Proved** 2026-11-20 |
| V2 | `Put_U32` then `Get_U32` gives back the value, and other bytes are untouched | `Ledger.Bytes.Put_U32` Post | **Proved** 2026-11-20 (after the fix above) |
| V3 | Slot count never exceeds Capacity | Type `Slot_Count` (range 0..32), so it falls under V1 | **Proved** as part of V1 |
| V4 | `Apply` post: already-applied and page-full leave the page unchanged; applied sets Page_LSN and makes the key present | `Ledger.Page.Apply` Post | **Proved** 2026-11-20 |
| V5 | `Find` reports Found exactly when the key is present | `Ledger.Page.Find` Post | **Proved** 2026-11-20 |
| V7 | `Apply` of a delete: the key is **not** on the page afterwards, and Page_LSN is the record's LSN | `Ledger.Page.Apply` and `Apply_Delete` Post | **Proved** 2026-11-20 |
| V8 | No key is stored twice (`Unique_Keys`). Apply keeps it for both insert and delete; every page Decode accepts satisfies it | `Ledger.Page.Apply` Pre/Post, `Decode` Post | **Proved** 2026-11-20. The engine is not SPARK, so its calls to `Apply` are checked at run time (`-gnata`), not proved |
| V6 | `Decode (Encode (E))` gives back E, for insert and delete records | Not yet written as a contract. Covered only by the crash tests at run time | Next slice |

Command to run, from the README:

```
alr exec -- gnatprove -P ledger.gpr --level=2
```

## What tests (not proofs) cover

`tests/crash_tests.ps1` checks recovery after each crash point in `docs/CRASH_POINTS.md`. Passing tests are evidence, not proof. The limits of the process-kill model are listed in that file.

## What is *not* proven

- **Recovery as a whole is not proven.** The recovery loop (`Ledger.Engine`) and file I/O (`Ledger.OS`) are outside SPARK. The claim "after a crash, recovery gives the correct state" rests on the crash tests, not on GNATprove.
- **Round trip of the log record** (V6: `Decode (Encode (E)) = E`) has no contract yet.
- **Disk behaviour:** GNATprove cannot reason about whether `_commit` really reaches the disk. That is an assumption about Windows (DECISIONS D6).
