# 02. Dựng server để test

Mọi lệnh chạy trong PowerShell, từ thư mục `final\src\`. Dựng xong cluster mất 15–20 phút. Kể từ lúc đó tính tiền (01-HA-TANG.md).

## 0. Chuẩn bị máy (một lần)

| Công cụ | Ghi chú |
|---|---|
| `aws` CLI v2 | Đã có. Profile trỏ account `629149146950` (`aws sts get-caller-identity`) |
| `eksctl` | **Chưa có trên máy.** Cài: `winget install eksctl.eksctl` (hoặc tải bản Windows từ GitHub eksctl-io). Đã kiểm với 0.231.0 |
| `kubectl` | Đã có (bản của Docker Desktop) |
| `helm` | **Chưa có.** Cài: `winget install Helm.Helm` |

```powershell
$env:AWS_PROFILE = "default"            # bắt buộc, script báo lỗi nếu trống; đổi nếu dùng profile khác
.\infra\budget.ps1 -Email "<email>"     # một lần cho account, nếu chưa có budget
```

## 1. Phần chung cho cả hai option

### 1.1. Tạo cluster

Sửa tag `DeleteAfter` trong `infra\cluster.yaml` thành ngày định xoá, rồi chạy:

```powershell
.\infra\up.ps1      # in identity, kiểm version 1.37 còn standard support, hỏi gõ yes
.\infra\check.ps1   # mọi dòng phải PASS: node Ready, add-on ACTIVE, đúng 1 NAT, node không IPv4 public
```

- **Quyền:** `cluster.yaml` đã khai sẵn access entry cho role `xora-eks-reader` (group `xora-reader`). Người chạy `up` tự là admin. Nếu người tạo không phải `hungndk`, chạy thêm `.\infra\access-entry-hung.ps1 -PrincipalArn arn:aws:iam::629149146950:user/hungndk`.
- **Kube context:** `up` ghi context vào kubeconfig. Kiểm bằng `kubectl config current-context`, phải ra `...:cluster/xora-eks-demo` hoặc tên eksctl đặt.
- **Role `xora-eks-reader`:** role IAM này tồn tại độc lập với cluster và vẫn còn. Nếu ai đó đã xoá nó, tạo lại theo tab **Assume role** trong drawer connector EKS của Xora (03-SETUP-XORA.md mục 2).

### 1.2. RBAC cho Xora

```powershell
kubectl apply -f .\xora-eks\xora-reader-rbac.yaml
kubectl auth can-i list pods -A --as=x --as-group=xora-reader      # yes
kubectl auth can-i get secrets -A --as=x --as-group=xora-reader    # no
```

File trong repo đã theo ClusterRole hiện tại của docs Xora (23/11/2026): `get`/`list` pods, events, namespaces, jobs, hpa, ingresses…, đủ cho cả tool có sẵn lẫn Run command (`get pod -o yaml`, `describe`, `events`). Nếu panel **Kubernetes access** của drawer EKS hiện bản khác thì lấy bản trong drawer.

### 1.3. Deploy simulator

```powershell
cd .\load-simulator
python -m unittest discover -s tests        # 14 test pass (có test kiểm configmap.yaml khớp simulator.py)
kubectl apply -f .\k8s\namespace.yaml
kubectl apply -f .\k8s\configmap.yaml
kubectl apply -f .\k8s\deployment.yaml
kubectl apply -f .\k8s\service.yaml
kubectl -n demo-load rollout status deployment/load-simulator
cd ..
.\demo-scripts\0-KIEM-TRA.bat               # pod Running, "Sach: khong co bien loi"
```

Nếu sửa `simulator.py`, chạy `.\generate-configmap.ps1`, sau đó `kubectl apply -f k8s\configmap.yaml` và `kubectl -n demo-load rollout restart deploy/load-simulator`.

## 2. Option A: Grafana Cloud (đã dùng cho demo 20/11, đã kiểm)

Metric và log được Alloy **đẩy ra** Grafana Cloud qua NAT. Cluster không mở cổng vào nào. Alert do Grafana Cloud đánh giá và gửi webhook sang Xora.

### A1. Grafana Cloud stack

Stack `cleverocean728` (`https://cleverocean728.grafana.net`) vẫn còn. Datasource Prometheus `grafanacloud-cleverocean728-prom` có UID `grafanacloud-prom`. Nếu cần stack mới, tạo bản Free rồi lấy URL và instance ID của Prometheus và Loki.

