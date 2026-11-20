# Ledger demo: step-by-step walk-through of normal operation, crashes and
# recovery, showing what is actually on disk after every step.
#
# Run from the repo root after `alr build`:
#     powershell -ExecutionPolicy Bypass -File demo\demo.ps1
# Press Enter to advance each step. -NoPause runs straight through.
#
# The script only runs bin\ledger.exe and reads the two files it writes.
# It decodes them here, in PowerShell, using the layouts documented in
# src\ledger-log_record.ads and src\ledger-page.ads. Work folder: demo\work\.
param([switch]$NoPause)

$ErrorActionPreference = 'Stop'
$Exe  = (Resolve-Path (Join-Path $PSScriptRoot '..\bin\ledger.exe')).Path
$Work = Join-Path $PSScriptRoot 'work'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

# ---------- helpers ----------------------------------------------------------

function Get-Adler32([byte[]]$B, [int]$Count) {
    $a = 1; $s = 0
    for ($i = 0; $i -lt $Count; $i++) { $a = ($a + $B[$i]) % 65521; $s = ($s + $a) % 65521 }
    return [uint32]($s * 65536 + $a)
}
function U32([byte[]]$B, [int]$At) { [BitConverter]::ToUInt32($B, $At) }

function Step([string]$Title, [string[]]$Explain) {
    Write-Host ''
    Write-Host ('=' * 72) -ForegroundColor DarkGray
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host ('=' * 72) -ForegroundColor DarkGray
    foreach ($line in $Explain) { Write-Host "  $line" -ForegroundColor Gray }
    Write-Host ''
}

function Pause-Demo {
    if (-not $NoPause) { [void](Read-Host '  [Enter] next step') }
}

function Run([string[]]$CmdArgs) {
    Write-Host "  > ledger $($CmdArgs -join ' ')" -ForegroundColor Yellow
    $out  = & $Exe @CmdArgs 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    if ($code -eq 99) {
        Write-Host '    *** PROCESS CRASHED (killed at the crash point, no cleanup) ***' -ForegroundColor Red
    } elseif ($text) {
        Write-Host "    $text" -ForegroundColor White
    }
}

# Draws the log file and the page file side by side.
# $Mark = key to highlight in green (just changed) ; $Missing = text shown in
# red under the page (something the log has but the page does not).
function Show-Disk([string]$Mark = '', [string]$Missing = '') {
    $left = @(); $right = @()

    # ----- log -----
    $left += 'LOG  (ledger.wal)'
    $left += 'LSN  op      key  value  check'
    $logPath = Join-Path $Work 'ledger.wal'
    if (Test-Path $logPath) {
        $b = [IO.File]::ReadAllBytes($logPath)
        $n = [math]::Floor($b.Length / 24)
        for ($r = 0; $r -lt $n; $r++) {
            $rec = [byte[]]$b[($r * 24)..($r * 24 + 23)]
            $ok  = (U32 $rec 20) -eq (Get-Adler32 $rec 20)
            $op  = switch ($rec[8]) { 1 { 'insert' } 2 { 'delete' } default { '?' } }
            $val = if ($rec[8] -eq 2) { '-' } else { "$(U32 $rec 16)" }
            $left += ('{0,-4} {1,-7} {2,-4} {3,-6} {4}' -f (U32 $rec 4), $op, (U32 $rec 12), $val, $(if ($ok) { 'OK' } else { 'BAD' }))
        }
        $tail = $b.Length % 24
        if ($tail -gt 0) { $left += "!! TORN: $tail stray bytes (half a record)" }
        if ($b.Length -eq 0) { $left += '(empty)' }
    } else { $left += '(no file yet)' }

    # ----- page -----
    $pagePath = Join-Path $Work 'ledger.page'
    if (Test-Path $pagePath) {
        $p = [IO.File]::ReadAllBytes($pagePath)
        if ($p.Length -eq 272) {
            $ok = (U32 $p 268) -eq (Get-Adler32 $p 268)
            $right += "PAGE (ledger.page)   page LSN = $(U32 $p 4)"
            $right += "checksum: $(if ($ok) { 'OK' } else { 'BAD - page is damaged' })"
            $right += 'slot  key  value'
            $count = U32 $p 8
            if ($count -gt 32) { $count = 0 }
            for ($i = 0; $i -lt $count; $i++) {
                $right += ('{0,-5} {1,-4} {2}' -f ($i + 1), (U32 $p (12 + 8 * $i)), (U32 $p (16 + 8 * $i)))
            }
            if ($count -eq 0) { $right += '(no keys)' }
        } else {
            $right += 'PAGE (ledger.page)'
            $right += "wrong size: $($p.Length) bytes"
        }
    } else { $right += 'PAGE (ledger.page)'; $right += '(no file yet)' }
    if ($Missing) { $right += $Missing }

    $rows = [math]::Max($left.Count, $right.Count)
    for ($i = 0; $i -lt $rows; $i++) {
        $l = if ($i -lt $left.Count)  { $left[$i] }  else { '' }
        $r = if ($i -lt $right.Count) { $right[$i] } else { '' }
        Write-Host '  ' -NoNewline
        Write-Host ('{0,-40}' -f $l) -NoNewline -ForegroundColor (Get-Colour $l $Mark $i)
        Write-Host '| ' -NoNewline -ForegroundColor DarkGray
        Write-Host $r -ForegroundColor (Get-Colour $r $Mark $i -Page)
    }
    Write-Host ''
}

