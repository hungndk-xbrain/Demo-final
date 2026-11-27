# Ước tính chi phí SDO-119 (us-east-1, node private + 1 NAT Gateway)

Nguồn: design.md mục 3 (giá xem 2026-11-17; EC2/EBS theo bảng giá AWS publish 2026-11-14, NAT theo price list publish 2026-11-17). Đây là ước tính, không phải hoá đơn. Kiểm lại giá trên trang pricing của AWS trước khi tạo.

## Đơn giá dùng

| Hạng mục | Đơn giá |
|---|---|
| EKS control plane (standard support) | 0.10 USD/cluster/giờ |
| EKS control plane (extended support, cần tránh) | 0.60 USD/cluster/giờ |
| EC2 t3.medium Linux On-Demand | 0.0416 USD/giờ |
| EBS gp3 | 0.08 USD/GB-tháng |
| NAT Gateway | 0.045 USD/giờ + 0.045 USD/GB dữ liệu đi qua |
| Public IPv4 (Elastic IP của NAT) | 0.005 USD/giờ |
| T3 Unlimited surplus credit | 0.05 USD/vCPU-giờ |
| AWS Budgets (chỉ cảnh báo) | 0 USD |

## Chi phí nền (2 node On-Demand, 1 NAT)

| Khoản | Cách tính | USD/giờ | 8 giờ | 24 giờ |
|---|---|---|---|---|
| EKS control plane | 1 x 0.10 | 0.1000 | 0.800 | 2.400 |
| EC2 2 x t3.medium | 2 x 0.0416 | 0.0832 | 0.666 | 1.997 |
| EBS gp3 2 x 30 GiB | 60 x 0.08 / 730 | 0.0066 | 0.053 | 0.158 |
| NAT Gateway (giờ) | 1 x 0.045 | 0.0450 | 0.360 | 1.080 |
| Elastic IP của NAT | 1 x 0.005 | 0.0050 | 0.040 | 0.120 |
| NAT xử lý dữ liệu (egress Grafana Cloud, ước tính <= 0.03 GB/giờ) | 0.03 x 0.045 | 0.0014 | 0.011 | 0.032 |
| **Tổng nền** | | **0.2412** | **1.93** | **5.79** |

Khoản phát sinh:
- Pull image lúc `up`: 1-2 GB qua NAT, khoảng 0.05-0.09 USD mỗi lần dựng (ước tính).
- T3 surplus credit khi có tải: 0 đến khoảng 0.035 USD mỗi giờ có tải (ước tính). Surplus chưa trả hết bị tính khi xoá instance.
- Scale lên 3 node: thêm khoảng 0.0449 USD/giờ.

## Nếu để quên

| Tình huống | USD/giờ | USD/ngày | USD/30 ngày |
|---|---|---|---|
| Cả cluster còn chạy | 0.2412 | 5.79 | 174 |
| Chỉ còn NAT Gateway + Elastic IP (cluster đã xoá nhưng NAT sót) | 0.05 | 1.20 | 36 |
| Cluster rơi vào extended support | + 0.50 | + 12 | + 360 |

Biện pháp: `down.ps1` kiểm NAT = 0 sau khi xoá; `budget.ps1` (10 USD/tháng, cảnh báo 50/80/100%); tag `DeleteAfter=2026-11-21`; `check.ps1 -AfterDown`.

## Phương án Spot (chưa build, ghi cho sau)

Tổng khoảng 0.186 USD/giờ (1.49 USD cho 8 giờ, 4.46 USD/24 giờ), tiết kiệm khoảng 23% vì control plane và NAT chiếm phần lớn. Giá Spot t3.medium khoảng 0.014 USD/giờ là ước tính, cần kiểm bằng `aws ec2 describe-spot-price-history`.
