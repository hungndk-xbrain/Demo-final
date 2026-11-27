# 03. Setup trong Xora Resolve

Workspace (tenant): `TENANT-A-CUSTOMER-DEMO-1`. Cần quyền **workspace admin** để thêm connector, Knowledge và correlation rule.

Trạng thái 20/11: mọi cấu hình dưới đây **đã có sẵn** trên Xora. Lần dựng lại chỉ cần làm những dòng có dấu ⟳.

| # | Việc | Làm lại khi dựng lại? |
|---|---|---|
| 1 | Connector Grafana | Option A: không. ⟳ Option B: có (đổi host, UID, label) |
| 2 | Connector EKS | Không: tên cluster, region và role giữ nguyên. Chỉ cần ⟳ Retry validation |
| 3 | Contact point + notification policy trong Grafana | Option A: không. ⟳ Option B: có (Grafana mới) |
| 4 | Correlation rule | Không |
| 5 | Knowledge | Không, trừ khi sửa file |
| 6 | Cài đặt workspace | Không |

## 1. Connector Grafana

**Connectors → Grafana → Connect.** Mỗi workspace chỉ có **một** connector Grafana, và connector đó chỉ query **một** datasource.

1. **Trong Grafana:** vào Administration → Users and access → Service accounts → Add.
   - Tên `xora-resolve-reader`, role **Viewer**.
   - Add token (bắt đầu bằng `glsa_`). Chỉ dán token vào form Xora, không lưu ra file hay chat.
   - Role Viewer đủ cho `alert.rules:read` và query datasource, nhưng không tạo được contact point. Khi đó Xora báo `Manual setup needed`, và bạn làm mục 3 bằng tay. Đây là cách đang dùng, quyền ít nhất.
2. **Điền form:**

| Field | Option A (Grafana Cloud) | Option B (tự host) |
|---|---|---|
| Connector name | `grafana-xora-eks-demo` | như bên trái |
| Grafana host | `https://cleverocean728.grafana.net` | `https://GRAFANA_DOMAIN` |
| Token | token `xora-resolve-reader` | như bên trái (tạo trong Grafana tự host) |
| Datasource UID | `grafanacloud-prom` (Prometheus) | UID datasource Prometheus trong cluster |
| Label that names the service | `service` | `container` |

- **Datasource:** giữ datasource Prometheus, đừng đổi sang Loki. Đổi sang Loki thì mất metric. Log cho Xora đã có từ connector EKS (`pods/log`).
- **Log trong Grafana báo "Not log data":** đây là điều bình thường, không phải thiếu bằng chứng.
- **Connector hiện tại:** `CONN-GRAFANA-1-C0F30572`.
- **Option B:** vì mỗi workspace chỉ có một connector Grafana, phải **Disconnect** connector cũ rồi Connect lại với host mới.

## 2. Connector EKS

**Connectors → EKS → Connect**, tab **Assume role**.

| Field | Giá trị |
|---|---|
| AWS region | `us-east-1` |
| Name of the EKS cluster | `xora-eks-demo` |
| Role ARN | `arn:aws:iam::629149146950:role/xora-eks-reader` |

Có ba lớp quyền, đã dựng sẵn:
1. **IAM role** `xora-eks-reader`: trust policy với Gateway principal và **External ID** của workspace (lấy từ tab Assume role), permissions chỉ có `eks:DescribeCluster` (inline policy `eks-describe-xora-eks-demo`).
2. **Access entry** của role đó vào group `xora-reader`. Đã khai trong `src\infra\cluster.yaml`, nên `up` tự tạo.
3. **ClusterRole + ClusterRoleBinding** `xora-reader`: apply ở bước 02 mục 1.2.

Sau khi dựng lại: mở drawer EKS và bấm **Retry validation** (hoặc Test connection). Connector hiện tại là `CONN-EKS-1-B63EB414`.

- **Validation xanh không có nghĩa là đủ quyền:** validation không kiểm quyền Kubernetes. Thiếu access entry hay RBAC thì connector vẫn Active, nhưng sẽ thiếu bằng chứng lúc điều tra. Luôn chạy lệnh `kubectl auth can-i` ở bước 02 mục 1.2.
- **EKS không gửi alert:** connector này chỉ để Xora đọc (pull-only).

## 3. Đường alert: contact point và notification policy trong Grafana

Alert đi vào Xora bằng **webhook** từ Grafana.

1. **Lấy ingest credential:** trong Xora, mở drawer Grafana → **Setup & delivery** → **Get / rotate ingest credential** → **Rotate now**. Chép credential; nó chỉ hiện một lần. Rotate sẽ làm hỏng credential cũ, nên với option A, nếu contact point vẫn chạy thì **đừng rotate**.
2. **Trong Grafana:** vào Alerting → Contact points → New, loại **Webhook**.
   - URL là **Ingest URL** trong drawer, dạng `https://<ingest host>/ingest/v1/<slug>`.
   - Header **`X-Ingest-Key: <credential>`**. Hướng dẫn trong drawer có thể ghi `X-API-KEY`, nhưng Xora không đọc header đó cho Grafana; phải dùng `X-Ingest-Key`.
