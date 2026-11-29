# Séquence 4 (soutenance) : état du déploiement Kubernetes + smoke test post-déploiement.
#   powershell -ExecutionPolicy Bypass -File C:\Users\ayami\apim-workspace\deployment-docs\scripts\demo-k8s.ps1
$ErrorActionPreference = 'Continue'
$bash    = 'C:\Program Files\Git\bin\bash.exe'
$smoke   = '/c/Users/ayami/apim-workspace/wso2-apim-app/scripts/smoke-k8s.sh'
$secrets = 'C:\Users\ayami\.apim-secrets\secrets.env'

function Title($t) { Write-Host ''; Write-Host "── $t " -ForegroundColor Cyan }

Title 'Pods et services (namespace apim)'
kubectl get pods,svc -n apim -o wide

Title 'Deployment WSO2 et StatefulSet MySQL'
kubectl get deploy,statefulset -n apim

Title 'Historique des déploiements WSO2 (chaque révision = un tag d''image poussé par GitOps)'
$dep = (kubectl get deploy -n apim -o name | Select-Object -First 1)
kubectl rollout history $dep -n apim
kubectl get $dep -n apim -o jsonpath='{.spec.template.spec.containers[0].image}'; Write-Host ''

Title 'Smoke test post-déploiement (via la Gateway https://am.wso2.com)'
# Le mot de passe est lu dans secrets.env et transmis par variable d'environnement : jamais affiché.
$pwdLine = Select-String -Path $secrets -Pattern '^WSO2_ADMIN_PASSWORD=' | Select-Object -First 1
$env:WSO2_ADMIN_PASSWORD = $pwdLine.Line.Substring('WSO2_ADMIN_PASSWORD='.Length)
$env:BASE_URL = 'https://am.wso2.com'
$out = & $bash -lc "sh $smoke" 2>&1 | Out-String
Remove-Item Env:WSO2_ADMIN_PASSWORD
if ($out -match '1/2 health OK') { Write-Host '  ✔ Santé OK      (/services/Version = 200)' -ForegroundColor Green } else { Write-Host '  ✘ Santé KO' -ForegroundColor Red }
if ($out -match '2/2 business OK') { Write-Host '  ✔ Appel métier OK (client OAuth DCR + jeton + liste des API Publisher = 200)' -ForegroundColor Green } else { Write-Host '  ✘ Appel métier KO' -ForegroundColor Red; Write-Host $out }
