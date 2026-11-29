# Remet la démo « blocage du pipeline » dans l'état PRÊT À POUSSER (après une répétition).
#   powershell -ExecutionPolicy Bypass -File C:\Users\ayami\apim-workspace\deployment-docs\scripts\demo-reset.ps1
# 1) supprime demo-blocage en local et sur GitHub, 2) la recrée depuis develop à jour avec le commit
# « test: démo blocage pipeline » (un seul test Jest cassé), SANS la pousser, 3) revient sur develop.
$ErrorActionPreference = 'Stop'
$repo = 'C:\Users\ayami\apim-workspace\wso2-apim-app'
$test = 'ui-customization/tests/publisher/Footer.test.jsx'
$good = 'expect(screen.getByText(/Custom Branding/)).toBeInTheDocument();'
$bad  = 'expect(screen.getByText(/Marque Soutenance 2026/)).toBeInTheDocument(); // démo : texte attendu volontairement faux'

function Step($m) { Write-Host "==> $m" -ForegroundColor Cyan }
Set-Location $repo
if (git status --porcelain) { throw "Le dépôt a des modifications non commitées : nettoie-le avant le reset." }

Step 'Retour sur develop et mise à jour'
git checkout -q develop
git fetch -q origin --prune
git pull -q --ff-only origin develop

Step 'Suppression de demo-blocage (locale et distante)'
if (git branch --list demo-blocage) { git branch -q -D demo-blocage }
if (git ls-remote --heads origin demo-blocage) { git push -q origin --delete demo-blocage }

Step 'Recréation de demo-blocage avec le test cassé (non poussée)'
git checkout -q -b demo-blocage
$path = Join-Path $repo $test
$content = [IO.File]::ReadAllText($path)
if (-not $content.Contains($good)) { throw "Ligne attendue introuvable dans $test" }
[IO.File]::WriteAllText($path, $content.Replace($good, $bad), (New-Object Text.UTF8Encoding $false))
git add $test
git commit -q -m 'test: démo blocage pipeline'
git log --oneline -1

Step 'Retour sur develop'
git checkout -q develop
Write-Host "Prêt : demo-blocage existe en local, non poussée. Pour la démo : git push -u origin demo-blocage" -ForegroundColor Green
