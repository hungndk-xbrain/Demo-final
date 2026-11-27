<#
.SYNOPSIS
  Cài Grafana k8s-monitoring (Alloy) vào cluster EKS, namespace monitoring.
.DESCRIPTION
  1. Đọc observability\.env (không in token).
  2. In kế hoạch và hỏi xác nhận.
  3. Tạo namespace monitoring + Secret grafana-cloud-credentials (qua stdin, token không nằm trong tham số lệnh).
  4. helm upgrade --install --version 4.6.1 với values-k8s-monitoring.yaml.
  Chỉ chạy sau khi cluster có sẵn và kubectl context trỏ đúng cluster xora-eks-demo.
.PARAMETER KubeContext
  Tên kubectl context (bắt buộc, để tránh cài nhầm cluster). Xem: kubectl config get-contexts
.PARAMETER DryRun
  Chỉ in kế hoạch, không đổi gì.
.PARAMETER Yes
  Bỏ qua câu hỏi xác nhận.
#>
param(
  [Parameter(Mandatory = $true)][string]$KubeContext,
  [string]$EnvFile = (Join-Path $PSScriptRoot ".env"),
  [switch]$DryRun,
  [switch]$Yes
)
$ErrorActionPreference = "Stop"
$ChartVersion = "4.6.1"
$Namespace = "monitoring"
$SecretName = "grafana-cloud-credentials"
$Release = "k8s-monitoring"

if (-not (Test-Path $EnvFile)) { throw "Không thấy $EnvFile. Sao chép .env.example thành .env rồi điền giá trị." }
$cfg = @{}
Get-Content $EnvFile | ForEach-Object {
  if ($_ -match '^\s*([A-Z_]+)\s*=\s*(.*?)\s*$' -and $_ -notmatch '^\s*#') { $cfg[$Matches[1]] = $Matches[2] }
}
foreach ($k in "GRAFANA_PROMETHEUS_URL","GRAFANA_PROMETHEUS_USERNAME","GRAFANA_LOKI_URL","GRAFANA_LOKI_USERNAME","GRAFANA_CLOUD_TOKEN") {
  if (-not $cfg[$k]) { throw "Thiếu biến $k trong $EnvFile" }
}
if ($cfg["GRAFANA_CLOUD_TOKEN"] -like "PASTE_*") { throw "GRAFANA_CLOUD_TOKEN vẫn là giá trị mẫu." }

$masked = $cfg["GRAFANA_CLOUD_TOKEN"].Substring(0, [Math]::Min(4, $cfg["GRAFANA_CLOUD_TOKEN"].Length)) + "****"
Write-Host "=== Kế hoạch ===" -ForegroundColor Cyan
Write-Host "kubectl context     : $KubeContext"
Write-Host "Namespace           : $Namespace (tạo nếu chưa có)"
Write-Host "Secret              : $SecretName (keys: prometheus-username, loki-username, token = $masked)"
Write-Host "Prometheus URL      : $($cfg['GRAFANA_PROMETHEUS_URL'])  (user $($cfg['GRAFANA_PROMETHEUS_USERNAME']))"
Write-Host "Loki URL            : $($cfg['GRAFANA_LOKI_URL'])  (user $($cfg['GRAFANA_LOKI_USERNAME']))"
Write-Host "Helm                : upgrade --install $Release grafana/k8s-monitoring --version $ChartVersion -n $Namespace"
Write-Host "Cluster label       : xora-eks-demo (trong values-k8s-monitoring.yaml)"
if ($DryRun) { Write-Host "DryRun: không thay đổi gì." -ForegroundColor Yellow; return }
if (-not $Yes) {
  $a = Read-Host "Tiếp tục cài vào context '$KubeContext'? (yes/no)"
  if ($a -ne "yes") { Write-Host "Đã huỷ."; return }
}

helm repo add grafana https://grafana.github.io/helm-charts | Out-Null
helm repo update grafana | Out-Null

kubectl --context $KubeContext create namespace $Namespace --dry-run=client -o yaml | kubectl --context $KubeContext apply -f -
if ($LASTEXITCODE -ne 0) { throw "Tạo namespace thất bại" }

function B64([string]$s) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($s)) }
$secret = @{
  apiVersion = "v1"; kind = "Secret"; type = "Opaque"
  metadata = @{ name = $SecretName; namespace = $Namespace }
  data = @{
    "prometheus-username" = (B64 $cfg["GRAFANA_PROMETHEUS_USERNAME"])
    "loki-username"       = (B64 $cfg["GRAFANA_LOKI_USERNAME"])
    "token"               = (B64 $cfg["GRAFANA_CLOUD_TOKEN"])
  }
} | ConvertTo-Json -Depth 5
$secret | kubectl --context $KubeContext apply -f -
if ($LASTEXITCODE -ne 0) { throw "Tạo Secret thất bại" }

helm upgrade --install $Release grafana/k8s-monitoring --version $ChartVersion `
  --kube-context $KubeContext --namespace $Namespace `
  -f (Join-Path $PSScriptRoot "values-k8s-monitoring.yaml") `
  --set "destinations.grafana-metrics.url=$($cfg['GRAFANA_PROMETHEUS_URL'])" `
  --set "destinations.grafana-logs.url=$($cfg['GRAFANA_LOKI_URL'])" `
  --wait --timeout 10m
if ($LASTEXITCODE -ne 0) { throw "helm upgrade --install thất bại" }
Write-Host "Xong. Kiểm tra: kubectl --context $KubeContext -n $Namespace get pods" -ForegroundColor Green