# CLAUDE.md: Ledger

Read this file first, every session. Items marked **[CONFIRM]** are team decisions not yet recorded. Ask me before assuming them.

## What this project is

Ledger is a crash-safe storage engine written in Ada/SPARK, built for a university capstone (FIU, CS track). The goal is a small storage engine whose durability and crash recovery can be tested and, where feasible, formally proven with GNATprove. "Provable and testable", not "seems to work".

The original project is year-long. The Product Owner (Olivier) told us to cut it to what fits one semester. **Keep the scope small. Do not add features that are not on the scope list below.**

## Scope

Proposed in-scope operations (a small set of B-tree operations, around four):
1. Insert a key/value pair
2. Look up a key
3. Delete a key
4. Iterate / range-scan keys (cut this first if time runs short)

Core guarantee: after a crash at any defined crash point, restart + recovery lands in a correct, expected state (every committed operation present, no partial operation visible).

Out of scope unless I say otherwise: concurrency, networking, SQL, compression, multi-file storage, performance tuning.

## Architecture 

Proposed default, to be confirmed or replaced:
- B-tree over fixed-size pages in a single file
- Write-ahead log (WAL) for durability and recovery
- Modules: storage/page layer, WAL + recovery manager, B-tree core, a small CLI or test driver

If you think a different approach fits better, say so and give the trade-off. Every architecture choice goes in `docs/DECISIONS.md` with the alternatives rejected and the criterion used. A winner alone is not enough evidence for grading.

## Crash points 

Define a numbered list of crash points in `docs/CRASH_POINTS.md` (for example: before the log record is written, after the log record but before fsync, after fsync but before the page write, mid page write, after page write but before checkpoint). Each crash point needs a test that kills the process there, restarts, runs recovery, and asserts the expected state.

## Verification

- Use GNATprove on the core modules. Start with absence of runtime errors (bounds, overflow), then add contracts for key invariants.
- Record honestly what is proven, what is not, and why, in `docs/VERIFICATION.md`.
- Never write or imply "proven correct" beyond what GNATprove actually discharged.

## Working rules

1. **Small slices.** Get one thin end-to-end path working first (log one operation, kill, restart, recover), then widen.
2. **Explain as you go.** Four teammates must each be able to explain the code they own at the final demo. After each change, summarize what you did and why in plain language. Prefer simple, readable code over clever code.
3. **No new dependencies, snippets, or external sources without telling me first.** Log every one in `docs/THIRD_PARTY.md` (item, version, source, licence). Do not guess licences; tell me where to look them up.
4. **No invented references.** Never cite a paper, book, or doc you have not been given or cannot open. If you are unsure a source exists, say so.
5. **Data boundary.** Synthetic test data only. No personal, student, or third-party data, and nothing sent over the network.
6. **Reproducibility.** Keep `README.md` current with exact steps to build, run, crash, recover, and verify, so a teammate can do it on a clean machine. Do not assume tools are installed: check first, and tell me what to install.
7. **Tests with every feature.** No feature is done until its tests (including crash tests) run.
8. **Disclose AI assistance.** Claude Code is part of how this is built. Keep that visible in the docs.
9. **Ask before big or irreversible actions** (deleting files, restructuring the repo, rewriting history).

## Environment

- Toolchain: GNAT native + GNATprove, installed through Alire (decided 2026-11-20). Installed 2026-11-20: Alire 2.1.1 at `C:\Program Files\Alire\bin` (added to user PATH by hand), gnat_native 16.1.0, gprbuild 26.0.1. GNATprove 16.1.0 added via `alr with gnatprove` (2026-11-20). Versions are in `docs/THIRD_PARTY.md`.
- Build tool: Alire (`alr build`), which drives GPRbuild with `ledger.gpr`.
- OS: Windows 11 Home (build 26300). Disk-flush code is Windows-only (`docs/DECISIONS.md` D6).

## Repo layout (proposed)

```
src/            Ada/SPARK source
tests/          unit + crash-point tests
docs/           DECISIONS.md, CRASH_POINTS.md, VERIFICATION.md, THIRD_PARTY.md, requirements/design
README.md       build/run/crash/recover/verify steps
CLAUDE.md       this file
```

## Course deliverables to keep in mind

Each sprint produces evidence for the CS track: requirements and design documentation, architecture decision with rejected alternatives, verification results, reproducibility, and a final demo (normal operation, forced crash, recovery, proof results). Requirements and design docs from Sprint 2 are still to be finished, so keep `docs/` current as you build.

## Current status

Update this section at the end of every session.
- Done (2026-11-20): git init; slice-1 code written (insert/get/recover, WAL + single leaf page, crash points CP1–CP5), test script, docs. **Not compiled, tested or proven** — no toolchain.
- Done (2026-11-20): Alire + GNAT installed; `alr build` clean (no warnings); `tests/crash_tests.ps1` 10/10 pass on PowerShell 5.1 and 7.
- Done (2026-11-20): GNATprove 16.1.0: 86/86 checks proved in Bytes, Log_Record, Page (after fixing 3 issues in `Ledger.Bytes`). Engine/OS/CLI not in SPARK, tested only. Branch renamed to `main`.
- Done (2026-11-20): team approved D3, D4, D6, D7, D8 in `docs/DECISIONS.md` (edited by a team member).
- Done (2026-11-20): first commit `dadc6a9` on `main` (author Justin Joseph).
- Done (2026-11-20, uncommitted): delete (op code 2, shared `Log_Then_Apply` with CP1–CP5, `Unique_Keys` page rule). 19/19 tests, 101/101 checks proved. New decision D10 is marked [CONFIRM].
- Done (2026-11-20, uncommitted): Claude drafted `docs/REQUIREMENTS.md` (FR1–FR29, NFR1–NFR8, traceability table) and `docs/DESIGN.md` (4 Mermaid diagrams, layout tables, empty Module ownership table). No code or tests changed; 19/19 tests re-run and passing. Team review pending; Sprint 2 template question open.
- Done (2026-11-20): team confirmed D10. Demo script `demo/demo.ps1` added (decodes the log/page files in PowerShell; no `inspect` command added to ledger.exe). Delete + demo committed, Sprint 2 drafts committed separately.
- Done (2026-11-30 to 2026-12-02): showcase poster in `poster/`. The first version used another team's slides (B-tree, 138 tests); the user confirmed that work is not ours, so the poster was rebuilt from this repo's own results only. Site title: "Ledger — a crash-safe storage engine you can prove correct", Team C. Team: Justin Joseph, Jaeden Bowen, Samir Haque, George Osvaldo Lebron III.
- Course plan (seed `plan_fall_2026.md`) supersedes this file's scope: B-tree is out of scope; real target is the seed in the fork `github.com/JJosephE/legder`. This prototype is being added there under `prototype/`.
- Next: final presentation 2026-12-04 (poster printed by the team at Quality Prints). Do not reuse the other team's slides.
