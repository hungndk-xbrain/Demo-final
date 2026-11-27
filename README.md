# Bộ tài liệu cuối: demo Xora Resolve trên EKS

Cập nhật 20/11/2026, sau buổi demo 20/11 và khi cluster đã được xoá. Bộ này thay cho các file rải rác trong `demo\`, `SDO-119-handover\`, `xora-knowledge\` và `xora-eks\`. Các file cũ vẫn giữ để tra lịch sử. Đã xoá bản sao `.bat` trong `demo\` và thư mục `xora-eks\` (23/11/2026); dùng `final\src\`.

> **Lưu hành nội bộ.** Không gửi khách. Không có token, ingest key hay mật khẩu trong thư mục này.

## Đọc theo thứ tự

| File | Nội dung |
|---|---|
| [01-HA-TANG.md](01-HA-TANG.md) | Thông số hạ tầng, sơ đồ, chi phí |
| [02-DUNG-SERVER.md](02-DUNG-SERVER.md) | Dựng server để test. **Option A:** Grafana Cloud. **Option B:** Grafana chạy ngay trên EKS |
| [03-SETUP-XORA.md](03-SETUP-XORA.md) | Cấu hình trong Xora Resolve: connector, contact point, correlation rule, Knowledge |
| [04-TINH-NANG-XORA.md](04-TINH-NANG-XORA.md) | Các tính năng Xora dùng trong demo, giải thích từng cái |
| [05-CHUAN-BI-DEMO.md](05-CHUAN-BI-DEMO.md) | Chuẩn bị demo step by step và điều kiện thành công |
| [06-XOA-SAU-DEMO.md](06-XOA-SAU-DEMO.md) | Xoá sau demo, cho cả hai option |
| [07-KICH-BAN-DEMO-FINAL.md](07-KICH-BAN-DEMO-FINAL.md) | Kịch bản 15 phút: lời nói, thao tác, Q&A, dự phòng, checklist |

## Thư mục `src\`

| Thư mục | Dùng cho |
|---|---|
| `src\infra\` | Dựng và xoá cluster bằng eksctl (`cluster.yaml`, `up.ps1`, `down.ps1`, `check.ps1`, `budget.ps1`) |
| `src\observability-grafana-cloud\` | Option A: Alloy đẩy metric và log lên Grafana Cloud, kèm alert rule và dashboard |
| `src\observability-selfhost\` | Option B: Prometheus + Grafana trong cluster (**chưa chạy thử**) |
| `src\load-simulator\` | Service giả lập sự cố (Python), manifest `k8s\`, 14 unit test |
| `src\demo-scripts\` | 4 file `.bat`: kiểm tra, bắn CPU, chuyển RAM, dừng |
| `src\xora-eks\` | RBAC chỉ đọc cho connector EKS của Xora |
| `src\knowledge\` | 4 file Knowledge (bản v2) để upload vào Xora |

## Trạng thái ngày 20/11/2026

- **Đã xoá:** cluster `xora-eks-demo`, VPC, NAT Gateway, Elastic IP và OIDC provider. Đã kiểm, không còn gì sót.
- **Vẫn giữ:**
  - IAM role `xora-eks-reader`.
  - Grafana Cloud stack `cleverocean728`, gồm alert rule và contact point.
  - Phía Xora: connector Grafana và EKS, correlation rule, Knowledge.
  - Memory candidate `CAND-de50cc0e…`, đang chờ một admin khác duyệt.
- **Lần dựng lại:**
  - Cần tạo token Grafana mới, vì Secret cũ đã mất theo cluster.
  - Connector EKS sẽ báo lỗi kết nối cho tới khi cluster chạy lại. Không cần sửa gì bên Xora.
