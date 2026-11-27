<#
.SYNOPSIS
  Cấp quyền cho Hưng vào cluster bằng EKS access entry (đã chốt ở G2, design mục 7):
    - AmazonEKSEditPolicy  scope namespace demo-load
    - AmazonEKSViewPolicy  scope cluster
  KHÔNG dùng ClusterAdmin / AdminView (AdminView đọc được Secret).
.PARAMETER PrincipalArn
  ARN IAM user/role của Hưng. Mặc định lấy từ biến môi trường HUNG_PRINCIPAL_ARN.
.PARAMETER Profile
  AWS profile của owner (người tạo cluster). Mặc định lấy từ AWS_PROFILE.
.NOTES
  Idempotent: entry đã tồn tại thì bỏ qua lỗi "already exists"; associate-access-policy chạy lại an toàn.
  Phía IAM, Hưng cần eks:DescribeCluster trên cluster để chạy: aws eks update-kubeconfig --region us-east-1 --name xora-eks-demo
#>
[CmdletBinding()]
param(
    [string]$PrincipalArn = $env:HUNG_PRINCIPAL_ARN,
    [string]$Profile = $env:AWS_PROFILE
)

$ErrorActionPreference = 'Continue'
$Region = 'us-east-1'
$ClusterName = 'xora-eks-demo'
$Namespace = 'demo-load'
$EditPolicy = 'arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy'
$ViewPolicy = 'arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy'

if ([string]::IsNullOrWhiteSpace($Profile)) { Write-Host 'LỖI: chưa có profile (AWS_PROFILE hoặc -Profile).' -ForegroundColor Red; exit 1 }
if ([string]::IsNullOrWhiteSpace($PrincipalArn)) { Write-Host 'LỖI: chưa có principal ARN. Đặt $env:HUNG_PRINCIPAL_ARN hoặc truyền -PrincipalArn.' -ForegroundColor Red; exit 1 }
if ($PrincipalArn -notmatch '^arn:aws:iam::\d{12}:(user|role)/.+$') { Write-Host 'LỖI: PrincipalArn phải dạng arn:aws:iam::<12 chữ số>:user|role/<tên>.' -ForegroundColor Red; exit 1 }

# 1. Tạo access entry (bỏ qua nếu đã có)
$out = aws eks create-access-entry --region $Region --profile $Profile --cluster-name $ClusterName `
    --principal-arn $PrincipalArn --type STANDARD 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    if ($out -match 'ResourceInUseException|already exists') { Write-Host 'Access entry đã tồn tại, bỏ qua bước tạo.' }
    else { Write-Host "LỖI create-access-entry:`n$out" -ForegroundColor Red; exit 1 }
} else { Write-Host 'Đã tạo access entry.' }

# 2. Edit policy, scope namespace demo-load
aws eks associate-access-policy --region $Region --profile $Profile --cluster-name $ClusterName `
    --principal-arn $PrincipalArn --policy-arn $EditPolicy `
    --access-scope "type=namespace,namespaces=$Namespace"
if ($LASTEXITCODE -ne 0) { Write-Host 'LỖI associate AmazonEKSEditPolicy.' -ForegroundColor Red; exit 1 }

# 3. View policy, scope cluster
aws eks associate-access-policy --region $Region --profile $Profile --cluster-name $ClusterName `
    --principal-arn $PrincipalArn --policy-arn $ViewPolicy `
    --access-scope "type=cluster"
if ($LASTEXITCODE -ne 0) { Write-Host 'LỖI associate AmazonEKSViewPolicy.' -ForegroundColor Red; exit 1 }

Write-Host 'Kiểm lại:'
aws eks list-associated-access-policies --region $Region --profile $Profile --cluster-name $ClusterName `
    --principal-arn $PrincipalArn --query 'associatedAccessPolicies[].{policy:policyArn,scope:accessScope}' --output json
Write-Host 'Xong.' -ForegroundColor Green
