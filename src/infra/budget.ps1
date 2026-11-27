<#
.SYNOPSIS
  Tạo AWS Budget 10 USD/tháng, cảnh báo email ở 50% / 80% / 100% (ACTUAL).
.PARAMETER Email
  Email nhận cảnh báo. Mặc định lấy từ biến môi trường EKS_BUDGET_EMAIL.
.PARAMETER Profile
  AWS profile. Mặc định lấy từ AWS_PROFILE.
.NOTES
  Budget áp dụng cho cả account (không lọc theo tag, vì lọc theo tag cần kích hoạt cost allocation tag).
  AWS Budgets không tính phí cho budget cảnh báo. API của Budgets là global, gọi qua us-east-1.
#>
[CmdletBinding()]
param(
    [string]$Email = $env:EKS_BUDGET_EMAIL,
    [string]$Profile = $env:AWS_PROFILE,
    [decimal]$LimitUsd = 10
)

$ErrorActionPreference = 'Continue'
$Region = 'us-east-1'
$BudgetName = 'sdo119-eks-demo-monthly'

if ([string]::IsNullOrWhiteSpace($Profile)) { Write-Host 'LỖI: chưa có profile (AWS_PROFILE hoặc -Profile).' -ForegroundColor Red; exit 1 }
if ([string]::IsNullOrWhiteSpace($Email)) { Write-Host 'LỖI: chưa có email. Đặt $env:EKS_BUDGET_EMAIL hoặc truyền -Email.' -ForegroundColor Red; exit 1 }
if ($Email -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { Write-Host 'LỖI: email không hợp lệ.' -ForegroundColor Red; exit 1 }

$accountId = aws sts get-caller-identity --profile $Profile --region $Region --query Account --output text
if ($LASTEXITCODE -ne 0) { Write-Host 'LỖI: sts get-caller-identity thất bại.' -ForegroundColor Red; exit 1 }
Write-Host "Account: $accountId · Budget: $BudgetName · Limit: $LimitUsd USD/tháng · Cảnh báo: 50/80/100% -> $Email"

$budget = [ordered]@{
    BudgetName = $BudgetName
    BudgetLimit = [ordered]@{ Amount = "$LimitUsd"; Unit = 'USD' }
    TimeUnit = 'MONTHLY'
    BudgetType = 'COST'
}
$notifs = foreach ($t in 50, 80, 100) {
    [ordered]@{
        Notification = [ordered]@{
            NotificationType = 'ACTUAL'
            ComparisonOperator = 'GREATER_THAN'
            Threshold = $t
            ThresholdType = 'PERCENTAGE'
        }
        Subscribers = @([ordered]@{ SubscriptionType = 'EMAIL'; Address = $Email })
    }
}

$f1 = Join-Path ([System.IO.Path]::GetTempPath()) "budget-$PID.json"
$f2 = Join-Path ([System.IO.Path]::GetTempPath()) "budget-notif-$PID.json"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($f1, ($budget | ConvertTo-Json -Depth 6), $utf8)
[System.IO.File]::WriteAllText($f2, (ConvertTo-Json -InputObject @($notifs) -Depth 6), $utf8)

aws budgets create-budget --account-id $accountId --budget "file://$($f1 -replace '\\','/')" `
    --notifications-with-subscribers "file://$($f2 -replace '\\','/')" --profile $Profile --region $Region
$rc = $LASTEXITCODE
Remove-Item $f1, $f2 -ErrorAction SilentlyContinue
if ($rc -ne 0) {
    Write-Host 'create-budget thất bại. Nếu lỗi DuplicateRecordException thì budget đã có; kiểm bằng:' -ForegroundColor Yellow
    Write-Host "  aws budgets describe-budget --account-id <ACCOUNT_ID> --budget-name $BudgetName --profile $Profile"
    exit 1
}
Write-Host 'Đã tạo budget. Email cần xác nhận subscription nếu AWS yêu cầu.' -ForegroundColor Green
