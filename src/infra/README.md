# infra: cluster EKS xora-eks-demo (SDO-119)

Hạ tầng cho demo Xora Resolve: EKS 1.37 ở `us-east-1`, 1 managed node group `t3.medium` On-Demand (min 1 / desired 2 / max 3, scale tay), node ở private subnet, đúng 1 NAT Gateway. Chi phí khoảng **0.24 USD/giờ** (khoảng 5.79 USD/ngày) cho tới khi chạy `down`. Chi tiết: [cost-estimate.md](cost-estimate.md).

> Mọi script đều chạy lệnh thật vào AWS. Chỉ chạy khi profile trỏ đúng account của Hưng. Mỗi script in identity và `up`/`down` hỏi xác nhận trước khi làm.

## Yêu cầu

- `aws` CLI v2, `eksctl` (đã kiểm với 0.231.0 ở phần thiết kế), `kubectl`, `helm`.
- PowerShell 5.1+.

## Biến môi trường

| Biến | Bắt buộc | Dùng cho | Ý nghĩa |
|---|---|---|---|
| `AWS_PROFILE` | có (hoặc tham số `-Profile`) | mọi script | AWS profile của account đích |
| `EKS_BUDGET_EMAIL` | cho `budget.ps1` (hoặc `-Email`) | budget | Email nhận cảnh báo |
| `HUNG_PRINCIPAL_ARN` | cho `access-entry-hung.ps1` (hoặc `-PrincipalArn`) | access entry | ARN IAM user/role của Hưng, dạng `arn:aws:iam::<ACCOUNT_ID>:role/<TÊN>` |
| `EKS_PUBLIC_ACCESS_CIDRS` | không | `up` | Danh sách CIDR, cách nhau bằng dấu phẩy. Để trống = không bật |

Region cố định `us-east-1`, tên cluster cố định `xora-eks-demo`. Không có token hay credential nào trong thư mục này.

## Thứ tự dùng

```powershell
$env:AWS_PROFILE = "<profile-cua-account-dich>"

# 1. (một lần) Budget cảnh báo chi phí
$env:EKS_BUDGET_EMAIL = "<email-cua-ban>"
.\budget.ps1

# 2. Tạo cluster (khoảng 15-20 phút)
.\up.ps1

# 3. Kiểm
.\check.ps1

# 4. Cấp quyền cho Hưng
$env:HUNG_PRINCIPAL_ARN = "<HUNG_PRINCIPAL_ARN>"
.\access-entry-hung.ps1

# (tuỳ chọn) đổi số node, chỉ nhận 1..3
.\scale.ps1 -Nodes 3

# 5. Xoá khi xong (cuối buổi, đừng để qua đêm)
.\down.ps1
.\check.ps1 -AfterDown
```

