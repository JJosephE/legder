# Crash points (insert and delete)

Order of work for every write (insert or delete): append a log record → force the log to disk (`_commit`) → update the page → force the page to disk. Both operations go through the same routine, `Log_Then_Apply`, so they share the same five crash points. A crash point is a numbered `Crash.Reached (N)` call in [src/ledger-engine.adb](../src/ledger-engine.adb). `--crash-at=N` makes the process exit at that call (code 99) with no cleanup.

## Insert

Every test in [tests/crash_tests.ps1](../tests/crash_tests.ps1) commits key 1, crashes while inserting key 2, runs `recover`, and checks:
- key 1 is present;
- key 2 is present or absent, as the table says;
- the log is exactly N whole records long;
- running `recover` a second time applies nothing;
- a new insert works afterwards.

| CP | Where | Files on disk at the crash | Expected after recovery | Test |
|----|-------|----------------------------|-------------------------|------|
| 1 | Before any byte of the record is written | Log: key 1 only | Key 2 absent | `CP1 before log write` |
| 2 | 12 of the record's 24 bytes written | Log ends in a half record | Key 2 absent; the 12 torn bytes are cut off | `CP2 half a log record written` |
| 3 | Whole record written, `_commit` not called | Log has key 2, not forced to disk | Key 2 present (see limit below) | `CP3 log written, not committed` |
| 4 | Log forced to disk, page not written | Page is missing key 2 | Key 2 present, replayed from the log | `CP4 log committed, no page` and the external-kill test |
| 5 | Page written and forced to disk | Both files complete | Key 2 present, not applied twice | `CP5 page written` |

## Delete

Each test commits keys 1 and 2, crashes while deleting key 2, runs `recover`, and checks the same things as for insert. Afterwards it deletes key 1, so a normal delete also works after recovery.

| CP | Files on disk at the crash | Expected after recovery | Test |
|----|----------------------------|-------------------------|------|
| 1 | Log: two inserts only | Key 2 **still present** (the delete never happened) | `delete CP1 before log write` |
| 2 | Log ends in half a delete record | Key 2 still present; the torn bytes are cut off | `delete CP2 half a log record written` |
| 3 | Delete record written, `_commit` not called | Key 2 absent (same limit as insert CP3) | `delete CP3 log written, not committed` |
| 4 | Delete forced to disk, page still holds key 2 | Key 2 absent: the delete is replayed from the log | `delete CP4 log committed, no page` |
| 5 | Both files complete | Key 2 absent, delete not applied twice | `delete CP5 page written` |

A delete of a key that is not there is refused before anything is written. It never reaches CP1 and is never logged.

## Other recovery paths with tests

- **Corrupt or torn page.** A flipped byte makes the page checksum fail, so the page is rebuilt from the full log (`corrupt page rebuilt from log`). With a delete in the log, the rebuilt page correctly lacks the deleted key (`corrupt page with a delete rebuilt from log`).
- **Page with a key stored twice.** The test forges a page whose checksum is valid but whose slot 2 repeats slot 1's key. Decode rejects it (the `Unique_Keys` rule) and the page is rebuilt from the log (`page with a key stored twice rejected and rebuilt`).
- **External kill.** `--pause-at=4` waits at CP4 and the test runs `Stop-Process -Force`. This shows recovery does not depend on the crash being self-inflicted.

## Known limits (stated, not hidden)

- **Process crashes only.** If the process dies, data the OS has accepted is kept even when `_commit` was never called. So CP3 cannot show that `_commit` works. A real power-loss test would need a VM or a disk that can be cut off. This is not done.
- **Mid-page write is not injected yet.** The page's checksum and rebuild-from-log path are tested by corrupting the file instead.
- **Only the tail is assumed damaged.** Recovery stops at the first bad record and cuts off everything after it. Corruption in the middle of the log would therefore also drop later valid records. A crash cannot cause that, but a bad disk could.
