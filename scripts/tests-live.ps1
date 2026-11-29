# Tests en direct (soutenance) : tests unitaires Jest + couverture, puis helm-unittest. Aucune installation.
#   powershell -ExecutionPolicy Bypass -File C:\Users\ayami\apim-workspace\deployment-docs\scripts\tests-live.ps1
$ErrorActionPreference = 'Continue'
$ui    = 'C:\Users\ayami\apim-workspace\wso2-apim-app\ui-customization'
$chart = 'C:\Users\ayami\apim-workspace\wso2-apim-helm\wso2-chart'
$sw = [Diagnostics.Stopwatch]::StartNew()

function Title($t) { Write-Host ''; Write-Host ('=' * 70) -ForegroundColor DarkCyan; Write-Host "  $t" -ForegroundColor Cyan; Write-Host ('=' * 70) -ForegroundColor DarkCyan }

if (-not (Test-Path "$ui\node_modules\.bin\jest.cmd")) { Write-Host "node_modules absent dans $ui : lancer 'npm ci' AVANT la soutenance." -ForegroundColor Red; exit 1 }

Title 'Bloc 1 — Tests unitaires Jest + React Testing Library (surcharges WSO2)'
Push-Location $ui
$jestOut = & "$ui\node_modules\.bin\jest.cmd" --ci --silent --coverage --coverageReporters=text-summary --verbose 2>&1 | Out-String
Pop-Location
$jestOut -split "`r?`n" | Where-Object { $_ -match '✓|✕|PASS|FAIL|Tests:|Lines\s*:' } | ForEach-Object {
    if ($_ -match '✕|FAIL') { Write-Host $_ -ForegroundColor Red }
    elseif ($_ -match 'Tests:|Lines') { Write-Host $_ -ForegroundColor Yellow }
    else { Write-Host $_ -ForegroundColor Green } }
$ut = [regex]::Match($jestOut, 'Tests:\s+(?:(\d+) failed, )?(\d+) passed, (\d+) total')
$cov = [regex]::Match($jestOut, 'Lines\s*:\s*([\d.]+)%').Groups[1].Value
$utPassed = $ut.Groups[2].Value; $utTotal = $ut.Groups[3].Value

Title 'Bloc 2 — Tests unitaires du chart Helm (helm-unittest)'
$helmOut = & helm unittest $chart 2>&1 | Out-String
$helmOut -split "`r?`n" | Where-Object { $_ -match 'PASS|FAIL|Tests:|- ' } | ForEach-Object {
    if ($_ -match 'FAIL') { Write-Host $_ -ForegroundColor Red }
    elseif ($_ -match 'Tests:') { Write-Host $_ -ForegroundColor Yellow }
    else { Write-Host $_ -ForegroundColor Green } }
$ht = [regex]::Match($helmOut, 'Tests:\s+(?:(\d+) failed, )?(?:\d+ errored, )?(\d+) passed, (\d+) total')
$hPassed = $ht.Groups[2].Value; $hTotal = $ht.Groups[3].Value

$sw.Stop()
Title 'Récapitulatif'
$ok = ($utPassed -eq $utTotal) -and ($hPassed -eq $hTotal) -and $utTotal -and $hTotal
$color = if ($ok) { 'Green' } else { 'Red' }
Write-Host ("  Unitaires {0}/{1} — Helm {2}/{3} — couverture {4} %" -f $utPassed, $utTotal, $hPassed, $hTotal, $cov) -ForegroundColor $color
Write-Host ("  Durée totale : {0:N1} s" -f $sw.Elapsed.TotalSeconds) -ForegroundColor Gray
if (-not $ok) { exit 1 }
