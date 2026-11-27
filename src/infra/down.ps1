<#
.SYNOPSIS
  Xoá cluster xora-eks-demo: gỡ Helm release + namespace trước, eksctl delete --wait,
  rồi KIỂM: NAT Gateway = 0, không còn Elastic IP tag Project=SDO-119, không còn stack eksctl-xora-eks-demo-*.
  Exit code khác 0 và in lệnh dọn tay nếu còn sót.
.PARAMETER Profile
  AWS profile. Mặc định lấy từ AWS_PROFILE.
.PARAMETER DisableNodegroupEviction
  Thêm --disable-nodegroup-eviction (dùng khi xoá bị treo vì PodDisruptionBudget).
.PARAMETER Yes
  Bỏ qua bước xác nhận.
.PARAMETER VerifyOnly
  Không xoá, chỉ chạy phần kiểm tra sau-xoá (dùng sau khi dọn tay).
#>
[CmdletBinding()]
param(
    [string]$Profile = $env:AWS_PROFILE,
    [switch]$DisableNodegroupEviction,
    [switch]$Yes,
    [switch]$VerifyOnly
)

$ErrorActionPreference = 'Continue'

# Chuyển JSON thành mảng; output rỗng hoặc 'null' cho mảng rỗng (không phải 1 phần tử null)
function JsonArr($s) {
    if ($null -eq $s) { return }
    $txt = ($s | Out-String).Trim()
    if ($txt -eq '' -or $txt -eq 'null') { return }
    $r = $txt | ConvertFrom-Json
    if ($null -eq $r) { return }
    return $r | Where-Object { $null -ne $_ }
}
function JsonObj($s) {
    $txt = ($s | Out-String).Trim()
    if ($txt -eq '' -or $txt -eq 'null') { return $null }
    return ($txt | ConvertFrom-Json)
}
$Region      = 'us-east-1'
$ClusterName = 'xora-eks-demo'
$ProjectTag  = 'SDO-119'
$ConfigFile  = Join-Path $PSScriptRoot 'cluster.yaml'
$StateFile   = Join-Path ([System.IO.Path]::GetTempPath()) 'xora-eks-demo-down-state.json'

function Fail([string]$msg) { Write-Host "LỖI: $msg" -ForegroundColor Red; exit 1 }

if ([string]::IsNullOrWhiteSpace($Profile)) { Fail 'Chưa có profile. Đặt $env:AWS_PROFILE hoặc truyền -Profile <tên>.' }
foreach ($tool in 'aws', 'eksctl') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { Fail "Không tìm thấy '$tool' trong PATH." }
}
$env:AWS_PROFILE = $Profile

$idJson = aws sts get-caller-identity --profile $Profile --region $Region --output json
if ($LASTEXITCODE -ne 0) { Fail 'aws sts get-caller-identity thất bại.' }
$id = $idJson | ConvertFrom-Json
Write-Host "Account: $($id.Account)  Arn: $($id.Arn)"