Phần observability (`observability\`) và simulator (`load-simulator\`) cài sau bước 3; `down` tự gỡ Helm release và namespace `monitoring`, `demo-load` trước khi xoá cluster.

## Từng file làm gì

| File | Việc |
|---|---|
| `cluster.yaml` | Config eksctl: version `1.37`, `upgradePolicy.supportType: STANDARD`, `nat.gateway: Single`, `privateNetworking: true`, endpoint public + private, OIDC, `accessConfig` API, node group 1/2/3, gp3 30 GiB mã hoá, IMDSv1 tắt, add-on vpc-cni (IRSA) / kube-proxy / coredns / metrics-server, tag `Project=SDO-119` |
| `up.ps1` | Precheck: `sts get-caller-identity` (in account + ARN), version 1.37 phải `STANDARD_SUPPORT`, cluster chưa tồn tại. Hỏi gõ `yes`, rồi `eksctl create cluster -f`. Cờ `-Yes` / `-y` bỏ hỏi |
| `down.ps1` | Gỡ Helm release + namespace, `eksctl delete cluster -f cluster.yaml --wait`. Trước khi xoá, ghi lại VPC id và allocation id EIP của NAT (file state trong thư mục temp). Sau đó kiểm: NAT Gateway chưa `deleted` (theo vpc-id, tag `alpha.eksctl.io/cluster-name` và tag `Project=SDO-119`) = 0; không còn EIP (theo hai tag, EIP không gắn có tag nhắc cluster, và allocation id đã lưu); VPC đã xoá; không còn stack `eksctl-xora-eks-demo-*`. Còn sót thì **exit 1** và in lệnh dọn tay. Cờ `-DisableNodegroupEviction` / `-e` khi xoá bị treo vì PodDisruptionBudget; `-VerifyOnly` / `-v` chỉ chạy phần kiểm |
| `scale.ps1` | `eksctl scale nodegroup`, chỉ nhận `-Nodes 1..3` |
| `check.ps1` | Chỉ đọc. Kiểm version + upgradePolicy, node Ready, add-on ACTIVE, đúng 1 NAT `available`, node không có public IPv4, subnet của node có route `0.0.0.0/0 -> nat-*`, endpoint public + private, IRSA của `aws-node`, liệt kê tài nguyên tag `Project=SDO-119`. Exit 1 nếu có FAIL. `-AfterDown`: chỉ kiểm tài nguyên sót |
| `budget.ps1` | AWS Budget 10 USD/tháng, cảnh báo email ở 50% / 80% / 100% (ACTUAL). Budget tính cả account |
| `access-entry-hung.ps1` | Access entry `STANDARD` cho Hưng: `AmazonEKSEditPolicy` scope namespace `demo-load` + `AmazonEKSViewPolicy` scope cluster. Chạy lại an toàn |
| `cost-estimate.md` | Bảng chi phí |

## Scale tay, không có autoscaling

Node group có min 1 / max 3 nhưng **không có Cluster Autoscaler hay Karpenter** (owner chốt ở G2). Số node chỉ đổi khi chạy `scale.ps1`. Pod Pending sẽ không tự có thêm node.

## Bật publicAccessCIDRs (tuỳ chọn, mặc định TẮT)

Mặc định public endpoint của EKS API mở cho internet (vẫn cần IAM + RBAC hợp lệ). Muốn giới hạn theo IP:

```powershell
$env:EKS_PUBLIC_ACCESS_CIDRS = "<IP_OWNER>/32,<IP_HUNG>/32"
.\up.ps1
```

`up` sinh file config tạm có `publicAccessCIDRs` rồi xoá sau khi chạy; `cluster.yaml` không bị sửa. Lưu ý:
- Mỗi người tự lấy IP public của mình, đừng commit IP vào file.
- IP nhà mạng đổi thì `kubectl` bị chặn tới khi cập nhật CIDR. Node không bị ảnh hưởng vì có private endpoint.
- Muốn đổi trên cluster đang chạy: `eksctl utils set-public-access-cidrs --cluster xora-eks-demo --region us-east-1 --profile <profile> <CIDR>,<CIDR>`.

## Khi có sự cố

- `eksctl create` treo ở bước node group, node không Ready: kiểm NAT `available` và route `0.0.0.0/0 -> nat-*` bằng `check.ps1`; xem CloudFormation events của stack `eksctl-xora-eks-demo-nodegroup-ng-ondemand`.
- `up` báo version không `STANDARD_SUPPORT`: không tạo cluster. Đổi `version` trong `cluster.yaml` sang version đang standard (vd `1.36`) sau khi owner đồng ý.
- `down` báo còn tài nguyên sót: làm theo lệnh dọn tay in ra, rồi `.\down.ps1 -VerifyOnly`.
- Teardown: `.\down.ps1`. Tag `DeleteAfter=2026-11-21` trong `cluster.yaml` là hạn dự kiến; đổi nếu kéo dài.

## Chưa kiểm thử

Các script chưa chạy với AWS thật (xem report b1). Owner chạy lần đầu ở G3; trước khi tạo thật có thể chạy `eksctl create cluster -f cluster.yaml --dry-run --profile <profile>` (lệnh này có gọi AWS API).
