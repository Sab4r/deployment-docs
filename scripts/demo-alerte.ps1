# Séquence 5 (soutenance) : test de l'alerte WSO2APIMDown.
#   powershell -ExecutionPolicy Bypass -File C:\Users\ayami\apim-workspace\deployment-docs\scripts\demo-alerte.ps1 down
#   powershell -ExecutionPolicy Bypass -File C:\Users\ayami\apim-workspace\deployment-docs\scripts\demo-alerte.ps1 up
# down : suspend l'autosync Argo CD (sinon selfHeal remet aussitôt 1 réplica), scale WSO2 à 0, mesure le délai
#        jusqu'à l'état Firing de WSO2APIMDown.
# up   : réactive l'autosync (manifest déclaratif) -> Argo CD remet 1 réplica ; suit le retour en Running.
param([Parameter(Mandatory)][ValidateSet('down', 'up')][string]$Mode)
$ErrorActionPreference = 'Continue'
$appManifest = 'C:\Users\ayami\apim-workspace\deployment-docs\manifests\argocd-application.yaml'
function Title($t) { Write-Host ''; Write-Host "── $t " -ForegroundColor Cyan }
$dep = (kubectl get deploy -n apim -o name | Select-Object -First 1)

if ($Mode -eq 'down') {
    Title 'Suspension de l''autosync Argo CD (application wso2)'
    kubectl -n argocd patch applications.argoproj.io wso2 --type merge -p '{\"spec\":{\"syncPolicy\":{\"automated\":null}}}' | Out-Null
    Title 'WSO2 mis à 0 réplica'
    kubectl -n apim scale $dep --replicas=0
    $t0 = Get-Date
    Write-Host ''
    Write-Host '  Alertes Prometheus : http://localhost:19090/alerts?search=WSO2' -ForegroundColor Yellow
    Write-Host '  Dashboard Grafana  : https://grafana.wso2.com/d/wso2-apim' -ForegroundColor Yellow
    $pf = Start-Process kubectl -ArgumentList '-n monitoring port-forward svc/kps-prometheus 19090:9090' -WindowStyle Hidden -PassThru
    Start-Sleep 3
    Title 'Attente de l''alerte WSO2APIMDown (Firing)'
    do {
        Start-Sleep 5
        $state = try { ((Invoke-RestMethod http://localhost:19090/api/v1/alerts).data.alerts | Where-Object { $_.labels.alertname -eq 'WSO2APIMDown' }).state } catch { '' }
        $el = [int]((Get-Date) - $t0).TotalSeconds
        Write-Host ("  {0,4} s  état : {1}" -f $el, ($(if ($state) { $state } else { 'inactive' })))
    } until ($state -eq 'firing' -or $el -gt 300)
    if ($state -eq 'firing') { Write-Host ("  ✔ WSO2APIMDown en FIRING après {0} s" -f $el) -ForegroundColor Red }
    Write-Host '  (port-forward Prometheus laissé ouvert pour l''onglet Alerts ; il est fermé par « up »)' -ForegroundColor Gray
}
else {
    Title 'Réactivation de l''autosync Argo CD (manifest déclaratif) -> retour à 1 réplica'
    kubectl apply -f $appManifest | Out-Null
    $t0 = Get-Date
    do {
        Start-Sleep 10
        $ready = kubectl get $dep -n apim -o jsonpath='{.status.readyReplicas}'
        $el = [int]((Get-Date) - $t0).TotalSeconds
        Write-Host ("  {0,4} s  WSO2 prêt : {1}/1" -f $el, ($(if ($ready) { $ready } else { 0 })))
    } until ($ready -eq '1' -or $el -gt 600)
    kubectl get pods -n apim
    if ($ready -eq '1') { Write-Host ("  ✔ WSO2 de nouveau Running après {0} s ; l'alerte se résout au prochain sondage" -f $el) -ForegroundColor Green }
    Get-Process kubectl -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match '19090' } | Stop-Process -ErrorAction SilentlyContinue
}