if (-not $VerifyOnly) {
    Write-Host "Sắp XOÁ cluster '$ClusterName' ở $Region (account $($id.Account))." -ForegroundColor Yellow
    if (-not $Yes) {
        $ans = Read-Host "Gõ 'yes' để tiếp tục"
        if ($ans -ne 'yes') { Write-Host 'Đã huỷ.'; exit 2 }
    }

    # 0. Ghi lại VPC id và allocation id của EIP gắn NAT TRƯỚC khi xoá (để kiểm theo vpc-id, không phụ thuộc tag)
    $vpcId = $null
    $v = aws eks describe-cluster --name $ClusterName --region $Region --profile $Profile --query 'cluster.resourcesVpcConfig.vpcId' --output text 2>$null
    if ($LASTEXITCODE -eq 0 -and $v -match '^vpc-') { $vpcId = $v.Trim() }
    if (-not $vpcId) {
        $v = aws ec2 describe-vpcs --region $Region --profile $Profile --filters "Name=tag:alpha.eksctl.io/cluster-name,Values=$ClusterName" --query 'Vpcs[0].VpcId' --output text 2>$null
        if ($LASTEXITCODE -eq 0 -and $v -match '^vpc-') { $vpcId = $v.Trim() }
    }
    $allocIds = @()
    if ($vpcId) {
        $a = aws ec2 describe-nat-gateways --region $Region --profile $Profile --filter "Name=vpc-id,Values=$vpcId" `
            --query "NatGateways[?State!='deleted'].NatGatewayAddresses[].AllocationId" --output json 2>$null
        if ($LASTEXITCODE -eq 0) { $allocIds = @(JsonArr $a) }
        @{ vpcId = $vpcId; allocationIds = $allocIds } | ConvertTo-Json | Set-Content -Path $StateFile -Encoding UTF8
        Write-Host "Đã ghi VPC $vpcId và $($allocIds.Count) allocation id của NAT vào $StateFile"
    } else {
        Write-Host 'Không xác định được VPC của cluster trước khi xoá (cluster có thể đã mất). Phần kiểm sau chỉ dựa vào tag.' -ForegroundColor Yellow
    }
    # 1. Gỡ Helm release và namespace (best effort) để LoadBalancer/ENI do cluster tạo không chặn việc xoá VPC
    aws eks describe-cluster --name $ClusterName --region $Region --profile $Profile --output json 1>$null 2>$null
    if ($LASTEXITCODE -eq 0 -and (Get-Command kubectl -ErrorAction SilentlyContinue)) {
        $kc = Join-Path ([System.IO.Path]::GetTempPath()) "kubeconfig-$ClusterName-$PID"
        $env:KUBECONFIG = $kc
        aws eks update-kubeconfig --name $ClusterName --region $Region --profile $Profile --kubeconfig $kc 1>$null
        if ($LASTEXITCODE -eq 0) {
            if (Get-Command helm -ErrorAction SilentlyContinue) {
                foreach ($ns in 'monitoring', 'demo-load') {
                    $rels = helm list -n $ns -q 2>$null
                    foreach ($r in @($rels)) {
                        if ($r) { Write-Host "helm uninstall $r -n $ns"; helm uninstall $r -n $ns --wait --timeout 5m }
                    }
                }
            }
            foreach ($ns in 'demo-load', 'monitoring') {
                Write-Host "kubectl delete namespace $ns"
                kubectl delete namespace $ns --ignore-not-found --wait=true --timeout=300s
            }
        } else {
            Write-Host 'Không lấy được kubeconfig, bỏ qua bước gỡ Helm/namespace.' -ForegroundColor Yellow
        }
        Remove-Item $kc -ErrorAction SilentlyContinue
        Remove-Item Env:KUBECONFIG -ErrorAction SilentlyContinue
    } else {
        Write-Host 'Cluster không tồn tại hoặc không có kubectl: bỏ qua bước gỡ Helm/namespace.'
    }

    # 2. Xoá cluster
    $args2 = @('delete', 'cluster', '-f', $ConfigFile, '--wait', '--profile', $Profile)
    if ($DisableNodegroupEviction) { $args2 += '--disable-nodegroup-eviction' }
    eksctl @args2
    if ($LASTEXITCODE -ne 0) { Write-Host "eksctl delete cluster trả exit $LASTEXITCODE. Vẫn chạy phần kiểm tra bên dưới." -ForegroundColor Yellow }
}

# 3. Kiểm sau-xoá (theo vpc-id đã lưu, tag alpha.eksctl.io/cluster-name, tag Project; không chỉ dựa vào một tag)
Write-Host '== Kiểm sau khi xoá'
$problems = @()
$manualCmds = @()
$vpcId = $null
$allocIds = @()
if (Test-Path $StateFile) {
    $st = Get-Content $StateFile -Raw | ConvertFrom-Json
    $vpcId = $st.vpcId
    $allocIds = @($st.allocationIds)
    Write-Host "  Dùng VPC đã lưu: $vpcId"
} else {
    Write-Host '  Không có file state (VPC id); chỉ kiểm theo tag.' -ForegroundColor Yellow
}

# NAT Gateway: hợp của 3 cách tìm; 'deleting' là trạng thái chuyển tiếp nên chờ tối đa ~2 phút
$filters = @()
if ($vpcId) { $filters += ,@("Name=vpc-id,Values=$vpcId") }
$filters += ,@("Name=tag:alpha.eksctl.io/cluster-name,Values=$ClusterName")
$filters += ,@("Name=tag:Project,Values=$ProjectTag")
$nat = @()
for ($i = 0; $i -lt 6; $i++) {
    $map = @{}
    foreach ($f in $filters) {
        $natJson = aws ec2 describe-nat-gateways --region $Region --profile $Profile --filter @f `
            --query "NatGateways[?State!='deleted'].{Id:NatGatewayId,State:State}" --output json
        if ($LASTEXITCODE -ne 0) { $problems += "Không gọi được describe-nat-gateways ($($f -join ' '))."; continue }
        foreach ($n in @(JsonArr $natJson)) { $map[$n.Id] = $n.State }
    }
    $nat = @($map.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Id = $_.Key; State = $_.Value } })
    if ($nat.Count -eq 0) { break }
    if (@($nat | Where-Object { $_.State -ne 'deleting' }).Count -gt 0) { break }
    Start-Sleep -Seconds 20
}
Write-Host "  NAT Gateway chưa deleted (vpc-id + tag cluster + tag Project): $($nat.Count)"
foreach ($n in $nat) {
    $problems += "NAT Gateway còn: $($n.Id) ($($n.State))"
    $manualCmds += "aws ec2 delete-nat-gateway --nat-gateway-id $($n.Id) --region $Region --profile $Profile"
}

