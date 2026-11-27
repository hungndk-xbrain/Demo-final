# 04. Tính năng Xora Resolve dùng trong demo

Sắp theo thứ tự xuất hiện trong buổi demo. Cột "Nói với khách" là thông điệp; cột "Thực tế" là cách tính năng chạy, để trả lời câu hỏi kỹ thuật.

| # | Tính năng (màn hình) | Nói với khách | Thực tế / lưu ý |
|---|---|---|---|
| 1 | **Connectors** | Xora nối vào công cụ sẵn có, chỉ có quyền đọc, thu hồi được bất cứ lúc nào | Grafana: nhận alert và đọc metric/log/service graph từ 1 datasource. EKS: chỉ pull, quyền `get`/`list`, không Secret, không `exec`. Mỗi workspace có 1 connector mỗi loại |
| 2 | **Alerts** | Cảnh báo từ Grafana vào Xora ngay, rõ dịch vụ, cụm, mức độ, thời điểm | Webhook có `X-Ingest-Key`. Xora gán `SEV1–SEV4` từ mức gốc (warning = SEV3), không sửa được. Có link ngược về Grafana |
| 3 | **Correlation rules** | Gom nhiều cảnh báo cùng gốc thành một sự cố, không bị dội | Điều kiện viết bằng CEL, có window, minimum, group by và priority. Demo group theo `service` + `name`, nên CPU và RAM thành hai incident riêng |
| 4 | **Incidents** | Một chỗ duy nhất cho sự cố, có chủ và mức độ | Severity của incident (`critical/high/warning/low`) do người phân loại, khác với SEV của alert. Có Resolve và Close |
| 5 | **Run workflow (Investigation)** | Một nút, Xora tự điều tra | Các bước: Plan → CollectEvidence (tối đa 5 vòng) → AssessEvidence → ProposeRCA → Recommend → AwaitHITL. Mất khoảng 1,5–2 phút |
| 6 | **Execution Trace** | Minh bạch: thấy từng bước, từng lần gọi công cụ, từng tài liệu đã dùng | Mỗi bước có capability (`CAP.EVIDENCE_INVESTIGATOR`, `CAP.EVIDENCE_VERIFIER`, `CAP.RCA_ANALYST`, `CAP.RUNBOOK_ADVISOR`…), token và KB refs. Download được JSON trace |
| 7 | **Evidence / Investigation dossier** | Mỗi kết luận đều có bằng chứng, bấm vào là ra số liệu và log đúng lúc | Mã `EV-…` trỏ về đúng lần gọi connector. Nguồn lỗi được ghi là **Gaps**, không suy diễn "không thấy = không lỗi" |
| 8 | **AssessEvidence (verifier)** | Xora không đoán: thiếu bằng chứng thì nói thiếu | Quyết định RCA có được xác nhận không. Nếu thiếu thì RCA mang nhãn "Not Confirmed Root Cause" và đề xuất có thể là "No change". Verifier **có** đọc Knowledge (KB refs 2) |
| 9 | **RCA Review** | Nguyên nhân gốc, mức tin cậy, hướng xử lý | Mức tin cậy theo luật cố định (≥ 2 nguồn, trong khung giờ, không bị cắt dữ liệu); AI không tự nâng được. "Recommended action" chỉ là văn bản, **không bao giờ tự chạy** |
| 10 | **Knowledge (Settings → Knowledge)** | Xora xử lý theo đúng quy trình của đội anh chị | Truy xuất đoạn khớp ở bước verify, RCA và đề xuất. Có snapshot khi bắt đầu và versioning. "Locate in file" trỏ đúng đoạn. Chỉ là tham khảo, không phải bằng chứng |
| 11 | **HITL: Accept / Reject / Escalate** | Con người bấm nút cuối cùng, kèm lý do | Cần RCA ở trạng thái PROPOSED và ≥ 1 evidence được trích. Chỉ làm một lần, không hoàn tác. Ghi chú lưu ở tab **Audit** |
| 12 | **HITL Review (hàng chờ)** | Một hàng chờ duyệt cho mọi sự cố | Gom các investigation đang AwaitHITL. Phân quyền: Developer/Admin duyệt; `Strict review in production` khoá chỉ Admin |
| 13 | **Assistant (chat)** | Hỏi bằng lời thường: có cảnh báo nào không, điều tra INC-… | Đọc dữ liệu Xora, trả lời từ Knowledge kèm nguồn, chạy lệnh chỉ đọc trong sandbox. "Investigate INC-…" → **Confirm and start**. Biểu tượng robot vẫy tay khi có sự cố mở |
| 14 | **Memory (học có kiểm soát)** | Xora học từ sự cố cũ, nhưng bài học phải có người thứ hai duyệt | Draft → Submit as candidate → kiểm tự động → admin **khác** duyệt → đo trên sự cố cũ có và không có bài học → chỉ bật nếu tốt hơn. Rà soát 30 ngày, hết hạn 90 ngày. Mỗi workspace tách riêng |
| 15 | **Audit log** | Mọi quyết định lưu vết | Organization → Audit log, cộng tab Audit của từng investigation |
| 16 | **Blocked commands (EKS)** | Khách tự chặn thêm lệnh agent được chạy | Rule của Xora cố định cộng rule riêng của từng binding; ví dụ chặn `kubectl logs` |

## Ba điểm "trung thực" nên nhấn

1. **Không đoán mò:** thiếu bằng chứng thì báo "chưa đủ". Khi RCA chưa ở trạng thái PROPOSED, nút Accept bị khoá.
2. **Không giấu khoảng trống:** nguồn nào lỗi thì ghi vào Gaps, rồi vẫn điều tra tiếp từ các nguồn còn lại.
3. **Không tự chấm điểm:** mức tin cậy do luật quyết định, không do lời văn của AI.

## Giới hạn cần biết (đừng hứa quá)

- **Không đọc được env và resources từ connector EKS.** Phải dựa vào log `config_override` và kube-state-metrics trên Grafana.
- **Tool metrics không nhận PromQL.** Nó chỉ nhận `service_scope` và khung giờ, rồi trả về series cAdvisor gắn label service.
- **Log qua connector EKS chỉ hiện dòng warning và error.** Dòng info chỉ được đếm số lượng.
- **"Rollout undo" có thể quay về một revision lỗi.** Nếu revision trước đó cũng hỏng (ví dụ chạy CPU xong chuyển thẳng sang RAM), đề xuất rollback sẽ đưa lỗi CPU quay lại. Kiểm revision đích trước khi Accept.
- **Lỗi phía vendor còn mở:** issue `AGT.DECISION_INVALID` ở ProposeRCA (18/11) chưa có kết luận. Các run từ 19/11 đều qua được bước này.