3. **Notification policy:** vào Alerting → Notification policies, thêm policy con **không có matcher**, gửi tới contact point vừa tạo. Không matcher = Grafana chuyển **mọi** alert sang Xora, không lọc gì ở Grafana. Việc lọc alert nào thành incident nằm ở correlation rule (mục 4).
   - Tuỳ chọn, chưa dùng: cấp `alert.provisioning:read/write` cho service account (mức Admin) thì Xora tự tạo contact point, badge `Alerts live`, bỏ được bước 1–2. Policy thì Xora không tự sửa, vẫn phải làm bước 3.
4. **Xác nhận trong Xora:** quay lại drawer, bấm **I've configured this manually**.
5. **Kiểm:** bắn một kịch bản (05-CHUAN-BI-DEMO.md). Alert phải hiện trong **Alerts** của Xora với `SEV3`.

Xora quy đổi mức của Grafana: `critical`, `high`, `error` = SEV2 (High); `warning` = SEV3; `info`, `low` = SEV4. SEV1 chỉ cho `sev1`, `p1`. Alert `warning` **không tự mở incident**, nên cần correlation rule ở mục 4.

## 4. Correlation rule

**Correlation rules → Create rule:**

| Field | Giá trị |
|---|---|
| Name | `EKS demo – pod resource` |
| Condition (CEL) | `service.isEqual("load-simulator") && labels.get("cluster").isEqual("xora-eks-demo")` |
| Minimum alerts | `1` |
| Window | `30 min` |
| Group by | `service`, `name` (để HighCPU và HighRAM thành hai incident riêng) |
| Environment | Every |
| Priority | `5` |

Bấm **Check rule** rồi **Create rule**. Rule chỉ mở incident cho alert `FIRING`. Alert không khớp rule nào vẫn hiện ở **Alerts** nhưng không mở incident.

Vì Grafana chuyển mọi alert, rà 4 rule **System default** của workspace. Rule `Severe alert` (priority 40) mở incident cho alert Critical/High đầu tiên của mỗi service: alert demo là `warning` (SEV3) nên không dính, nhưng alert critical/high khác trên stack sẽ thành incident. Tắt rule đó nếu không muốn.

Lưu ý khi sửa rule:
- Không đổi được Group by khi rule đang nuôi một incident mở. Resolve incident đó trước.
- Bản lưu sau cùng thắng, Xora không giữ lịch sử phiên bản của rule.

## 5. Knowledge

**Settings → Knowledge**, collection **`EKS demo runbooks`**. Upload 4 file trong `src\knowledge\`:

| File | Vai trò |
|---|---|
| `01-demo-load-overview.md` | Hệ thống: tài nguyên, baseline, alert, cấu hình lỗi đã biết, 4 quy tắc đọc sự cố |
| `02-telemetry-demo-load.md` | Câu hỏi nào trả lời bằng tín hiệu nào, qua connector nào (kèm PromQL kube-state-metrics); giới hạn của từng connector |
| `runbook-highcpu.md` | Triệu chứng → kiểm tra có rẽ nhánh → xử lý → cách verify |
| `runbook-highram.md` | (như trên, cho RAM) |

- **Xoá bản v1 trước khi upload.** Hai file v1 là `runbook-highcpu-load-simulator.md` và `runbook-highram-load-simulator.md`. Tài liệu cũ vẫn có thể được chọn khi Xora truy xuất.
- **Không upload tài liệu nội bộ:** không upload `HANDOVER-KNOWLEDGE-BASE.md` hay các file trong `final\`. Không upload file có token hoặc dữ liệu khách.
- **Định dạng chấp nhận:** PDF, TXT, MD, HTML, CSV, DOCX, XLSX; tối đa 50 MB mỗi file, 50 file mỗi lần upload.
- **Knowledge được dùng ở đâu:** ở các bước AssessEvidence (verifier), ProposeRCA và Recommend. Xem trong Execution Trace → **Tenant knowledge** → **Locate in file**. Knowledge chỉ là **tham khảo**: mức tin cậy do luật cố định quyết định (≥ 2 nguồn, đúng khung giờ), runbook không nâng được.

## 6. Cài đặt workspace liên quan demo

| Mục | Giá trị / ghi chú |
|---|---|
| Members | Người duyệt RCA cần role Developer hoặc Admin. Viewer chỉ xem |
| `Strict review in production` | Công tắc trong Settings. Khi bật, chỉ Admin được duyệt RCA ở môi trường Production. Demo không cần bật, chỉ nhắc khi nói về 4 lớp HITL |
| Learning Loop / Memory | Ghi nhận lúc trước là đang tắt. Lesson đã gửi (`CAND-de50cc0e…`: "kiểm revision đích trước khi đề xuất rollout undo") cần **một admin khác** duyệt |
| Quota | Settings → Usage and quota: mỗi lượt điều tra tốn credit. Xem trước buổi demo |
