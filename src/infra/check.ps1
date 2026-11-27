<#
.SYNOPSIS
  Kiểm cluster xora-eks-demo sau khi dựng (chỉ đọc, không thay đổi gì).
  Kiểm: version + upgradePolicy, node Ready, add-on, đúng 1 NAT available, node không có public IPv4,
  node nằm trong subnet có route 0.0.0.0/0 -> nat-*, endpoint public + private, IRSA của aws-node,
  tài nguyên còn sót có tag Project=SDO-119.
.PARAMETER AfterDown
  Chỉ kiểm tài nguyên sót (dùng sau down.ps1); có tài nguyên thì exit 1.
.NOTES
  Exit 0 nếu mọi mục PASS, 1 nếu có FAIL.
#>
[CmdletBinding()]
param(
    [string]$Profile = $env:AWS_PROFILE,
    [switch]$AfterDown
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
$WantVersion = '1.37'

if ([string]::IsNullOrWhiteSpace($Profile)) { Write-Host 'LỖI: chưa có profile (AWS_PROFILE hoặc -Profile).' -ForegroundColor Red; exit 1 }
if (-not (Get-Command aws -ErrorAction SilentlyContinue)) { Write-Host 'LỖI: không tìm thấy aws.' -ForegroundColor Red; exit 1 }

$script:fails = 0
function Pass([string]$m) { Write-Host "[PASS] $m" -ForegroundColor Green }
function Bad([string]$m)  { Write-Host "[FAIL] $m" -ForegroundColor Red; $script:fails++ }
function Info([string]$m) { Write-Host "       $m" }

$idJson = aws sts get-caller-identity --profile $Profile --region $Region --output json
if ($LASTEXITCODE -ne 0) { Write-Host 'LỖI: sts get-caller-identity thất bại.' -ForegroundColor Red; exit 1 }
$id = $idJson | ConvertFrom-Json
Write-Host "Account: $($id.Account)  Arn: $($id.Arn)  Region: $Region"

function Check-Leftovers {
    Write-Host '== Tài nguyên có tag Project=SDO-119'
    $j = aws resourcegroupstaggingapi get-resources --region $Region --profile $Profile `
        --tag-filters "Key=Project,Values=$ProjectTag" --query 'ResourceTagMappingList[].ResourceARN' --output json
    if ($LASTEXITCODE -ne 0) { Bad 'Không gọi được resourcegroupstaggingapi.'; return }
    $arns = @(JsonArr $j)
    if ($AfterDown) {
        if ($arns.Count -eq 0) { Pass 'Không còn tài nguyên tag Project=SDO-119.' }
        else { Bad "Còn $($arns.Count) tài nguyên tag Project=SDO-119:"; $arns | ForEach-Object { Info $_ } }
    } else {
        Info "Đang có $($arns.Count) tài nguyên tag Project=SDO-119 (bình thường khi cluster đang chạy). Sau down phải là 0: .\check.ps1 -AfterDown"
        $types = $arns | ForEach-Object { ($_ -split ':')[2] + ':' + (($_ -split ':')[5] -split '[/:]')[0] } | Group-Object | Sort-Object Count -Descending
        $types | ForEach-Object { Info ("{0,3} x {1}" -f $_.Count, $_.Name) }
    }
}

if ($AfterDown) {
    Check-Leftovers
    if ($script:fails -gt 0) { exit 1 } else { exit 0 }
}

# --- Cluster
Write-Host '== Cluster'
$cjson = aws eks describe-cluster --name $ClusterName --region $Region --profile $Profile --output json
if ($LASTEXITCODE -ne 0) { Bad "Không thấy cluster $ClusterName."; exit 1 }
$c = ($cjson | ConvertFrom-Json).cluster

if ($c.status -eq 'ACTIVE') { Pass 'Cluster status ACTIVE' } else { Bad "Cluster status = $($c.status)" }
if ($c.version -eq $WantVersion) { Pass "Kubernetes version $($c.version)" } else { Bad "Version = $($c.version), cần $WantVersion" }
if ($c.upgradePolicy.supportType -eq 'STANDARD') { Pass 'upgradePolicy.supportType = STANDARD' } else { Bad "upgradePolicy.supportType = $($c.upgradePolicy.supportType)" }

$vc = $c.resourcesVpcConfig
if ($vc.endpointPublicAccess -and $vc.endpointPrivateAccess) { Pass 'Endpoint public + private' } else { Bad "Endpoint public=$($vc.endpointPublicAccess) private=$($vc.endpointPrivateAccess)" }
$cidrEnv = $env:EKS_PUBLIC_ACCESS_CIDRS
if ([string]::IsNullOrWhiteSpace($cidrEnv)) {
    if (@($vc.publicAccessCidrs) -contains '0.0.0.0/0') { Pass 'publicAccessCidrs = 0.0.0.0/0 (không bật hardening, đúng quyết định G2)' }
    else { Info "publicAccessCidrs đang giới hạn: $(@($vc.publicAccessCidrs).Count) CIDR (EKS_PUBLIC_ACCESS_CIDRS trống)" }
} else {
    Info "publicAccessCidrs trên cluster: $(@($vc.publicAccessCidrs) -join ', ')"
}
$vpcId = $vc.vpcId

# --- Node group / instances
Write-Host '== Node'
$ngJson = aws eks describe-nodegroup --cluster-name $ClusterName --nodegroup-name ng-ondemand --region $Region --profile $Profile --output json
if ($LASTEXITCODE -eq 0) {
    $ng = ($ngJson | ConvertFrom-Json).nodegroup
    $sc = $ng.scalingConfig
    if ($sc.minSize -eq 1 -and $sc.maxSize -eq 3) { Pass "Node group scaling min=$($sc.minSize) desired=$($sc.desiredSize) max=$($sc.maxSize)" } else { Bad "Scaling min=$($sc.minSize) max=$($sc.maxSize), cần 1/3" }
    if ($ng.status -eq 'ACTIVE') { Pass 'Node group ACTIVE' } else { Bad "Node group status = $($ng.status)" }
    if (@($ng.instanceTypes) -contains 't3.medium' -and $ng.capacityType -eq 'ON_DEMAND') { Pass 't3.medium ON_DEMAND' } else { Bad "instanceTypes=$(@($ng.instanceTypes) -join ',') capacity=$($ng.capacityType)" }
} else { Bad 'Không thấy node group ng-ondemand.' }

$kc = Join-Path ([System.IO.Path]::GetTempPath()) "kubeconfig-check-$PID"
$haveKube = $false
if (Get-Command kubectl -ErrorAction SilentlyContinue) {
    aws eks update-kubeconfig --name $ClusterName --region $Region --profile $Profile --kubeconfig $kc 1>$null
    if ($LASTEXITCODE -eq 0) { $haveKube = $true; $env:KUBECONFIG = $kc }
}
if ($haveKube) {
    $nj = kubectl get nodes -o json
    if ($LASTEXITCODE -eq 0) {
        $nodes = @((JsonObj $nj).items)
        if ($nodes.Count -ge 1) { Pass "Có $($nodes.Count) node" } else { Bad 'Không có node nào.' }
        foreach ($n in $nodes) {
            $ready = $n.status.conditions | Where-Object { $_.type -eq 'Ready' }
            if ($ready.status -eq 'True') { Pass "Node $($n.metadata.name) Ready" } else { Bad "Node $($n.metadata.name) KHÔNG Ready" }
            $ext = @($n.status.addresses | Where-Object { $_.type -eq 'ExternalIP' })
            if ($ext.Count -eq 0) { Pass "Node $($n.metadata.name) không có ExternalIP" } else { Bad "Node $($n.metadata.name) có ExternalIP" }
        }
    } else { Bad 'kubectl get nodes thất bại (kiểm access entry / endpoint).' }

    $role = kubectl -n kube-system get sa aws-node -o jsonpath='{.metadata.annotations.eks\.amazonaws\.com/role-arn}'
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($role)) { Pass 'ServiceAccount aws-node có annotation IRSA role-arn' } else { Bad 'aws-node thiếu annotation IRSA (vpc-cni cần AmazonEKS_CNI_Policy).' }
} else {
    Bad 'Không có kubectl hoặc không lấy được kubeconfig: bỏ qua kiểm node Ready / IRSA.'
}
Remove-Item $kc -ErrorAction SilentlyContinue
Remove-Item Env:KUBECONFIG -ErrorAction SilentlyContinue

$iJson = aws ec2 describe-instances --region $Region --profile $Profile `
    --filters "Name=tag:eks:cluster-name,Values=$ClusterName" "Name=instance-state-name,Values=pending,running" `
    --query 'Reservations[].Instances[].{Id:InstanceId,Ip:PublicIpAddress,Subnet:SubnetId}' --output json
$inst = @()
if ($LASTEXITCODE -eq 0) { $inst = @(JsonArr $iJson) } else { Bad 'describe-instances thất bại.' }
if ($inst.Count -ge 1) { Pass "EC2 instance của cluster: $($inst.Count)" } else { Bad 'Không thấy EC2 instance của cluster.' }
foreach ($i in $inst) {
    if ([string]::IsNullOrEmpty($i.Ip)) { Pass "$($i.Id) không có public IPv4" } else { Bad "$($i.Id) có public IPv4" }
}

# --- NAT + route
Write-Host '== NAT Gateway và route'
$nJson = aws ec2 describe-nat-gateways --region $Region --profile $Profile `
    --filter "Name=vpc-id,Values=$vpcId" --query "NatGateways[?State!='deleted'].{Id:NatGatewayId,State:State,Alloc:NatGatewayAddresses[0].AllocationId,Tags:Tags}" --output json
$nats = @()
if ($LASTEXITCODE -eq 0) { $nats = @(JsonArr $nJson) } else { Bad 'describe-nat-gateways thất bại.' }
$avail = @($nats | Where-Object { $_.State -eq 'available' })
# Báo NAT và EIP của nó có mang tag Project hay không (down.ps1 dùng cả tag lẫn vpc-id nên chỉ để thông tin)
foreach ($n in $nats) {
    $hasTag = @($n.Tags | Where-Object { $_.Key -eq 'Project' -and $_.Value -eq $ProjectTag }).Count -gt 0
    Info "NAT $($n.Id): tag Project=$ProjectTag $(if ($hasTag) { 'CÓ' } else { 'KHÔNG' })"
    if ($n.Alloc) {
        $eTags = aws ec2 describe-addresses --region $Region --profile $Profile --allocation-ids $n.Alloc --query 'Addresses[0].Tags' --output json
        $eHas = $false
        if ($LASTEXITCODE -eq 0 -and $true) { $eHas = @(JsonArr $eTags | Where-Object { $_.Key -eq 'Project' -and $_.Value -eq $ProjectTag }).Count -gt 0 }
        Info "EIP của NAT $($n.Id) ($($n.Alloc)): tag Project=$ProjectTag $(if ($eHas) { 'CÓ' } else { 'KHÔNG' })"
    }
}
if ($nats.Count -eq 1 -and $avail.Count -eq 1) { Pass "Đúng 1 NAT Gateway, state available ($($nats[0].Id))" } else { Bad "NAT Gateway (chưa deleted) = $($nats.Count), available = $($avail.Count); cần đúng 1 và available." }

$rtJson = aws ec2 describe-route-tables --region $Region --profile $Profile --filters "Name=vpc-id,Values=$vpcId" --output json
$rts = @()
if ($LASTEXITCODE -eq 0) { $rts = @((JsonObj $rtJson).RouteTables) } else { Bad 'describe-route-tables thất bại.' }
$mainRt = $rts | Where-Object { $_.Associations | Where-Object { $_.Main } } | Select-Object -First 1
foreach ($sn in ($inst | ForEach-Object { $_.Subnet } | Sort-Object -Unique)) {
    $rt = $rts | Where-Object { $_.Associations | Where-Object { $_.SubnetId -eq $sn } } | Select-Object -First 1
    if (-not $rt) { $rt = $mainRt }
    $def = @($rt.Routes | Where-Object { $_.DestinationCidrBlock -eq '0.0.0.0/0' }) | Select-Object -First 1
    if ($def -and $def.NatGatewayId -like 'nat-*') { Pass "Subnet ${sn}: 0.0.0.0/0 -> $($def.NatGatewayId)" }
    else { Bad "Subnet ${sn}: route 0.0.0.0/0 không trỏ tới nat-* (target: $($def.GatewayId))" }
}

# --- Add-on
Write-Host '== Add-on'
$aj = aws eks list-addons --cluster-name $ClusterName --region $Region --profile $Profile --query 'addons' --output json
if ($LASTEXITCODE -eq 0) {
    $addons = @(JsonArr $aj)
    foreach ($want in 'vpc-cni', 'kube-proxy', 'coredns', 'metrics-server') {
        if ($addons -notcontains $want) { Bad "Thiếu add-on $want"; continue }
        $st = aws eks describe-addon --cluster-name $ClusterName --addon-name $want --region $Region --profile $Profile --query 'addon.status' --output text
        if ($st -eq 'ACTIVE') { Pass "Add-on $want ACTIVE" } else { Bad "Add-on $want = $st" }
    }
} else { Bad 'list-addons thất bại.' }

Check-Leftovers

if ($script:fails -gt 0) { Write-Host "$($script:fails) mục FAIL." -ForegroundColor Red; exit 1 }
Write-Host 'Tất cả PASS.' -ForegroundColor Green
exit 0
