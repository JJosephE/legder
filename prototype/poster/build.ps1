# Builds Ledger_Poster_36x48.pdf (and a preview PNG) from poster.html using Edge.
# Run: powershell -ExecutionPolicy Bypass -File poster\build.ps1
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
$html = 'file:///' + (Join-Path $PSScriptRoot 'poster.html').Replace('\','/').Replace(' ','%20')
$pdf  = Join-Path $PSScriptRoot 'Ledger_Poster_36x48.pdf'
$png  = Join-Path $PSScriptRoot 'preview.png'
$prof = Join-Path $env:TEMP 'ledger-poster-edge'
foreach ($f in $pdf, $png) { if (Test-Path $f) { Remove-Item $f } }
$common = @('--headless=new', '--disable-gpu', "--user-data-dir=$prof")
Start-Process $edge -Wait -ArgumentList ($common + @('--no-pdf-header-footer', "--print-to-pdf=`"$pdf`"", $html))
Start-Process $edge -Wait -ArgumentList ($common + @('--hide-scrollbars', '--window-size=3456,4608', "--screenshot=`"$png`"", $html))
Get-Item $pdf, $png | Select-Object Name, Length
