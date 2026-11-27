<# Render offline bằng helm template với URL trong .env.example (không cần cluster, không cần token). Kết quả: rendered\k8s-monitoring.yaml #>
$ErrorActionPreference = "Stop"
$cfg = @{}
Get-Content (Join-Path $PSScriptRoot ".env.example") | ForEach-Object { if ($_ -match '^\s*([A-Z_]+)=(.*)$') { $cfg[$Matches[1]] = $Matches[2] } }
helm repo add grafana https://grafana.github.io/helm-charts | Out-Null
New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot "rendered") | Out-Null
helm template k8s-monitoring grafana/k8s-monitoring --version 4.6.1 --namespace monitoring `
  -f (Join-Path $PSScriptRoot "values-k8s-monitoring.yaml") `
  --set "destinations.grafana-metrics.url=$($cfg['GRAFANA_PROMETHEUS_URL'])" `
  --set "destinations.grafana-logs.url=$($cfg['GRAFANA_LOKI_URL'])" `
  | Out-File -Encoding utf8 (Join-Path $PSScriptRoot "rendered\k8s-monitoring.yaml")
if ($LASTEXITCODE -ne 0) { throw "helm template lỗi" }