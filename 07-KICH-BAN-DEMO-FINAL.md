# 07. Kịch bản demo final (15 phút)

Bản chốt dựa trên v0.6 (`demo\KICH-BAN-DEMO.md`), sửa theo kết quả trace 16–18 và buổi demo 20/11.

- **Slide:** https://claude.ai/artifact/3hqAhGthogpbNDHfeVDM7R. Dùng 7 slide chính; bỏ slide `pilot`; `appx-tech` chỉ mở khi khách hỏi sâu.
- **Ký hiệu:** `T0` = lúc bắt đầu nói. 🖱 = thao tác. 💬 = lời nói. *KT* = trả lời khi khách kỹ thuật hỏi.

## Khác gì so với v0.6

| # | Thay đổi | Vì sao |
|---|---|---|
| 1 | Bấm **`3-DUNG.bat` rồi mới `2-CHUYEN-RAM.bat`**, không chuyển thẳng từ CPU sang RAM | Chuyển thẳng làm revision trước bản RAM là bản lỗi CPU, nên Xora đề xuất "rollout undo" về chính bản lỗi đó (trace 18) |
| 2 | Pod phải sạch ít nhất 30 phút trước khi bắn CPU, không đụng vào pod từ T−60' | Trace 16 ra "No change" vì khung bằng chứng còn pod cũ dùng ~0,95 core |
| 3 | Cảnh 7 có hai câu, tuỳ RCA có nhãn "Not Confirmed" hay không | Có run mang nhãn, có run không |
| 4 | Cảnh 9 mở **lesson thật** `CAND-de50cc0e…` (Approval Pending) | Có sẵn ví dụ "học phải được người thứ hai duyệt" |
| 5 | Câu chuyện là "một lần đổi cấu hình", không phải "bắn tải" | Xora thấy revision mới và log `config_override`, đúng như một sự cố thật |

## Chuẩn bị (không chiếu)

| Mốc | 🖱 |
|---|---|
| T−60' | `3-DUNG.bat` (nếu còn env lỗi), rồi `kubectl -n demo-load rollout restart deploy/load-simulator`. **Từ giờ không đụng vào pod** |
| T−30' | `0-KIEM-TRA.bat`: "Sach: khong co bien loi". Resolve mọi incident cũ. Alert Grafana ở Normal |
| T−15' | Mở sẵn tab: slide, Xora Connectors, Alerts, Incidents, Settings → Knowledge, HITL Review, Memory. Mở video dự phòng |
| **T−6'** | **`1-BAN-CPU.bat`**. Alert CPU Firing khoảng T−1' → T0 |

---

## Cảnh 1 · T+0' → 1,5' · Nỗi đau *(slide cover, pain, values)*

💬 "Chào anh chị. Khi hệ thống gặp sự cố, câu hỏi đầu tiên ai cũng chờ là: **lỗi ở đâu?** Đội kỹ thuật thường mất phần lớn thời gian chỉ để trả lời câu đó: mở năm sáu màn hình, lục nhật ký, gọi nhau kiểm tra, trong khi dịch vụ vẫn đang gián đoạn."

💬 "Xora Resolve là một kỹ sư điều tra sự cố bằng AI. Có biến là Xora tự gom thông tin, tìm nguyên nhân gốc kèm bằng chứng, và gợi ý cách xử lý **theo đúng quy trình của chính đội anh chị**."

💬 "Nguyên tắc không đổi: **AI đề xuất, con người quyết định.** Xora chỉ có quyền xem, không tự sửa hệ thống, và không kết luận nào có hiệu lực khi chưa có người duyệt."

## Cảnh 2 · T+1,5' → 3' · Bối cảnh *(slide infra, incidents, flow)*

💬 "Em dựng một hệ thống thu nhỏ giống hạ tầng nhiều doanh nghiệp đang chạy: ứng dụng trên Kubernetes của AWS, giám sát bằng Grafana. Em cho nó gặp loại sự cố phổ biến nhất ngoài đời: **một lần đổi cấu hình tưởng vô hại**, vài phút sau dịch vụ bắt đầu quá tải xử lý hoặc rò rỉ bộ nhớ."

🖱 Chỉ theo sơ đồ từ trái sang phải.

💬 "Sự cố nổ ra → Grafana phát hiện vượt ngưỡng và **chỉ việc chuyển** cảnh báo sang Xora, không lọc gì ở Grafana → Xora tự quyết định cảnh báo nào thành sự cố, tự hỏi ngược Grafana và AWS ở chế độ chỉ đọc để lấy bằng chứng → trình kết luận cho con người duyệt."

