# Ledger slice-1 tests: normal operation + every crash point in
# docs/CRASH_POINTS.md. Run from the repo root after `alr build`:
#     powershell -ExecutionPolicy Bypass -File tests\crash_tests.ps1
# Each test runs in its own fresh folder under tests\work\ (git-ignored).
param([string]$Exe = (Join-Path $PSScriptRoot '..\bin\ledger.exe'))

$ErrorActionPreference = 'Stop'
$Exe  = (Resolve-Path $Exe).Path
$Root = Join-Path $PSScriptRoot 'work'
$RecordSize = 24

function New-WorkDir([string]$Name) {
    $d = Join-Path $Root $Name
    if (Test-Path $d) { Remove-Item -Recurse -Force $d }
    New-Item -ItemType Directory -Force $d | Out-Null
    Set-Location $d
}

function Invoke-Ledger {
    $out  = & $Exe @args
    $code = $LASTEXITCODE
    [pscustomobject]@{ Code = $code; Out = (($out | Out-String).Trim()) }
}

function Assert-Equal($Actual, $Expected, [string]$What) {
    if ("$Actual" -ne "$Expected") {
        throw "$What : expected '$Expected', got '$Actual'"
    }
}

function Assert-Ledger([string[]]$CmdArgs, [int]$Code, [string]$Out) {
    $r = Invoke-Ledger @CmdArgs
    Assert-Equal $r.Code $Code "exit code of 'ledger $CmdArgs'"
    if ($Out) { Assert-Equal $r.Out $Out "output of 'ledger $CmdArgs'" }
}

function Log-Length { (Get-Item 'ledger.wal').Length }

# One crash-point test: committed key 1, crash while inserting key 2,
# recover, check, recover again (must change nothing), then insert key 3.
function Test-CrashPoint([int]$Point, [bool]$Key2Survives) {
    New-WorkDir "cp$Point"
    Assert-Ledger @('insert', '1', '100') 0 'OK'
    Assert-Ledger @('insert', '2', '200', "--crash-at=$Point") 99

    $r = Invoke-Ledger recover
    Assert-Equal $r.Code 0 'recover exit code'
    Assert-Ledger @('get', '1') 0 'FOUND 100'
    if ($Key2Survives) {
        Assert-Ledger @('get', '2') 0 'FOUND 200'
        $records = 2
    } else {
        Assert-Ledger @('get', '2') 0 'NOT FOUND'
        $records = 1
    }
    Assert-Equal (Log-Length) ($records * $RecordSize) 'log length after recovery'
    Assert-Ledger @('recover') 0 "RECOVERED records=$records applied=0 truncated_bytes=0 page=page_ok"

    Assert-Ledger @('insert', '3', '300') 0 'OK'
    Assert-Ledger @('get', '3') 0 'FOUND 300'
    Assert-Equal (Log-Length) (($records + 1) * $RecordSize) 'log length after next insert'
}

$Tests = [ordered]@{
    'normal: insert, get, overwrite, missing key' = {
        New-WorkDir 'normal'
        Assert-Ledger @('get', '7') 0 'NOT FOUND'
        Assert-Ledger @('insert', '7', '70') 0 'OK'
        Assert-Ledger @('get', '7') 0 'FOUND 70'
        Assert-Ledger @('insert', '7', '71') 0 'OK'
        Assert-Ledger @('get', '7') 0 'FOUND 71'
        Assert-Ledger @('recover') 0 'RECOVERED records=2 applied=0 truncated_bytes=0 page=page_ok'
    }
    'page full: 33rd key refused, nothing logged' = {
        New-WorkDir 'full'
        for ($k = 1; $k -le 32; $k++) { Assert-Ledger @('insert', "$k", "$k") 0 'OK' }
        Assert-Ledger @('insert', '33', '33') 3 'PAGE FULL'
        Assert-Equal (Log-Length) (32 * $RecordSize) 'log length'
        Assert-Ledger @('insert', '5', '55') 0 'OK'   # overwrite still allowed
    }
    'bad arguments rejected' = {
        New-WorkDir 'usage'
        Assert-Ledger @('insert', 'x', '1') 2
        Assert-Ledger @('insert', '1', '1', '--crash-at=9') 2
        Assert-Ledger @('frobnicate') 2
    }
    'CP1 before log write'           = { Test-CrashPoint 1 $false }
    'CP2 half a log record written'  = { Test-CrashPoint 2 $false }
    'CP3 log written, not committed' = { Test-CrashPoint 3 $true }
    'CP4 log committed, no page'     = { Test-CrashPoint 4 $true }
    'CP5 page written'               = { Test-CrashPoint 5 $true }
    'corrupt page rebuilt from log' = {
        New-WorkDir 'torn-page'
        Assert-Ledger @('insert', '1', '100') 0 'OK'
        Assert-Ledger @('insert', '2', '200') 0 'OK'
        $bytes = [IO.File]::ReadAllBytes((Join-Path (Get-Location) 'ledger.page'))
        $bytes[20] = $bytes[20] -bxor 0xFF
        [IO.File]::WriteAllBytes((Join-Path (Get-Location) 'ledger.page'), $bytes)
        Assert-Ledger @('recover') 0 'RECOVERED records=2 applied=2 truncated_bytes=0 page=page_rebuilt'
        Assert-Ledger @('get', '1') 0 'FOUND 100'
        Assert-Ledger @('get', '2') 0 'FOUND 200'
    }
    'external kill (Stop-Process -Force) at CP4' = {
        New-WorkDir 'kill'
        Assert-Ledger @('insert', '1', '100') 0 'OK'
        $p = Start-Process -FilePath $Exe -ArgumentList 'insert', '2', '200', '--pause-at=4' `
               -WorkingDirectory (Get-Location) -RedirectStandardOutput 'out.txt' `
               -NoNewWindow -PassThru
        $deadline = (Get-Date).AddSeconds(15)
        function Test-Paused {
            try { return [bool]((Get-Content 'out.txt' -Raw -ErrorAction Stop) -match 'PAUSED AT CP4') }
            catch { return $false }   # file not created yet, or still locked
        }
        while (-not (Test-Paused)) {
            if ((Get-Date) -gt $deadline) { Stop-Process -Id $p.Id -Force; throw 'never reached CP4' }
            Start-Sleep -Milliseconds 100
        }
        Stop-Process -Id $p.Id -Force
        $p.WaitForExit()
        Assert-Ledger @('recover') 0 'RECOVERED records=2 applied=1 truncated_bytes=0 page=page_ok'
        Assert-Ledger @('get', '2') 0 'FOUND 200'
    }
}

$start = Get-Location
$failed = 0
foreach ($name in $Tests.Keys) {
    try {
        & $Tests[$name]
        Write-Output "PASS  $name"
    } catch {
        $failed++
        Write-Output "FAIL  $name -- $($_.Exception.Message)"
    } finally {
        Set-Location $start
    }
}
Write-Output ''
Write-Output "$($Tests.Count - $failed) passed, $failed failed"
exit [int]($failed -ne 0)
