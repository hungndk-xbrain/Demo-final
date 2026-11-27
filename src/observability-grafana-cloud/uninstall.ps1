<#
.SYNOPSIS
  Gỡ k8s-monitoring và Secret grafana-cloud-credentials khỏi cluster. Chạy trước khi xoá cluster (infra\down).
.PARAMETER KubeContext
  Tên kubectl context (bắt buộc).
#>
param(
  [Parameter(Mandatory = $true)][string]$KubeContext,
  [switch]$DeleteNamespace,
  [switch]$Yes
)
$ErrorActionPreference = "Stop"
$Namespace = "monitoring"
Write-Host "Sẽ gỡ release k8s-monitoring và Secret grafana-cloud-credentials trong namespace $Namespace (context $KubeContext)." -ForegroundColor Cyan
if ($DeleteNamespace) { Write-Host "Sẽ xoá luôn namespace $Namespace." }
if (-not $Yes) {
  $a = Read-Host "Tiếp tục? (yes/no)"
  if ($a -ne "yes") { Write-Host "Đã huỷ."; return }
}
helm uninstall k8s-monitoring --kube-context $KubeContext --namespace $Namespace --wait --timeout 5m
kubectl --context $KubeContext -n $Namespace delete secret grafana-cloud-credentials --ignore-not-found
if ($DeleteNamespace) { kubectl --context $KubeContext delete namespace $Namespace --ignore-not-found }
Write-Host "Xong. Dữ liệu đã đẩy lên Grafana Cloud vẫn giữ theo retention 14 ngày." -ForegroundColor Green