💬 "Vài phút trước em vừa triển khai một thay đổi cấu hình lên dịch vụ này. Mời anh chị vào Xora xem chuyện gì đang xảy ra."

*KT: EKS 1.37, 2 node t3.medium, pod giới hạn 1 core / 512 MiB, Alloy → Grafana Cloud, webhook có khoá xác thực.*

## Cảnh 3 · T+3' → 4' · Kết nối và cảnh báo *(Connectors → Alerts)*

🖱 **Connectors**, chỉ vào Grafana và EKS.

💬 "Toàn bộ phần kết nối chỉ có vậy. Grafana gửi cảnh báo và cho Xora đọc số liệu; EKS cho Xora xem trạng thái hệ thống và nhật ký. Không cài thêm phần mềm vào hạ tầng, mật khẩu nằm trong kho bảo mật nên AI không nhìn thấy, quyền là chỉ đọc và thu hồi lúc nào cũng được. Phía Grafana của anh chị chỉ thêm **một đường chuyển mọi cảnh báo sang Xora**, làm một lần, không phải viết luật lọc nào ở đó."

🖱 **Alerts** → mở `EKSPodHighCPU`.

💬 "Cảnh báo vừa từ Grafana sang: rõ dịch vụ, cụm máy, mức độ, thời điểm, kèm nút quay về Grafana để đối chiếu."

*KT: SEV3 là Xora quy đổi từ `severity: warning` của Grafana (critical → SEV2, warning → SEV3). Mức của incident là do người phân loại.*

## Cảnh 4 · T+4' → 5' · Gom và kích hoạt *(Correlation rules → Incidents)*

🖱 **Correlation rules** → gõ `EKS` vào ô tìm kiếm (workspace dùng chung, còn hơn 20 rule của demo khác) → rule `EKS demo – pod resource`, chỉ vào câu mô tả ở đầu trang.

💬 "Grafana chuyển mọi cảnh báo, còn **cảnh báo nào đáng thành sự cố là do Resolve quyết định**, bằng luật như thế này: chỉ dịch vụ `load-simulator` trên cụm này, gom theo dịch vụ và loại cảnh báo. Đổi cách lọc là sửa ở đây, không phải đụng vào Grafana."

🖱 **Incidents** → mở sự cố.

💬 "Thay vì dội hàng chục cảnh báo rời rạc, Xora gom tín hiệu liên quan thành **một sự cố** đủ ngữ cảnh. Bình thường đến đây kỹ sư mới bắt đầu mò. Với Xora, em bấm một nút."

🖱 **Run workflow**.

## Cảnh 5 · T+5' → 6' · Điều tra minh bạch *(Overview → Execution Trace)*

💬 "Xora tự lập kế hoạch, đi lấy số liệu, nhật ký, lịch sử thay đổi, và **tự kiểm tra bằng chứng đã đủ chưa** trước khi dám kết luận. Mọi bước đều hiện ở đây: hỏi hệ thống nào, lấy được gì. Không có hộp đen."

🖱 **Ngầm, khi trạng thái là Await HITL** (khoảng 1,5–2 phút sau Run): bấm **`3-DUNG.bat`**, đợi nó báo xong, rồi bấm **`2-CHUYEN-RAM.bat`**. Nếu chưa tới Await HITL thì sang Cảnh 6 trước, bấm sau.

💬 "Tranh thủ lúc Xora tổng hợp, em triển khai thêm một thay đổi cấu hình khác; lần này sẽ gây rò rỉ bộ nhớ."

## Cảnh 6 · T+6' → 8' · ★ Kho tri thức *(Settings → Knowledge)*

🖱 Collection **EKS demo runbooks** → mở `runbook-highcpu.md`.

💬 "AI hỏi đáp chung chung thì đâu cũng có. Xora khác vì nó **làm theo đúng bài bản của doanh nghiệp anh chị**. Anh chị đưa quy trình xử lý, báo cáo sự cố cũ, tài liệu kiến trúc vào đây; Word, PDF, Excel đều nhận. File em đang mở là quy trình xử lý quá tải của chính dịch vụ vừa lỗi: dấu hiệu, kiểm tra, xử lý từng bước."

💬 "Nguyên tắc thép: **tài liệu chỉ để tham khảo, kết luận luôn dựa trên dữ liệu thật.** Tài liệu có cũ cũng không làm Xora phán sai sự thật. Lát nữa em sẽ chỉ Xora đã đọc đúng đoạn nào trong file này."

