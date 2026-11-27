# Load Simulator

Service tạo tải CPU/RAM phục vụ demo SDO-119. API chỉ dùng Python standard library. Trong Kubernetes, Service là `ClusterIP` và chỉ truy cập qua `kubectl port-forward`; không có endpoint công khai.

## Chạy local

Yêu cầu Python 3.14 (code cũng có thể chạy trên Python 3.10+ để kiểm thử local).

```powershell
cd C:\Users\Manh Cuong\Downloads\XBrain-Task\load-simulator
$env:CPU_LIMIT_MILLICORES = '1000'
$env:MEMORY_LIMIT_BYTES = '536870912'
python .\simulator.py
```

Mở `http://localhost:8080/`, hoặc gọi API ở terminal khác:

```powershell
curl.exe -s http://localhost:8080/healthz
curl.exe -s http://localhost:8080/status
curl.exe -s -X POST "http://localhost:8080/cpu?percent=90&duration_seconds=300"
curl.exe -s -X POST "http://localhost:8080/mem?mb=400&duration_seconds=300"
curl.exe -s -X POST http://localhost:8080/stop
```

Trên Bash/macOS/Linux, dùng `curl` thay cho `curl.exe`:

```bash
curl -s http://localhost:8080/healthz
curl -s -X POST "http://localhost:8080/cpu?percent=90&duration_seconds=300"
curl -s -X POST "http://localhost:8080/mem?mb=400&duration_seconds=300"
curl -s -X POST http://localhost:8080/stop
```

Giới hạn an toàn: `percent` 1..100, `mb` 1..1024, `duration_seconds` 10..1800. Với memory limit `512Mi`, `mb=400` dùng để tạo alert còn `mb=600` dự kiến làm container `OOMKilled`.

## Chạy unit test

```powershell
cd C:\Users\Manh Cuong\Downloads\XBrain-Task\load-simulator
python -m unittest discover -s tests -v
```

## Tạo lại ConfigMap

Chạy helper sau mỗi lần sửa `simulator.py` hoặc `index.html`:

```powershell
.\generate-configmap.ps1
```

Helper tạo đúng một ConfigMap `load-simulator-script`, chứa cả hai source file.

## Deploy lên Kubernetes

Các lệnh dưới đây phải được owner chạy trên cluster phù hợp:

```powershell
kubectl apply -f .\k8s\namespace.yaml
kubectl apply -f .\k8s\configmap.yaml
kubectl apply -f .\k8s\deployment.yaml
kubectl apply -f .\k8s\service.yaml
kubectl -n demo-load rollout status deployment/load-simulator
kubectl -n demo-load port-forward svc/load-simulator 8080:8080
```

Giữ terminal `port-forward` mở. Sau đó mở `http://localhost:8080/` hoặc dùng các lệnh `curl`/`curl.exe` ở trên.

## Endpoint

- `GET /`: trang test tiếng Việt.
- `GET /healthz`: health check.
- `GET /status`: trạng thái CPU/RAM hiện tại.
- `POST /cpu`: tạo tải CPU.
- `POST /mem`: cấp phát RAM; hỗ trợ `ramp_seconds`.
- `POST /stop`: dừng và giải phóng mọi tải, gọi lặp lại an toàn.
