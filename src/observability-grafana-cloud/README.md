# observability: metrics, logs, alert rules, dashboard cho SDO-119

Thư mục này đẩy metrics và logs của cluster `xora-eks-demo` lên Grafana Cloud bằng Grafana Alloy (chart `grafana/k8s-monitoring` **4.6.1**), kèm alert rules và dashboard. Contract chi tiết: `.agent-team\specs\eks-load-sim\contracts\observability-contract.md` (v1.2).

Chỉ có traffic đi ra (HTTPS 443, qua NAT Gateway). Không mở cổng vào nào cho Grafana hay Xora.

## File trong thư mục

| File | Dùng để |
|---|---|
| `values-k8s-monitoring.yaml` | Values của chart: cluster name, 2 destination, 4 rule `service` cho metrics, label `service` cho log pod, cAdvisor 30s, requests/limits của Alloy |
| `install.ps1` / `uninstall.ps1` | Cài / gỡ (tạo namespace + Secret từ `.env`, `helm upgrade --install --version 4.6.1`) |
| `.env.example` | Mẫu biến môi trường, chỉ có placeholder. Sao chép thành `.env` (đã git-ignore) |
| `alert-rules.yaml` | 2 Grafana-managed alert rule: `EKSPodHighCPU`, `EKSPodHighMemory` |
| `dashboard.json` | Dashboard: node/pod CPU và memory, OOMKilled, restarts, log simulator |
| `render.ps1`, `rendered\` | `helm template` offline và output đã render (dùng `.env.example`) |

## Thứ tự sử dụng

1. **Tạo Grafana Cloud stack (Free)** và lấy các giá trị cho `.env`:
   - Prometheus: URL remote_write và username (instance ID).
   - Loki: URL push và username (instance ID).
   - Tạo **Cloud Access Policy** với realm là stack của bạn, scope `metrics:write` và `logs:write`, rồi tạo token (giá trị thật bắt đầu bằng `glc_`).
2. `Copy-Item .env.example .env`, điền 5 biến (bảng bên dưới). Không commit `.env`.
3. Cluster EKS (item b1) đã chạy, `kubectl config get-contexts` thấy context của cluster `xora-eks-demo`.
4. Xem trước kế hoạch: `.\install.ps1 -KubeContext <context> -DryRun`
5. Cài: `.\install.ps1 -KubeContext <context>` (script in kế hoạch và hỏi `yes`).
6. Kiểm tra: `kubectl --context <context> -n monitoring get pods` (alloy-metrics, alloy-logs, alloy-singleton, kube-state-metrics, node-exporter, alloy-operator đều Running).
7. Trong Grafana > Explore, chạy query ở mục "Kiểm tra dữ liệu" bên dưới.
8. Import alert rules, import dashboard (các mục dưới).
9. Tạo service account + token cho Xora, mời Hưng, điền form Xora.
10. Trước khi xoá cluster: `.\uninstall.ps1 -KubeContext <context>`.

## Biến môi trường (`observability\.env`)

| Biến | Ý nghĩa | Secret? |
|---|---|---|
| `GRAFANA_PROMETHEUS_URL` | URL remote_write, dạng `.../api/prom/push` | không |
| `GRAFANA_PROMETHEUS_USERNAME` | Instance ID của Prometheus | không |
| `GRAFANA_LOKI_URL` | URL push, dạng `.../loki/api/v1/push` | không |
| `GRAFANA_LOKI_USERNAME` | Instance ID của Loki | không |
| `GRAFANA_CLOUD_TOKEN` | Access Policy token (`metrics:write`, `logs:write`) | **có** |

`install.ps1` tạo Secret `grafana-cloud-credentials` (namespace `monitoring`) với 3 key: `prometheus-username`, `loki-username`, `token`. Token đi qua stdin của `kubectl apply`, không nằm trong tham số lệnh, không nằm trong values, không dùng `helm --set`. URL (không phải secret) truyền bằng `--set` để `.env` là nguồn duy nhất và values không phải sửa tay.

## Label `service`

- Metrics: 4 rule trong `destinations.grafana-metrics.metricProcessingRules` (chạy trước WAL): `service = container`; xoá nếu `container = POD`; `k8s-node` cho node-exporter; `k8s-node` cho kubelet/cadvisor/resources khi chưa có `service`.
- Logs pod: pod label `service` (đường chính), fallback `app.kubernetes.io/name`, rồi tên container.
- Cluster events: `service = k8s-events`.
- Quy ước cho workload của dự án: tên container = pod label `service` = pod label `app.kubernetes.io/name` (simulator: `load-simulator`).

## Kiểm tra dữ liệu (Grafana > Explore)

```promql
count by (service) (container_memory_working_set_bytes{cluster="xora-eks-demo", namespace="demo-load"})
count(node_memory_MemAvailable_bytes{cluster="xora-eks-demo", service="k8s-node"})
```
```logql
{cluster="xora-eks-demo", namespace="demo-load", service="load-simulator"}
```

## Import alert rules

Rule nằm trong `alert-rules.yaml` (folder `xora-demo`, group `sdo119-eks`, evaluate mỗi `1m`; `EKSPodHighCPU`: `A > 85`, pending `2m`; `EKSPodHighMemory`: `A > 80`, pending `1m`; No data = OK, Error = Error).

1. Grafana > Connections > Data sources, mở datasource Prometheus (Metrics) của stack, chép **UID** (trong URL `.../datasources/edit/<UID>`).
2. Tạo folder `xora-demo` (Dashboards > New > New folder) nếu chưa có.
3. Mở `alert-rules.yaml`, thay cả hai chỗ `PROMETHEUS_DS_UID` (mỗi rule có 2 chỗ: `datasourceUid` và `model.datasource.uid`) bằng UID vừa chép. Dùng Find/Replace: `PROMETHEUS_DS_UID` -> UID.
4. Import. Hai cách:
   - **API provisioning** (có thể cần chuyển file YAML thành JSON từng rule): dùng service account có quyền `alert.provisioning:write`, gọi `POST https://<stack>.grafana.net/api/v1/provisioning/alert-rules`. Token này chỉ đặt trong biến môi trường của máy bạn.
   - **UI**: Alerting > Alert rules > New alert rule, tạo từng rule theo bảng trên, dán PromQL từ `alert-rules.yaml` vào query A (instant), thêm Reduce `B = last(A)` và Threshold `C = B > 85` (hoặc `> 80`).
