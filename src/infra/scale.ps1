<#
.SYNOPSIS
  Scale tay node group ng-ondemand (1..3 node). Không có Cluster Autoscaler.
.EXAMPLE
  .\scale.ps1 -Nodes 3
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateRange(1, 3)]
    [int]$Nodes,
    [string]$Profile = $env:AWS_PROFILE
)

$ErrorActionPreference = 'Continue'
$Region = 'us-east-1'
$ClusterName = 'xora-eks-demo'
$NodeGroup = 'ng-ondemand'

if ([string]::IsNullOrWhiteSpace($Profile)) { Write-Host 'LỖI: chưa có profile (AWS_PROFILE hoặc -Profile).' -ForegroundColor Red; exit 1 }
if (-not (Get-Command eksctl -ErrorAction SilentlyContinue)) { Write-Host "LỖI: không tìm thấy eksctl." -ForegroundColor Red; exit 1 }

Write-Host "Scale $NodeGroup của $ClusterName về $Nodes node (profile '$Profile')."
eksctl scale nodegroup --cluster $ClusterName --region $Region --name $NodeGroup --nodes $Nodes --profile $Profile
exit $LASTEXITCODE
