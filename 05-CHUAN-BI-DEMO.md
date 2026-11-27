# 05. Chuẩn bị demo step by step và điều kiện thành công

`T0` = lúc bắt đầu nói. Các file `.bat` nằm trong `src\demo-scripts\`. Bấm đúp để chạy; kube context phải đang trỏ đúng cluster.

## 1. Điều kiện thành công (rút từ trace 7–18)

Một run được coi là **thành công** khi đủ tất cả các dòng sau:

| Kiểm tra | Đạt khi |
|---|---|
| Các bước | Plan → CollectEvidence → AssessEvidence → ProposeRCA → Recommend → AwaitHITL đều xanh |
| Bằng chứng | Có gọi metric qua Grafana và đọc EKS (pods, log, change events) thành công; thấy ReplicaSet mới và log `config_override` |
| Verifier | AssessEvidence kết luận đủ bằng chứng. Dấu hiệu: output token nhỏ (~97 token là đủ; ~317 token là đang liệt kê thiếu gì) |
| RCA | Trạng thái **PROPOSED**, đúng kịch bản (CPU: `RETRY_STRATEGY=aggressive`; RAM: `CACHE_EVICTION=off`), **không** có nhãn "Not Confirmed Root Cause" |
| Đề xuất | Là hành động từ runbook (gỡ env lỗi / rollback revision lỗi), không phải "No change" |
| Knowledge | Execution Trace → Tenant knowledge hiện đúng file v2; "Locate in file" trỏ đúng đoạn |
| HITL | Accept được, ghi chú hiện ở tab Audit |

### Năm điều kiện để đạt (bắt buộc)

1. **30 phút sạch trước khi bắn.** Tài nguyên sắp đo phải bình thường suốt 30 phút trước lúc alert Firing, và pod đã chạy ít nhất 30 phút. Trace 16 thất bại vì trong khung đó còn một pod cũ dùng ~0,95 core; trace 17 thành công vì baseline sạch.
2. **Revision trước phải sạch.**
   - Trước khi chuyển sang RAM, chạy `3-DUNG.bat`, đợi alert về Normal, rồi mới bấm `2-CHUYEN-RAM.bat`. Nếu không, revision ngay trước RAM là bản lỗi CPU, và Xora sẽ đề xuất "rollout undo" về chính bản lỗi đó (trace 18).
   - Cách demo liền mạch cũ (CPU rồi chuyển thẳng sang RAM) vẫn chạy được, nhưng phải đọc kỹ đề xuất và **không** Accept "rollout undo".
3. **Bấm Run khi lỗi còn chạy.** Lỗi tự tắt sau 30 phút. Bấm Run sau khi Firing 2–3 phút, khi lỗi còn ít nhất 5 phút nữa.
4. **Một kịch bản mỗi lần, không đụng vào pod.** Không restart, không đổi env khi investigation đang ở bước CollectEvidence (trace 10 đọc nhầm pod sạch). Chỉ bấm `2-CHUYEN-RAM` khi investigation 1 **đã sang Await HITL**.
5. **Knowledge là bản v2**, đã xoá bản v1.

Thống kê CPU từ khi dùng cách đổi env: 3 lần ra rollback (trace 12, run 22:00, trace 17) và 2 lần ra "No change" (trace 14, 16). Lúc bấm Run sớm hay muộn không quyết định kết quả; điều kiện 1 mới quyết định. Vì vậy **luôn chuẩn bị video dự phòng**.

## 2. Step by step

### T−1 ngày (hoặc sớm hơn)

| # | Việc | Kiểm |
|---|---|---|
| 1 | Dựng cluster và monitoring theo 02-DUNG-SERVER.md (option A hoặc B) | `check.ps1` PASS; Explore thấy metric `load-simulator` |
| 2 | Xora: Retry validation connector EKS; với option B thì cấu hình lại connector Grafana và contact point (03-SETUP-XORA.md) | Hai connector Active |
| 3 | Rehearsal đủ 15 phút: bắn CPU → Run → Accept → `3-DUNG` → đợi Normal → bắn RAM → Run | Đạt các tiêu chí ở mục 1 |
| 4 | Quay video run tốt nhất làm dự phòng; tải JSON trace | Có file video |
| 5 | Kiểm quota/credit của workspace | Đủ ít nhất 4 lượt điều tra |

### Ngày demo

| Mốc | Việc | Kiểm |
|---|---|---|
| **T−60'** | Chạy `3-DUNG.bat` (nếu còn env lỗi), rồi `kubectl -n demo-load rollout restart deploy/load-simulator` để xoá log rehearsal. **Từ giờ không đụng vào pod** | Pod mới Running |
| **T−30'** | `0-KIEM-TRA.bat`. Resolve mọi incident cũ trên Xora. Alert Grafana ở trạng thái Normal | "Sach: khong co bien loi"; log chỉ có `resource_snapshot` |
| **T−15'** | Mở sẵn các tab Xora: Connectors, Alerts, Incidents, Settings → Knowledge, HITL Review, Memory. Mở slide | |
| **T−6'** | Bấm **`1-BAN-CPU.bat`** | "DA BAN CPU"; sau ~75 giây log có `worker_hot_loop` |
| T−1' → T0 | Alert `EKSPodHighCPU` Firing, incident mới xuất hiện trên Xora | Alerts có SEV3 |
| T+0' → 3' | Slide: nỗi đau → hạ tầng → hai sự cố → luồng alert | |
| T+3' → 4' | Xora: Connectors → Alerts | |
| T+4' → 5' | Incidents → mở sự cố → **Run workflow** | Investigation chạy |
| T+5' → 6' | Overview, Execution Trace | |
| ~T+6' | Investigation 1 sang **Await HITL** → chạy `3-DUNG.bat` (cách an toàn) **hoặc** `2-CHUYEN-RAM.bat` (cách liền mạch, chấp nhận rủi ro ở điều kiện 2) | |
| T+6' → 8' | Settings → Knowledge: mở `runbook-highcpu.md` | |
| T+8' → 10,5' | RCA Review → evidence → Recommended action → Execution Trace "Locate in file" → **Accept RCA** kèm ghi chú → tab Audit | Accept được |
| T+10,5' → 11,5' | Assistant: "Any alerts firing?" → "Investigate INC-…" → Confirm and start | |
| T+11,5' → 13,5' | HITL Review, Memory; xử lý sự cố 2 nếu đã xong | |
| T+13,5' → 15' | Chốt 4 lớp HITL → Q&A. Chạy **`3-DUNG.bat`** | Alert về Normal sau 2–3 phút |

Lời nói chi tiết cho từng cảnh nằm ở `demo\KICH-BAN-DEMO.md` (v0.6) và `demo\THUYET-TRINH-DEMO.md`.

### Ghi chú Accept mẫu

- **CPU:** "Xác nhận: revision mới bật RETRY_STRATEGY=aggressive; log và metric khớp. Xử lý: gỡ env, bổ sung backoff trước khi bật lại."
- **RAM khi revision trước là bản lỗi CPU:** "Không rollout undo: revision trước có RETRY_STRATEGY=aggressive. Xử lý: gỡ CACHE_EVICTION=off bằng set env."

## 3. Phương án dự phòng

| Tình huống | Làm gì |
|---|---|
| RCA ra "No change" hoặc "Not Confirmed" | Nói: "Xora không đoán, thiếu bằng chứng thì nói thiếu", mở Gaps để chỉ ra. Sau đó mở video |
| Run Failed | Chuyển sang video |
| Alert không lên sau 6 phút | Kiểm rule trong Grafana và log simulator (`0-KIEM-TRA.bat`). Vẫn không có thì chuyển video |
| Assistant không hiện nút xác nhận | Mở Incidents, chọn sự cố 2, bấm Run |
| `1-BAN-CPU` báo "DUNG LAI" | Còn env lỗi cũ. Chạy `3-DUNG.bat`; lúc này baseline đã bẩn, nên dùng video |
| Lệnh dự phòng khi đổi env không chạy | Port-forward rồi gọi API: `kubectl -n demo-load port-forward svc/load-simulator 8080:8080`, sau đó `curl.exe -X POST "http://localhost:8080/cpu?percent=100&duration_seconds=900"` (RAM: `/mem?mb=450&duration_seconds=900`, dừng: `/stop`). Cách này không tạo revision mới, nên Xora dễ ra "No change" hơn |

## 4. Sau mỗi run, ghi lại

Giờ bắn, giờ Firing, ID incident, ID execution, trạng thái RCA, đề xuất, và file trace (Execution Trace → Download).