5. Giữ contact point mặc định. Không cần email hay Slack.

**Chưa kiểm thử:** định dạng file này được viết theo cấu trúc Grafana alerting provisioning nhưng chưa import thử vào Grafana thật (quy tắc của item này là không gọi Grafana Cloud). Nếu UI báo lỗi cấu trúc, dùng cách tạo tay bằng UI; PromQL, ngưỡng và pending period giống contract.

## Import dashboard

Grafana > Dashboards > New > Import > Upload `dashboard.json`. Khi import, chọn datasource Prometheus và Loki ở hai biến `DS_PROMETHEUS`, `DS_LOKI` (dashboard không hard-code UID). Biến `namespace` mặc định `demo-load`, biến `service` (cho panel log) mặc định `load-simulator`.

## Mời Hưng vào Grafana Cloud (Viewer)

1. Grafana Cloud portal (grafana.com) > stack > **Users** (hoặc trong Grafana: Administration > Users and access > Users > Invite).
2. Nhập email của Hưng, role **Viewer**, gửi invite.
3. Free tier cho 3 active user mỗi tháng. Chủ stack + Hưng = 2 user, còn dư 1.
4. Hưng nhận email, đặt tài khoản, vào được Explore, dashboard và Alert rules ở chế độ chỉ đọc.

## Điền form "Connect to Grafana" của Xora

1. Trong Grafana: Administration > Users and access > Service accounts > Add service account. Tên `xora-resolve-reader`, role **Viewer**. Add token, chép token (giá trị bắt đầu bằng `glsa_`). Token chỉ dán vào form Xora, không lưu vào file hay chat.
2. Lấy UID datasource Prometheus: Connections > Data sources.
3. Điền form:

| Field trong Xora | Giá trị |
|---|---|
| Connector name | `grafana-xora-eks-demo` |
| Grafana host | `https://<stack>.grafana.net` |
| Token | token của `xora-resolve-reader` |
| Datasource UID | UID datasource Prometheus (Metrics) |
| Label that names the service | `service` (giữ mặc định) |

Nếu Xora không thấy dữ liệu theo `service`, đổi field label thành `container` (phương án dự phòng, không phải sửa Alloy). Việc kiểm chứng kết nối thật là bước G3 của owner (contract mục 7.1).

## Giới hạn Free tier và chi phí

- Free: 10k active series, 50 GB log/tháng, retention 14 ngày, 3 user. Ước tính của contract (chưa đo): khoảng 2,100-3,400 series ở 2 node. Đo thật ở G3 bằng `grafanacloud_instance_active_series` trong datasource `grafanacloud-usage`.
- Log giới hạn ở namespace `demo-load`, `kube-system`, `monitoring`. Nếu cần ít log hơn, sửa `podLogsViaLoki.namespaces`.
- Mỗi GB đi qua NAT Gateway tốn 0.045 USD (contract mục 1).

## Render offline (không cần cluster)

```powershell
.\render.ps1     # helm template chart 4.6.1 với URL trong .env.example, ghi rendered\k8s-monitoring.yaml
```

## Xoá

`.\uninstall.ps1 -KubeContext <context>` gỡ release và Secret. Thêm `-DeleteNamespace` để xoá luôn namespace `monitoring`. Chạy trước khi xoá cluster. Dữ liệu đã đẩy lên Grafana Cloud tự hết hạn sau 14 ngày.