function Get-Colour([string]$Line, [string]$Mark, [int]$Row, [switch]$Page) {
    if ($Row -le 1 -or ($Page -and $Row -le 2)) {
        if ($Line -match 'BAD') { return 'Red' }
        return 'DarkCyan'
    }
    if ($Line -match '^!!|BAD|missing') { return 'Red' }
    if ($Mark) {
        if ($Page -and $Line -match "^\d+\s+$Mark\s") { return 'Green' }
        if (-not $Page -and $Line -match "^\d+\s+\w+\s+$Mark\s") { return 'Green' }
    }
    return 'White'
}

# ---------- the demo ---------------------------------------------------------

if (Test-Path $Work) { Remove-Item -Recurse -Force $Work }
New-Item -ItemType Directory -Force $Work | Out-Null
Push-Location $Work
try {

Step 'LEDGER: a crash-safe storage engine' @(
    'Two files on disk:',
    '  LOG  = every change, in order, written FIRST and forced to disk',
    '  PAGE = the current key/value table, updated SECOND',
    'Rule: the page is never changed before its log record is safely on disk.',
    'So after any crash, the log can always repair the page.')
Show-Disk
Pause-Demo

Step '1. Normal operation: insert three keys' @(
    'Each insert adds one log record, then updates the page.')
Run @('insert', '1', '100')
Run @('insert', '2', '200')
Run @('insert', '3', '300')
Run @('get', '2')
Show-Disk
Pause-Demo

Step '2. Delete key 2' @(
    'Delete is logged exactly like insert. Key 3 moves into the freed slot.')
Run @('delete', '2')
Run @('get', '2')
Show-Disk
Pause-Demo

Step '3. CRASH after the log is on disk, before the page is updated (CP4)' @(
    'We insert key 4 and kill the process half-way through.',
    'Watch: the LOG has key 4, the PAGE does not. The two files disagree.')
Run @('insert', '4', '400', '--crash-at=4')
Show-Disk -Mark '4' -Missing '!! key 4 missing from page'
Pause-Demo

Step '4. Restart and RECOVER' @(
    'Recovery replays every log record newer than the page LSN.',
    'Key 4 was committed to the log, so it must come back.')
Run @('recover')
Run @('get', '4')
Show-Disk -Mark '4'
Pause-Demo

Step '5. CRASH in the middle of writing a log record (CP2)' @(
    'We insert key 5 and the process dies after writing 12 of 24 bytes.',
    'The insert never finished, so it must NOT appear after recovery.')
Run @('insert', '5', '500', '--crash-at=2')
Show-Disk
Pause-Demo

Step '6. RECOVER: torn record detected and cut off' @(
    'The half record fails its checksum, so recovery removes it.',
    'Key 5 is absent, and everything committed before it is untouched.')
Run @('recover')
Run @('get', '5')
Show-Disk
Pause-Demo

Step '7. Damage the page file on purpose' @(
    'Flip one byte in the page, as a torn page write or bad disk could.',
    'The page checksum no longer matches.')
$pagePath = Join-Path $Work 'ledger.page'
$bytes = [IO.File]::ReadAllBytes($pagePath)
$bytes[20] = $bytes[20] -bxor 0xFF
[IO.File]::WriteAllBytes($pagePath, $bytes)
Write-Host '  (one byte of ledger.page flipped)' -ForegroundColor Yellow
Show-Disk
Pause-Demo

Step '8. RECOVER: page rebuilt from the full log' @(
    'Because the whole log is kept, the page is rebuilt from LSN 1.')
Run @('recover')
Run @('get', '1'); Run @('get', '2'); Run @('get', '3'); Run @('get', '4')
Show-Disk
Pause-Demo

Step '9. What is proven, and what is tested' @(
    'GNATprove (SPARK) mathematically checks the format and page code:',
    '  no overflow / out-of-bounds, delete really removes the key,',
    '  no key is ever stored twice. Results from the last proof run:')
$out = Join-Path $Repo 'obj\gnatprove\gnatprove.out'
if (Test-Path $out) {
    Get-Content $out | Select-String '^(SPARK Analysis|Run-time|Assertions|Functional|Initialization|Termination|Total)' |
        ForEach-Object { Write-Host "    $($_.Line)" -ForegroundColor White }
} else {
    Write-Host '    (no proof results yet: run  alr exec -- gnatprove -P ledger.gpr --level=2)' -ForegroundColor Red
}
Write-Host ''
Write-Host '  Recovery itself (the engine) is NOT proven. It is checked by 19 automated' -ForegroundColor Gray
Write-Host '  crash tests:  powershell -ExecutionPolicy Bypass -File tests\crash_tests.ps1' -ForegroundColor Gray
Write-Host ''
Write-Host '  End of demo.' -ForegroundColor Cyan

} finally {
    Pop-Location
}
