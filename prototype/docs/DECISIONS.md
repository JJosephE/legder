# Architecture decisions

Criteria used throughout:
- **(a)** fits one semester;
- **(b)** simple enough that the teammate who owns it can explain it at the demo;
- **(c)** amenable to GNATprove;
- **(d)** makes crash recovery testable;
- **(e)** adds no new dependencies.

D3, D4, D6, D7 and D8 were proposed by Claude during slice 1 and approved by the team in a call on 2026-11-20.

## D1. Toolchain: Alire (approved 2026-11-20)
- **Chosen:** Alire fetches the GNAT native compiler, GPRbuild and GNATprove for the project. One documented install gives the same versions on every machine (d, reproducibility).
- **Rejected:**
  - Installing GNAT, GPRbuild and GNATprove separately: three versions to keep matched by hand.
  - GNAT Studio bundles: tied to an IDE.

## D2. Overall shape: B-tree over fixed-size pages + write-ahead log
- **Chosen:** the CLAUDE.md default, kept.
- **Slice 1** has exactly one leaf page, so there are no splits and no internal nodes yet.

## D3. Recovery: redo-only WAL, the whole log kept (approved by the team 2026-11-20)
- **Chosen:**
  - The page is changed only after its log record is on disk.
  - Recovery replays every record whose LSN is newer than the page's LSN.
  - Because the full log is kept, a corrupt page can be rebuilt from LSN 1.
  - Criteria: simplest to explain and test (b, d).
- **Rejected:**
  - Undo/redo logging: needed only when uncommitted changes can reach the page, which our ordering never allows.
  - Shadow paging (copy-on-write, then switch a root pointer): no log, but an atomic root switch is harder to reason about on Windows and gives a weaker story for the demo.
  - Checkpoints and log truncation: deferred, because the log grows by 24 bytes per operation and that is fine at capstone scale.

## D4. Fixed-size records and page (approved by the team 2026-11-20)
- **Chosen:** a 24-byte log record and a 272-byte page holding 32 slots of 32-bit key and 32-bit value. Record N is always at offset (N-1)·24, and no lengths are parsed, which keeps the SPARK code free of variable bounds (c).
- **Rejected:**
  - Variable-length keys and values: needs length fields and a more complex torn-record check.
  - 4 KiB pages: only matter once there are many pages.

## D5. Crash injection: `--crash-at=N` plus one external kill (approved 2026-11-20)
- **Chosen:** a deterministic exit at named points (d), plus a `Stop-Process -Force` test so we are not relying only on self-inflicted exits.
- **Rejected:**
  - External kill only: timing-dependent, so it cannot reliably hit CP2 or CP3.
  - Debugger breakpoints: hard to automate.

## D6. Forcing data to disk: raw descriptors + `_commit` (approved by the team 2026-11-20)
- **Chosen:** `GNAT.OS_Lib` file descriptors, which have no user-space buffer, plus `_commit` from the Microsoft C runtime and `_chsize` to truncate. Both C functions are imported in [src/ledger-os.adb](../src/ledger-os.adb).
- **Rejected:**
  - `Ada.Streams.Stream_IO` with `Flush`: that only flushes the C library buffer and does not force data to disk.
  - Win32 `FlushFileBuffers` through a HANDLE: needs a HANDLE, not a C descriptor.
- **Consequence:** this code is Windows-only. A Linux build would swap `_commit` for `fsync` in one file.

## D7. Checksum: Adler-32, written by us (approved by the team 2026-11-20)
- **Chosen:** Adler-32. It is about ten lines, has no lookup table, and is easy to show free of runtime errors (b, c, e).
- **Rejected:**
  - CRC-32: stronger, but needs a 256-entry table or bit loops.
  - No checksum: CP2 torn records would be found only by length, and a torn page not at all.

## D8. Insert of an existing key overwrites its value (approved by the team 2026-11-20)
- **Chosen:** overwrite, the simplest rule that keeps one slot per key.
- **Rejected:** rejecting duplicate keys, which needs its own error path and tests.
- This is a meaning-of-the-operation decision for the Product Owner.

## D9. Slice-1 leaf is unsorted
- **Chosen:** linear search over at most 32 slots. It will become sorted when the B-tree core (splits, range scan) arrives.
- **Rejected:** a sorted leaf now, which means more code to prove before the end-to-end path exists.

## D10. How delete works Confirmed by team 11/20/2026
Proposed by Claude on 2026-11-20 while adding delete; needs the team's approval. The first point is a meaning-of-the-operation decision, like D8, so the Product Owner may want a say.
- **Chosen:**
  - **Deleting a missing key** prints `NOT FOUND` (exit 0) and **writes nothing to the log**. This is the same rule as a refused insert on a full page: refuse before logging.
  - **Removal:** the last used slot moves into the deleted slot, and the freed slot is cleared to zeros. The leaf is unsorted (D9), so order does not matter.
  - **Delete uses the same log-then-page routine and crash points as insert** (op code 2 in the 24-byte record; D4 is unchanged).
  - **New page rule `Unique_Keys`:** no key appears in two slots. Apply keeps it (proved), and Decode treats a page that breaks it as corrupt, so it is rebuilt from the log. Without it, "after delete the key is gone" cannot be proved, because a second copy could remain.
- **Rejected:**
  - Logging deletes of missing keys: the log grows and nothing on the page changes. It does not help recovery.
  - Shifting all later slots down one place: keeps insertion order, which nothing uses yet, and needs a loop with more to prove.
  - A "deleted" flag (tombstone) in the slot: the slot still takes space until a cleanup pass, which is extra code and extra crash cases.
  - Reporting a missing-key delete as an error (non-zero exit): it would make scripts treat "already gone" as failure. `get` also uses exit 0 with `NOT FOUND`.
- **Criteria:** (b) simple to explain, (c) provable, (d) the same crash points as insert.
