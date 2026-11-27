<#
.SYNOPSIS
  Tạo cluster EKS xora-eks-demo (SDO-119) từ cluster.yaml, sau khi precheck và xác nhận.
.PARAMETER Profile
  AWS profile. Mặc định lấy từ biến môi trường AWS_PROFILE.
.PARAMETER Yes
  Bỏ qua bước hỏi xác nhận (chỉ dùng khi đã kiểm tra identity).
.NOTES
  Biến môi trường tuỳ chọn: EKS_PUBLIC_ACCESS_CIDRS (vd "203.0.113.10/32,198.51.100.7/32").
#>
[CmdletBinding()]
param(
    [string]$Profile = $env:AWS_PROFILE,
    [switch]$Yes
)

$ErrorActionPreference = 'Continue'
$Region      = 'us-east-1'
$ClusterName = 'xora-eks-demo'
$K8sVersion  = '1.37'
$ConfigFile  = Join-Path $PSScriptRoot 'cluster.yaml'

function Fail([string]$msg) { Write-Host "LỖI: $msg" -ForegroundColor Red; exit 1 }

if ([string]::IsNullOrWhiteSpace($Profile)) { Fail 'Chưa có profile. Đặt $env:AWS_PROFILE hoặc truyền -Profile <tên>.' }
foreach ($tool in 'aws', 'eksctl') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { Fail "Không tìm thấy '$tool' trong PATH." }
}
if (-not (Test-Path $ConfigFile)) { Fail "Không thấy $ConfigFile" }

# 1. Identity
Write-Host "== Precheck 1/3: AWS identity (profile '$Profile', region $Region)"
$idJson = aws sts get-caller-identity --profile $Profile --region $Region --output json
if ($LASTEXITCODE -ne 0) { Fail 'aws sts get-caller-identity thất bại (profile sai hoặc hết hạn).' }
$id = $idJson | ConvertFrom-Json
Write-Host "  Account : $($id.Account)"
Write-Host "  Arn     : $($id.Arn)"

# 2. Version phải đang STANDARD_SUPPORT
Write-Host "== Precheck 2/3: Kubernetes $K8sVersion phải là STANDARD_SUPPORT"
$status = aws eks describe-cluster-versions --region $Region --profile $Profile `
    --query "clusterVersions[?clusterVersion=='$K8sVersion'].status | [0]" --output text
if ($LASTEXITCODE -ne 0) { Fail 'aws eks describe-cluster-versions thất bại.' }
$norm = ("$status").Trim().ToUpper().Replace('-', '_')
Write-Host "  Status  : $status"
if ($norm -ne 'STANDARD_SUPPORT') {
    Fail "Version $K8sVersion không ở STANDARD_SUPPORT (nhận được '$status'). Dừng để tránh phí extended support (0.60 USD/giờ). Xem README mục version."
}

# 3. Cluster đã tồn tại chưa
Write-Host "== Precheck 3/3: cluster $ClusterName chưa tồn tại"
aws eks describe-cluster --name $ClusterName --region $Region --profile $Profile --output json 1>$null 2>$null
if ($LASTEXITCODE -eq 0) { Fail "Cluster $ClusterName đã tồn tại. Dùng down.ps1 trước hoặc check.ps1 để kiểm tra." }

# Chuẩn bị config (áp dụng publicAccessCIDRs nếu có)
$cfgToUse = $ConfigFile
$tmp = $null
$cidrs = $env:EKS_PUBLIC_ACCESS_CIDRS
if (-not [string]::IsNullOrWhiteSpace($cidrs)) {
    $list = $cidrs.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    foreach ($c in $list) {
        if ($c -notmatch '^\d{1,3}(\.\d{1,3}){3}/\d{1,2}$') { Fail "CIDR không hợp lệ: '$c'" }
    }
    $block = "  publicAccessCIDRs:`n" + (($list | ForEach-Object { "    - $_" }) -join "`n")
    $raw = Get-Content $ConfigFile -Raw
    if ($raw -notmatch '#PUBLIC_ACCESS_CIDRS_MARKER') { Fail 'cluster.yaml thiếu dòng marker #PUBLIC_ACCESS_CIDRS_MARKER.' }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) "cluster-$ClusterName-$PID.yaml"
    $raw.Replace('  #PUBLIC_ACCESS_CIDRS_MARKER', $block) | Set-Content -Path $tmp -Encoding UTF8
    $cfgToUse = $tmp
    Write-Host "  publicAccessCIDRs: BẬT ($($list.Count) CIDR)"
} else {
    Write-Host '  publicAccessCIDRs: không bật (EKS_PUBLIC_ACCESS_CIDRS trống)'
}

Write-Host ''
Write-Host "Sắp tạo cluster '$ClusterName' ($K8sVersion) ở $Region trong account $($id.Account). Chi phí khoảng 0.24 USD/giờ cho tới khi chạy down." -ForegroundColor Yellow
if (-not $Yes) {
    $ans = Read-Host "Gõ 'yes' để tiếp tục"
    if ($ans -ne 'yes') { if ($tmp) { Remove-Item $tmp -ErrorAction SilentlyContinue }; Write-Host 'Đã huỷ.'; exit 2 }
}

$env:AWS_PROFILE = $Profile
eksctl create cluster -f $cfgToUse --profile $Profile
$rc = $LASTEXITCODE
if ($tmp) { Remove-Item $tmp -ErrorAction SilentlyContinue }
if ($rc -ne 0) { Fail "eksctl create cluster thất bại (exit $rc). Chạy check.ps1 và down.ps1 để dọn nếu cần." }
Write-Host 'Xong. Chạy check.ps1 để kiểm tra.' -ForegroundColor Green