### A2. Token đẩy dữ liệu (tạo mới mỗi lần dựng)

Vào grafana.com → stack → **Access Policies**. Tạo policy cho realm là stack đó, scope `metrics:write` và `logs:write`, rồi tạo token (bắt đầu bằng `glc_`). Xoá token cũ của lần trước.

```powershell
cd .\observability-grafana-cloud
Copy-Item .env.example .env      # điền 5 biến: PROMETHEUS_URL/USERNAME, LOKI_URL/USERNAME, GRAFANA_CLOUD_TOKEN
.\install.ps1 -KubeContext (kubectl config current-context) -DryRun
.\install.ps1 -KubeContext (kubectl config current-context)     # gõ yes
kubectl -n monitoring get pods                                   # alloy-*, kube-state-metrics, node-exporter Running
cd ..
```

`.env` đã nằm trong `.gitignore`. Token chỉ đi vào Secret `grafana-cloud-credentials` qua stdin, không lưu vào values. Xoá file `.env` sau khi cài xong.

### A3. Kiểm dữ liệu (Grafana → Explore)

```promql
count by (service) (container_memory_working_set_bytes{cluster="xora-eks-demo", namespace="demo-load"})
kube_pod_container_resource_limits{namespace="demo-load", container="load-simulator"}
```

Kết quả phải có `service="load-simulator"`, limit CPU = 1 và memory = 536870912.

### A4. Alert rule và dashboard

Hai rule `EKSPodHighCPU` và `EKSPodHighMemory` (folder `xora-demo`, group `sdo119-eks`) vẫn còn trên stack. Chúng ở trạng thái Normal / No data khi chưa có cluster. Nếu dùng stack mới, tạo lại bằng tay theo bảng và PromQL trong `observability-grafana-cloud\README.md` mục "Import alert rules":

- Query A kiểu Instant, Reduce `last`, Threshold `> 85` hoặc `> 80`.
- Pending 2 phút (CPU) hoặc 1 phút (RAM).
- Label `severity=warning` và `cluster=xora-eks-demo`.
- No data = OK, Error = Error.

Dashboard (tuỳ chọn): Dashboards → Import → `dashboard.json`.

Contact point và notification policy sang Xora: xem 03-SETUP-XORA.md mục 3.

## 3. Option B: Grafana chạy ngay trên EKS (CHƯA CHẠY THỬ)

Mọi thứ nằm trong cluster: Prometheus thu metric, Grafana đánh giá alert và gửi webhook sang Xora qua NAT. **Khác biệt lớn nhất:** Xora là SaaS, nên phải gọi được API của Grafana từ internet. Grafana phải có **URL HTTPS public**.

| | Option A (Grafana Cloud) | Option B (tự host) |
|---|---|---|
| Xora đọc Grafana | Qua `*.grafana.net` sẵn có | Phải mở NLB public + domain + cert ACM |
| Log | Loki trên Cloud (Xora không dùng, chỉ để người xem) | Không có Loki. Log cho Xora vẫn lấy từ connector EKS |
| Mất dữ liệu khi xoá cluster | Không (giữ 14 ngày) | Mất hết (emptyDir) |
| Label service cho Xora | `service` | `container` (label `service` của Prometheus Operator là tên Service bị scrape, ví dụ `kps-kube-prometheus-stack-kubelet`) |
| Chi phí thêm | 0 (Free tier) | NLB ~0,7 USD/ngày, cùng RAM node cho Prometheus và Grafana (~1,5 GiB) |
| Bảo mật | Không mở cổng vào cluster | Grafana lộ ra internet. Khoá bằng `loadBalancerSourceRanges` (cần IP đi ra của Xora, hỏi vendor) và mật khẩu admin mạnh |

