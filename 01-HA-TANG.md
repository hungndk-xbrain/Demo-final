# 01. Thông số hạ tầng

## Sơ đồ

```
                         ┌───────────────────── AWS us-east-1, VPC (eksctl) ─────────────────────┐
                         │  EKS xora-eks-demo (K8s 1.37, standard support)                        │
                         │  ┌───────────── node group ng-ondemand: 2 x t3.medium, private ─────┐ │
                         │  │ ns demo-load : load-simulator (1 pod)                              │ │
                         │  │ ns monitoring: A = Alloy + kube-state-metrics + node-exporter      │ │
                         │  │                B = Prometheus + Grafana + kube-state-metrics       │ │
                         │  └────────────────────────────────────────────────────────────────────┘ │
                         │  1 NAT Gateway (+1 EIP) ── egress ─┐       B: NLB public (HTTPS 443) ───┼──┐
                         └────────────────────────────────────┼────────────────────────────────────┘  │
                                                              ▼                                       │
    A: Grafana Cloud (Prometheus + Loki + Alerting) ── webhook (X-Ingest-Key) ──▶ Xora Resolve ◀──────┘
                                                                                 │  đọc ngược (chỉ đọc):
                                                                                 │  Grafana API, EKS API
```

## Thành phần

| Lớp | Giá trị |
|---|---|
| Account / region | AWS `629149146950`, `us-east-1` |
| Cluster | EKS `xora-eks-demo`, K8s **1.37**, `upgradePolicy: STANDARD` (tránh extended support 0,60 USD/giờ), auth mode `API` (access entry), OIDC bật |
| Mạng | 1 VPC, subnet public + private, **1 NAT Gateway**; node ở private subnet, không có IPv4 public; endpoint API public + private |
| Add-on | vpc-cni (IRSA), kube-proxy, coredns, metrics-server |
| Node | `ng-ondemand`: t3.medium On-Demand (2 vCPU, 4 GiB; allocatable ~1930m / 3,2 GiB), AL2023, gp3 30 GiB mã hoá, IMDSv1 tắt. min 1 / desired 2 / max 3, **scale tay** (`scale.ps1`), không autoscaler |
| App demo | Deployment `load-simulator`, ns `demo-load`, 1 replica, image `python:3.14-slim`, code mount từ ConfigMap, Service ClusterIP 8080 (không public). Request 250m / 128Mi, **limit 1 core / 512Mi**. Non-root, read-only FS |
| Giám sát A | Grafana Alloy (chart `grafana/k8s-monitoring` 4.6.1) → Grafana Cloud Prometheus + Loki. Scrape 60s, cAdvisor 30s. Label `service` = tên container |
| Giám sát B | `kube-prometheus-stack`: Prometheus (scrape 30s, giữ 3 ngày, emptyDir) + Grafana sau NLB HTTPS. Không có Loki |
| Alert | `EKSPodHighCPU`: CPU > 85% limit trong 2 phút. `EKSPodHighMemory`: working set > 80% limit trong 1 phút. Đánh giá mỗi 1 phút, `severity=warning` (Xora gán SEV3), `cluster=xora-eks-demo`, No data = OK |
| Quyền Xora vào EKS | IAM role `xora-eks-reader` (trust có ExternalId, chỉ `eks:DescribeCluster`) → access entry vào group `xora-reader` → ClusterRole chỉ `get`/`list`. Không đọc Secret hay ConfigMap, không `exec` |
| Quyền người | Người chạy `up` là cluster admin. `hungndk` có admin AWS; nếu người khác tạo cluster thì chạy `access-entry-hung.ps1` |

## Hai kịch bản sự cố

Lỗi đến từ một lần **đổi cấu hình** (env trên Deployment), nên Xora thấy được một revision mới, giống một lần deploy hỏng thật.

| | HighCPU | HighRAM |
|---|---|---|
| Kích lỗi | `RETRY_STRATEGY=aggressive` (`1-BAN-CPU.bat`) | `CACHE_EVICTION=off` (`2-CHUYEN-RAM.bat`) |
| Diễn biến | Lỗi bắt đầu ~75 giây sau khi pod mới chạy, tự tắt sau 30 phút (env vẫn còn) | (như bên trái); RAM tăng dần tới ~490 MB trong ~2 phút |
| Log (warning) | `config_override` lúc pod khởi động → `worker_hot_loop` (có `cause`) → `cpu_saturation` mỗi 30 giây | `config_override` → `cache_unbounded_growth` → `memory_pressure` mỗi 30 giây |
| Log nền (info) | `resource_snapshot` mỗi 60 giây (CPU %, working set, limit) | (như bên trái) |
| Alert Firing | ~5 phút sau khi bắn | ~5 phút sau khi bắn |
| Pod / node | Bị throttle ở 1 core, 0 restart, node không pressure | ~490 MB / 512Mi, 0 restart (cố ý giữ dưới limit, không OOMKilled) |
| Dự phòng | API trong pod: `POST /cpu?percent=100&duration_seconds=900` | `POST /mem?mb=450&duration_seconds=900` |

Baseline: CPU < 5% limit, working set 30–50 MB, không có dòng warning.

## Chi phí (ước tính, us-east-1)

| Khoản | USD/giờ | USD/ngày |
|---|---|---|
| EKS control plane | 0,100 | 2,40 |
| 2 x t3.medium | 0,083 | 2,00 |
| EBS gp3 2 x 30 GiB | 0,007 | 0,16 |
| NAT Gateway + EIP | 0,050 | 1,20 |
| Dữ liệu qua NAT (A: đẩy lên Grafana Cloud) | ~0,001 | ~0,03 |
| **Tổng option A** | **~0,24** | **~5,8** |
| Option B cộng thêm: NLB (~0,0225/giờ + LCU) | ~0,03 | ~0,7 |
| **Tổng option B** | **~0,27** | **~6,5** |

- **Grafana Cloud Free:** 10k active series, 50 GB log/tháng, giữ 14 ngày, 3 user. Demo dùng khoảng 2–3,4k series.
- **Rủi ro để quên:** nếu cluster còn chạy, tốn ~174 USD/30 ngày. Nếu cluster đã xoá nhưng NAT còn sót, tốn ~36 USD/30 ngày.
- **Chặn chi phí:** `budget.ps1` đặt ngân sách 10 USD/tháng, cảnh báo ở 50/80/100%. Thêm tag `DeleteAfter` trên cluster.
- **Đơn giá:** chi tiết trong `src\infra\cost-estimate.md`.
