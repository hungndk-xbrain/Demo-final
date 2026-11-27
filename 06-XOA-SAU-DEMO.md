# 06. Xoá sau khi demo xong

Làm ngay trong ngày; không để cluster chạy qua đêm (~5,8–6,5 USD/ngày). Báo Cường trước khi xoá nếu Cường là người tạo cluster.

## 1. Dọn trong ứng dụng (cả hai option)

1. Chạy `3-DUNG.bat`, đợi alert về Normal.
2. Trên Xora: Resolve các incident của buổi demo; xử lý những gì còn trong HITL Review.

## 2. Gỡ phần monitoring (bước này khác nhau giữa hai option)

### Option A: Grafana Cloud

```powershell
cd final\src\observability-grafana-cloud
.\uninstall.ps1 -KubeContext (kubectl config current-context) -DeleteNamespace
```

- Bước này có thể bỏ qua, vì xoá cluster cũng xoá Alloy. Alloy không tạo tài nguyên AWS nào.
- **Trên grafana.com:** xoá token Access Policy (`glc_…`) đã dùng cho lần dựng này.
- **Giữ lại:** stack, alert rule, contact point và service account `xora-resolve-reader` để lần sau dùng tiếp. Dữ liệu đã đẩy lên tự hết hạn sau 14 ngày. Alert để No data = OK, nên không bắn alert giả khi cluster đã mất.
- **Nếu không demo nữa:** xoá token của `xora-resolve-reader`, xoá contact point Xora và notification policy, rồi Disconnect connector Grafana trên Xora.

### Option B: Grafana trên EKS (BẮT BUỘC làm trước khi xoá cluster)

```powershell
helm uninstall kps -n monitoring --wait
kubectl get svc -A | Select-String LoadBalancer      # phải không còn dòng nào
kubectl delete namespace monitoring
```

- **Vì sao bắt buộc:** Service LoadBalancer tạo một NLB nằm **ngoài** CloudFormation. Nếu xoá cluster trước, NLB cùng ENI và security group của nó còn lại, làm việc xoá VPC thất bại, và NLB tiếp tục tính tiền.
- **Sau đó:** xoá bản ghi DNS CNAME của `GRAFANA_DOMAIN`. Cert ACM có thể giữ (miễn phí) hoặc xoá.
- **Trên Xora:** connector Grafana giờ trỏ vào một host không còn. Disconnect nó, hoặc connect lại về Grafana Cloud.
- **Dữ liệu:** Prometheus và Grafana mất hết dữ liệu khi gỡ (emptyDir). Nếu cần giữ dashboard hay alert rule tạo bằng tay, export ra trước.

## 3. Xoá cluster (cả hai option)

### Cách 1: script (cần `eksctl` và `helm`)

```powershell
cd final\src\infra
.\down.ps1              # gỡ Helm release + namespace, eksctl delete cluster --wait, rồi tự kiểm phần sót
.\check.ps1 -AfterDown
```

Nếu xoá bị treo vì PodDisruptionBudget, chạy `.\down.ps1 -DisableNodegroupEviction`. Nếu báo còn sót, làm theo lệnh dọn tay mà script in ra, rồi chạy `.\down.ps1 -VerifyOnly`.

### Cách 2: chỉ dùng AWS CLI (đã dùng ngày 20/11, máy chưa có eksctl)

Các stack của eksctl bật Termination Protection. Phải xoá **theo thứ tự**: nodegroup xoá xong rồi mới xoá cluster, vì stack cluster export security group mà nodegroup đang dùng. Ngày 20/11, xoá hai stack cùng lúc làm lệnh xoá cluster bị huỷ, phải chạy lại.

```powershell
$r = 'us-east-1'
$ng = 'eksctl-xora-eks-demo-nodegroup-ng-ondemand'
$ad = 'eksctl-xora-eks-demo-addon-vpc-cni'
$cl = 'eksctl-xora-eks-demo-cluster'
foreach ($s in $ng, $ad, $cl) { aws cloudformation update-termination-protection --no-enable-termination-protection --region $r --stack-name $s }
aws cloudformation delete-stack --region $r --stack-name $ng
aws cloudformation wait stack-delete-complete --region $r --stack-name $ng       # ~10 phút, đợi xong mới chạy tiếp
aws cloudformation delete-stack --region $r --stack-name $ad
aws cloudformation delete-stack --region $r --stack-name $cl
aws cloudformation wait stack-delete-complete --region $r --stack-name $cl       # ~10-15 phút
# OIDC provider không nằm trong stack, nên xoá riêng:
$oidc = aws iam list-open-id-connect-providers --query "OpenIDConnectProviderList[?contains(Arn,'oidc.eks.us-east-1')].Arn" --output text
$oidc   # xem đúng 1 ARN của cluster vừa xoá rồi mới xoá
aws iam delete-open-id-connect-provider --open-id-connect-provider-arn $oidc
```

Nếu account có nhiều cluster EKS, lệnh `list-open-id-connect-providers` sẽ ra nhiều ARN. Khi đó lấy ID OIDC từ `aws eks describe-cluster --name xora-eks-demo --query cluster.identity.oidc.issuer` **trước khi** xoá cluster.

## 4. Kiểm sau khi xoá

```powershell
$r = 'us-east-1'
aws eks list-clusters --region $r                                                     # không còn xora-eks-demo
aws cloudformation list-stacks --region $r --query "StackSummaries[?starts_with(StackName,'eksctl-xora') && StackStatus!='DELETE_COMPLETE'].[StackName,StackStatus]"   # []
aws ec2 describe-nat-gateways --region $r --filter Name=state,Values=available,pending --query "NatGateways[].NatGatewayId"   # []
aws ec2 describe-addresses --region $r --query "Addresses[].AllocationId"             # [] (hoặc chỉ EIP không thuộc demo)
aws ec2 describe-vpcs --region $r --filters Name=tag:alpha.eksctl.io/cluster-name,Values=xora-eks-demo --query "Vpcs[].VpcId"  # []
aws elbv2 describe-load-balancers --region $r --query "LoadBalancers[].LoadBalancerName"   # option B: không còn NLB của Grafana
```

Kiểm tra billing sau 1 ngày (Cost Explorer, lọc theo tag `Project=SDO-119`).

## 5. Những thứ KHÔNG xoá (để demo lần sau)

| Thứ | Lý do |
|---|---|
| IAM role `xora-eks-reader` | Connector EKS của Xora dùng nó. Tạo lại thì phải lấy lại trust policy với External ID |
| Connector EKS trên Xora | Tên cluster và region giữ nguyên, nên khi dựng lại chỉ cần Retry validation |
| Grafana Cloud stack, alert rule, contact point (option A) | Không tốn tiền ở Free tier |
| Correlation rule, Knowledge trên Xora | Dùng lại nguyên trạng |
| Budget 10 USD/tháng | Miễn phí, bắt lỗi quên xoá |

Nếu **dừng hẳn**, không demo nữa:
- Xoá role `xora-eks-reader`.
- Disconnect cả hai connector trên Xora.
- Xoá service account và token Grafana.
- Rotate ingest credential.