### B1. Domain và cert

- Cần một domain đã có, ví dụ `grafana-demo.<domain>`.
- Tạo cert ACM ở `us-east-1` cho domain đó, xác thực bằng DNS.
- Ghi lại ARN của cert.

### B2. Cài

Thay `GRAFANA_DOMAIN` và `ACM_CERT_ARN` trong `observability-selfhost\values-kube-prometheus-stack.yaml`, rồi chạy:

```powershell
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
$pw = Read-Host -AsSecureString "Grafana admin password"   # gõ tay, không lưu file
helm upgrade --install kps prometheus-community/kube-prometheus-stack -n monitoring --create-namespace `
  -f .\observability-selfhost\values-kube-prometheus-stack.yaml `
  --set grafana.adminPassword=$([Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($pw)))
kubectl -n monitoring get pods
kubectl -n monitoring get svc kps-grafana     # lấy EXTERNAL-IP (hostname NLB)
```

- **DNS:** tạo bản ghi CNAME `GRAFANA_DOMAIN` trỏ tới hostname NLB.
- **Kiểm:** mở `https://GRAFANA_DOMAIN`, đăng nhập `admin`.
- **Subnet public:** NLB cần subnet public có tag `kubernetes.io/role/elb=1`. eksctl đã gắn sẵn tag này.

### B3. Kiểm dữ liệu (Grafana → Explore, datasource Prometheus)

```promql
container_memory_working_set_bytes{namespace="demo-load", container="load-simulator"}
kube_pod_container_resource_limits{namespace="demo-load", container="load-simulator"}
```

Lấy UID của datasource Prometheus: Connections → Data sources → Prometheus, UID là phần cuối của URL.

### B4. Alert rule (tạo bằng tay trong Grafana)

- Tạo folder `xora-demo` và group `sdo119-eks`, interval 1m.
- Cấu hình chung như option A: label `severity=warning`, `cluster=xora-eks-demo`; No data = OK; Error = Error.
- PromQL khác bản A ở hai chỗ:
  - **Bỏ filter `cluster`:** dữ liệu tự host không có label `cluster`.
  - **Đặt lại `service` = tên container:** để alert gửi sang Xora mang đúng tên service.

`EKSPodHighCPU` (Threshold > 85, pending 2m):

```promql
label_replace(
  100 * sum by (namespace, pod, container) (rate(container_cpu_usage_seconds_total{namespace="demo-load", container!=""}[2m]))
      / sum by (namespace, pod, container) (kube_pod_container_resource_limits{namespace="demo-load", resource="cpu"}),
  "service", "$1", "container", "(.*)")
```

`EKSPodHighMemory` (Threshold > 80, pending 1m):

```promql
label_replace(
  100 * max by (namespace, pod, container) (container_memory_working_set_bytes{namespace="demo-load", container!=""})
      / max by (namespace, pod, container) (kube_pod_container_resource_limits{namespace="demo-load", resource="memory"}),
  "service", "$1", "container", "(.*)")
```

### B5. Rủi ro đã biết của option B

- **Cert Grafana:** Xora phải gọi được Grafana qua HTTPS với cert hợp lệ. Cert self-signed nhiều khả năng bị từ chối, nên dùng ACM.
- **Dữ liệu cho bước verify:** Prometheus dùng emptyDir. Nếu pod Prometheus restart thì mất baseline 30 phút trước sự cố, và verifier của Xora sẽ báo thiếu bằng chứng (05-CHUAN-BI-DEMO.md, điều kiện 1).
- **Grafana lộ ra internet:** chưa có danh sách IP của Xora gateway thì Grafana mở cho mọi người, chỉ còn đăng nhập bảo vệ. Gỡ ngay sau demo.
- **Gỡ trước khi xoá cluster:** Service LoadBalancer tạo NLB nằm ngoài CloudFormation. Phải `helm uninstall` trước khi xoá cluster, nếu không NLB sẽ chặn việc xoá VPC (06-XOA-SAU-DEMO.md).