## Cảnh 7 · T+8' → 10,5' · ★ Kết luận và con người quyết định *(RCA Review)*

🖱 Quay lại investigation → **RCA Review**.

💬 "Kết luận: **bản triển khai lúc [giờ] đã bật cấu hình thử lại liên tục không nghỉ**, tác vụ kẹt vòng lặp và kéo dịch vụ chạm trần xử lý. Xora tự nối được *thay đổi nào* gây ra *sự cố nào*, đúng câu hỏi đầu tiên đội trực phải trả lời."

🖱 Chọn câu theo màn hình:
- **Có nhãn "Not Confirmed Root Cause":** 💬 "Nhãn này nghĩa là: dù tự tin đến đâu, đây vẫn là đề xuất cho tới khi con người duyệt."
- **Không có nhãn:** 💬 "Trạng thái là *Đề xuất*: Xora đã đủ bằng chứng để trình, nhưng chưa có hiệu lực cho tới khi người duyệt."

🖱 **Investigation dossier** → mở 1–2 mã evidence (log `config_override`, metric CPU). Câu nói cho từng dòng log và evidence: xem **Phụ lục · Đọc log và evidence**.

💬 "Hồ sơ chia bốn phần: sự kiện có bằng chứng, giả thuyết chưa chứng minh, **khoảng trống dữ liệu** (Xora nói thẳng mình không thấy gì), và bước kiểm tra tiếp. Bấm vào mã nào cũng ra số liệu, nhật ký đúng thời điểm. Mức tin cậy tính theo quy tắc cứng, AI không tự chấm điểm."

🖱 **Recommended action**.

💬 "Hướng xử lý: **quay lại cấu hình trước**, đúng bước đầu trong quy trình em vừa mở. Bên dưới ghi rõ: **chỉ là văn bản, không bao giờ tự chạy.**"

🖱 **Execution Trace** → **Tenant knowledge** → **Locate in file**.

💬 "Đây là truy vết: Xora dùng tài liệu nào, phiên bản nào, ở bước nào."

🖱 RCA Review → ghi chú *"Xác nhận: revision mới bật RETRY_STRATEGY=aggressive; log và metric khớp. Xử lý: gỡ cấu hình, bổ sung backoff trước khi bật lại."* → **Accept RCA** → tab **Audit**.

💬 "Quyền quyết định ở đội anh chị: Chấp nhận, Từ chối hoặc Chuyển cấp trên; ai được bấm do anh chị phân quyền; mọi quyết định kèm lý do đều lưu ở nhật ký kiểm toán. Chấp nhận là xác nhận nguyên nhân, **không** có chuyện Xora tự chạy lệnh sửa."

## Cảnh 8 · T+10,5' → 11,5' · Trợ lý Xora *(Assistant)*

🖱 Bấm robot ở góc màn hình → gõ *"Any alerts firing?"* → *"Investigate INC-…"* (sự cố RAM) → **Confirm and start**.

💬 "Có sự cố mở là robot vẫy tay báo. Không muốn bấm qua menu thì chat bằng lời thường: hỏi có cảnh báo nào, hỏi quy trình trong kho tri thức, hay ra lệnh điều tra sự cố thứ hai. Trợ lý cũng chỉ đọc; bảo nó điều tra thì nó vẫn **hỏi anh chị xác nhận** rồi mới chạy."

*Dự phòng: alert RAM chưa lên thì nói Cảnh 9 trước. Không thấy nút xác nhận thì mở Incidents → sự cố 2 → Run.*

## Cảnh 9 · T+11,5' → 13,5' · Hàng chờ duyệt và học có kiểm soát *(HITL Review → Memory)*

🖱 **HITL Review**.

💬 "Với đội trực ca, đây là màn hình chính: mọi đề xuất chờ duyệt về một chỗ, kèm thông báo qua Inbox hoặc Email. Đọc, đối chiếu bằng chứng, quyết định, không phải nhảy qua lại."

🖱 **Memory** → mở candidate `CAND-de50cc0e…`.

💬 "Xora học từ chính sự cố của anh chị, cô lập trong từng workspace. Đây là một bài học thật từ lần chạy trước: *'kiểm tra bản đích trước khi đề xuất quay lại bản cũ'*. Em là người đề xuất nên **không tự duyệt được**: cần một quản trị viên thứ hai. Duyệt xong, Xora còn chạy thử trên sự cố cũ, có ích mới bật, làm tệ đi thì tự ngưng, và có hạn rà soát định kỳ."