# Elastic IP: tag cluster, tag Project, EIP không gắn (không AssociationId) có tag nhắc cluster, và allocation id đã lưu
$eipMap = @{}
foreach ($flt in "Name=tag:alpha.eksctl.io/cluster-name,Values=$ClusterName", "Name=tag:Project,Values=$ProjectTag") {
    $j = aws ec2 describe-addresses --region $Region --profile $Profile --filters $flt --query 'Addresses[].AllocationId' --output json
    if ($LASTEXITCODE -ne 0) { $problems += "Không gọi được describe-addresses ($flt)."; continue }
    foreach ($e in @(JsonArr $j)) { $eipMap[$e] = 'tag' }
}
$allJson = aws ec2 describe-addresses --region $Region --profile $Profile --output json
if ($LASTEXITCODE -eq 0) {
    foreach ($a in @((JsonObj $allJson).Addresses)) {
        if (-not $a.AssociationId -and (@($a.Tags | Where-Object { "$($_.Key) $($_.Value)" -like "*$ClusterName*" }).Count -gt 0)) { $eipMap[$a.AllocationId] = 'unassociated+tag' }
    }
} else { $problems += 'Không gọi được describe-addresses (toàn bộ).' }
foreach ($aid in $allocIds) {
    if (-not $aid) { continue }
    $o = aws ec2 describe-addresses --region $Region --profile $Profile --allocation-ids $aid --query 'Addresses[0].AllocationId' --output text 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0 -and $o -match 'eipalloc-') { $eipMap[$aid] = 'allocation id của NAT' }
    elseif ($o -notmatch 'NotFound') { $problems += "Không kiểm được EIP ${aid}: $($o.Trim())" }
}
Write-Host "  Elastic IP còn sót: $($eipMap.Count)"
foreach ($k in $eipMap.Keys) {
    $problems += "Elastic IP còn: $k ($($eipMap[$k]))"
    $manualCmds += "aws ec2 release-address --allocation-id $k --region $Region --profile $Profile"
}

# VPC phải biến mất
if ($vpcId) {
    $o = aws ec2 describe-vpcs --region $Region --profile $Profile --vpc-ids $vpcId --query 'Vpcs[0].VpcId' --output text 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0 -and $o -match 'vpc-') {
        Write-Host "  VPC ${vpcId}: VẪN CÒN"
        $problems += "VPC còn: $vpcId"
        $manualCmds += "# Xoá stack eksctl-$ClusterName-cluster (lệnh bên dưới); nếu stack đã mất, xoá tay các phụ thuộc rồi: aws ec2 delete-vpc --vpc-id $vpcId --region $Region --profile $Profile"
    } elseif ($o -match 'NotFound') {
        Write-Host "  VPC ${vpcId}: đã xoá"
    } else {
        $problems += "Không kiểm được VPC ${vpcId}: $($o.Trim())"
    }
}

# CloudFormation stack eksctl-xora-eks-demo-*
$active = 'CREATE_IN_PROGRESS CREATE_FAILED CREATE_COMPLETE ROLLBACK_IN_PROGRESS ROLLBACK_FAILED ROLLBACK_COMPLETE DELETE_IN_PROGRESS DELETE_FAILED UPDATE_IN_PROGRESS UPDATE_COMPLETE UPDATE_COMPLETE_CLEANUP_IN_PROGRESS UPDATE_FAILED UPDATE_ROLLBACK_IN_PROGRESS UPDATE_ROLLBACK_FAILED UPDATE_ROLLBACK_COMPLETE_CLEANUP_IN_PROGRESS UPDATE_ROLLBACK_COMPLETE REVIEW_IN_PROGRESS IMPORT_IN_PROGRESS IMPORT_COMPLETE IMPORT_ROLLBACK_IN_PROGRESS IMPORT_ROLLBACK_FAILED IMPORT_ROLLBACK_COMPLETE'.Split(' ')
$stJson = aws cloudformation list-stacks --region $Region --profile $Profile --stack-status-filter @active `
    --query "StackSummaries[?starts_with(StackName,'eksctl-$ClusterName-')].{N:StackName,S:StackStatus}" --output json
if ($LASTEXITCODE -ne 0) { $problems += 'Không gọi được cloudformation list-stacks.' } else {
    $stacks = @(JsonArr $stJson)
    Write-Host "  CloudFormation stack eksctl-$ClusterName-*: $($stacks.Count)"
    foreach ($s in $stacks) {
        $problems += "Stack còn: $($s.N) ($($s.S))"
        $manualCmds += "aws cloudformation delete-stack --stack-name $($s.N) --region $Region --profile $Profile"
    }
}

if ($problems.Count -gt 0) {
    Write-Host 'CÒN TÀI NGUYÊN SÓT (vẫn đang tính phí):' -ForegroundColor Red
    $problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    if ($manualCmds) {
        Write-Host 'Lệnh dọn tay (kiểm tra kỹ rồi mới chạy; xoá stack sẽ xoá NAT/EIP/VPC trong stack):'
        $manualCmds | ForEach-Object { Write-Host "  $_" }
    }
    Write-Host "Sau khi dọn: .\down.ps1 -VerifyOnly -Profile $Profile"
    exit 1
}
Remove-Item $StateFile -ErrorAction SilentlyContinue
Write-Host 'OK: không còn NAT Gateway, Elastic IP, VPC hay stack eksctl.' -ForegroundColor Green
exit 0