🖱 Khi sự cố 2 xong (~T+13'): mở trong HITL Review.

💬 "Sự cố thứ hai, nguyên nhân khác hẳn: thay đổi cấu hình thứ hai đã tắt cơ chế dọn bộ nhớ đệm, bộ nhớ phình tới hơn 90% ngưỡng, sát mức sập dịch vụ. Cùng một quy trình, Xora bắt đúng bệnh."

🖱 **Kiểm Recommended action trước khi Accept.** Nếu nó là "rollout undo", nhập ghi chú *"Không rollout undo: kiểm revision đích trước. Xử lý: gỡ CACHE_EVICTION=off."*

*Nếu ra "chưa đủ bằng chứng":* 💬 "Đây mới là chi tiết đắt giá: dữ liệu chưa đủ chắc thì Xora nói thẳng **chưa đủ bằng chứng** và khoá nút Chấp nhận. Thà thận trọng còn hơn đoán bừa."

## Cảnh 10 · T+13,5' → 15' · Chốt *(slide hitl → Q&A)*

🖱 Ngầm: **`3-DUNG.bat`**.

💬 "Tóm lại: **cảnh báo đến → Xora gom → Xora điều tra → nguyên nhân có bằng chứng và cách xử lý theo đúng quy trình của anh chị**, trong vài phút."

💬 "Bốn lớp khoá an toàn: Xora **không tự hành động**; mọi kết luận **chờ người duyệt**; **anh chị nắm quyền phân cấp duyệt**; và ngay cả **việc AI tự học cũng phải có người duyệt**."

💬 "**AI làm phần mò kim đáy bể, con người giữ quyền quyết định.** Em cảm ơn, mời anh chị đặt câu hỏi."

---

## Q&A nhanh

| Câu hỏi | Trả lời |
|---|---|
| AI đoán sai thì sao? | Chỉ đề xuất, kèm bằng chứng thật, bắt buộc có người duyệt. Thiếu dữ liệu thì khoá nút duyệt |
| Xora có tự sửa hệ thống không? | Không. Chỉ đọc; đề xuất chỉ là văn bản |
| Tài liệu nội bộ cũ hay sai? | Chỉ để tham khảo, kết luận bám dữ liệu thật. Xoá bản cũ là đề xuất theo quy trình mới |
| Dữ liệu và mật khẩu có an toàn? | Mật khẩu trong kho bảo mật, AI không thấy. Mọi thao tác có nhật ký kiểm toán |
| Có phải thay công cụ giám sát? | Không. Cắm vào Grafana, CloudWatch, Dynatrace, EKS/K8s, AWS, GitHub, GitLab, PostgreSQL… |
| Phía khách phải cấu hình gì? | Một lần: tạo token chỉ đọc và một đường chuyển mọi cảnh báo sang Xora. Alert rule đang có giữ nguyên. Không cài agent, không sửa ứng dụng; lọc và gom làm trên Resolve |
| Không ai duyệt thì sao? | Nằm trong hàng chờ, có thông báo; quá hạn (mặc định 30 ngày) thì tự đóng |
| Chi phí? | Theo mức dùng, đặt trần theo workspace. Hết hạn mức thì phiên điều tra tạm dừng, nạp thêm là chạy tiếp |
| SEV3 ở cảnh báo, Warning ở sự cố? | Cảnh báo do hệ thống tự quy đổi; sự cố do con người phân loại khi triage |
| Doanh nghiệp lớn? | Microsoft SSO, tách workspace (Prod/Staging), khoá duyệt Production, đổi logo/màu, audit log |

## Dự phòng nhanh

| Tình huống | Làm |
|---|---|
| RCA "No change" / chưa đủ bằng chứng | Nói câu "thà thận trọng còn hơn đoán bừa", chỉ vào Gaps, rồi mở video |
| Run Failed | Mở video |
| Alert không lên sau 6 phút | `0-KIEM-TRA.bat`, xem rule trong Grafana; vẫn không có thì mở video |
| Lỡ bấm RAM trước Await HITL | Không bấm gì thêm. Nói tiếp; kết quả CPU có thể đọc nhầm pod, dùng video cho phần kết luận |

## Checklist trước giờ G

- [ ] Rehearsal đủ 15 phút trong ngày hôm trước; quay video run tốt nhất.
- [ ] Knowledge là bản v2 (4 file), đã xoá v1.
- [ ] Execution Trace có hiện **Tenant knowledge → Locate in file** (Cảnh 7).
- [ ] Trợ lý tạo được investigation qua "Confirm and start" (Cảnh 8).
- [ ] Memory mở được và thấy candidate `CAND-de50cc0e…`. Nếu đã có người duyệt, đổi lời Cảnh 9 thành "đã được người thứ hai duyệt".
- [ ] Sửa template description của alert `EKSPodHighMemory` (đang hiện `%!f(<nil>)%`).
- [ ] Quota/credit đủ ít nhất 4 lượt điều tra.

## Phụ lục · Đọc log và evidence

**Giờ trong log và evidence là UTC (đuôi `Z`). Cộng 7 khi nói:** `02:50:57Z` = 09:50:57 giờ Việt Nam.

### Chuỗi log của pod lỗi

Dòng `warning` là dấu hiệu sự cố (Xora chỉ hiện dòng warning/error). Dòng `info` là nền bình thường.

| Thứ tự | Event (mức) | Trường đáng chỉ | Câu nói |
|---|---|---|---|
| Nền, mỗi 60 giây | `resource_snapshot` (info) | `cpu_usage_pct` < 5, `working_set_mb` 30–50 | "Trước sự cố, dịch vụ chạy nhẹ: CPU dưới 5%. Đây là mốc để so sánh." |
| **CPU** 1, lúc pod khởi động | `config_override` (warning) | `RETRY_STRATEGY=aggressive`, `backoff_ms: 0` | "Ngay khi bản mới chạy, dịch vụ tự khai: thử lại liên tục, không nghỉ giữa các lần." |
| CPU 2, ~75 giây sau | `worker_hot_loop` (warning) | `cause: RETRY_STRATEGY=aggressive` | "75 giây sau tác vụ kẹt vòng lặp, và nhật ký ghi luôn nguyên nhân." |
| CPU 3, mỗi 30 giây | `cpu_saturation` (warning) | `usage_pct: 99`, `cpu_limit_millicores: 1000` | "CPU chạm 99% trần 1 core, yêu cầu bị bóp chậm." |
| **RAM** 1, lúc pod khởi động | `config_override` (warning) | `CACHE_EVICTION=off` | "Bản mới tắt cơ chế dọn bộ nhớ đệm." |
| RAM 2, ~75 giây sau | `cache_unbounded_growth` (warning) | `memory_limit_mb: 512` | "Bộ nhớ đệm bắt đầu phình không giới hạn." |
| RAM 3, mỗi 30 giây khi ≥ 80% | `memory_pressure` (warning) | `usage_pct` ~90+, `working_set_mb` ~490 | "Bộ nhớ đã hơn 90% trần, sát mức dịch vụ bị hệ thống giết." |

### Ba gạch đầu dòng của kết luận lấy từ đâu

Mẫu từ lần chạy CPU ngày 23/11 (`INC-2BB791AEE4`):

| Câu trong Conclusion | Nguồn bằng chứng | Câu nói |
|---|---|---|
| Revision 2 (ReplicaSet tạo `02:50:57Z`) đã bật `RETRY_STRATEGY=aggressive` | EKS: lịch sử Deployment/ReplicaSet (env và lý do thay đổi) + log `config_override` | "Xora tự tìm ra **lần thay đổi nào**, lúc mấy giờ, đổi cái gì." |
| Worker kẹt vòng lặp retry, CPU 99% của 1000m, bị bóp (CFS throttled) | Log `worker_hot_loop`, `cpu_saturation` + metric CPU và throttling từ Grafana | "Nhật ký và số liệu khớp nhau: hai nguồn độc lập cùng chỉ một hướng." |
| Pod vẫn Running, 0 restart, node không quá tải | EKS: trạng thái pod và node | "Xora còn **loại trừ** các khả năng khác: không sập, không hết RAM, không phải lỗi máy chủ." |

- **Mỗi mã `EV-…`** là một dữ kiện có nguồn, khoảng thời gian và giá trị. Bấm vào để thấy số liệu hoặc dòng log gốc.
- **Dòng `WINDOW_OUT_OF_BOUNDS`** trong Recommended action nghĩa là một nguồn (lịch sử thay đổi) nằm ngoài khung giờ Xora được phép tra. Câu nói: "Xora nói thẳng nguồn nào không lấy được, và kết luận vẫn đứng nhờ bằng chứng khác."
- **Hành động đề xuất** (rollback) lấy từ `runbook-highcpu.md` trong Knowledge. Chỉ vào Execution Trace → Tenant knowledge để chứng minh.
