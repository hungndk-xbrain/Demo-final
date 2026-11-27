#!/usr/bin/env python3
"""Load Simulator HTTP API, implemented with the Python standard library only."""

from __future__ import annotations

import gc
import json
import math
import multiprocessing
import os
import signal
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit


SERVICE = "load-simulator"
HOST = os.environ.get("HOST", "0.0.0.0")
PORT = int(os.environ.get("PORT", "8080"))
CPU_LIMIT_MILLICORES = int(os.environ.get("CPU_LIMIT_MILLICORES", "1000"))
MEMORY_LIMIT_BYTES = int(os.environ.get("MEMORY_LIMIT_BYTES", str(512 * 1024 * 1024)))
CORS_ALLOW_ORIGIN = os.environ.get("CORS_ALLOW_ORIGIN", "*")
PAGE_PATH = Path(__file__).with_name("index.html")
CPU_CYCLE_SECONDS = 0.1
PRESSURE_REPORT_SECONDS = float(os.environ.get("PRESSURE_REPORT_SECONDS", "30"))
SNAPSHOT_SECONDS = float(os.environ.get("SNAPSHOT_SECONDS", "60"))
CGROUP_CPU_STAT = Path("/sys/fs/cgroup/cpu.stat")
MAX_BODY_BYTES = 64 * 1024
CONTROL_PATHS = ("/cpu", "/mem", "/stop")
FAULT_DELAY_SECONDS = 75  # one resource_snapshot lands before the fault, like warm-up traffic after a deploy
FAULT_SECONDS = 1800  # a forgotten bad rollout still ends itself after 30 minutes
CSP = (
    "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
    "connect-src 'self'; img-src 'none'; base-uri 'none'; form-action 'none'"
)


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def iso_utc(value: datetime | None = None) -> str:
    return (value or utc_now()).isoformat(timespec="seconds").replace("+00:00", "Z")


def log_event(level: str, event: str, **fields: object) -> None:
    record = {"ts": iso_utc(), "level": level, "event": event, "service": SERVICE}
    record.update(fields)
    try:
        print(json.dumps(record, ensure_ascii=False, separators=(",", ":")), flush=True)
    except (BrokenPipeError, OSError):
        # A closed log collector must not take down the load-control API.
        pass


def rss_bytes() -> int:
    try:
        with open("/proc/self/status", "r", encoding="utf-8") as status_file:
            for line in status_file:
                if line.startswith("VmRSS:"):
                    return int(line.split()[1]) * 1024
    except (OSError, ValueError, IndexError):
        pass
    return 0


def cgroup_cpu_usec() -> int | None:
    try:
        for line in CGROUP_CPU_STAT.read_text(encoding="utf-8").splitlines():
            if line.startswith("usage_usec "):
                return int(line.split()[1])
    except (OSError, ValueError, IndexError):
        pass
    return None


def cpu_cycle_durations(percent: int) -> tuple[float, float]:
    busy = CPU_CYCLE_SECONDS * percent / 100
    return busy, CPU_CYCLE_SECONDS - busy


def cpu_worker(percent: int, duration_seconds: int, stop_event: multiprocessing.Event) -> None:
    try:
        os.nice(19)
    except (AttributeError, OSError):
        pass
    busy_seconds, sleep_seconds = cpu_cycle_durations(percent)
    deadline = time.monotonic() + duration_seconds
    while not stop_event.is_set() and time.monotonic() < deadline:
        cycle_start = time.perf_counter()
        while time.perf_counter() - cycle_start < busy_seconds:
            pass
        if sleep_seconds > 0 and stop_event.wait(sleep_seconds):
            break


class LoadState:
    def __init__(self) -> None:
        self.lock = threading.RLock()
        self.cpu_generation = 0
        self.cpu_processes: list[multiprocessing.Process] = []
        self.cpu_stop_event: multiprocessing.Event | None = None
        self.cpu_info = self._empty_cpu()
        self.mem_generation = 0
        self.mem_stop_event: threading.Event | None = None
        self.mem_thread: threading.Thread | None = None
        self.mem_blocks: list[bytearray] = []
        self.mem_info = self._empty_mem()

    @staticmethod
    def _empty_cpu() -> dict[str, object]:
        return {"running": False, "percent": 0, "workers": 0, "started_at": None, "ends_at": None}

    @staticmethod
    def _empty_mem() -> dict[str, object]:
        return {
            "running": False,
            "target_mb": 0,
            "allocated_mb": 0,
            "started_at": None,
            "ends_at": None,
        }

    def _stop_cpu_locked(self, reason: str) -> bool:
        if not self.cpu_info["running"] and not self.cpu_processes:
            return False
        if self.cpu_stop_event is not None:
            self.cpu_stop_event.set()
        for process in self.cpu_processes:
            process.join(timeout=0.5)
        for process in self.cpu_processes:
            if process.is_alive():
                process.terminate()
                process.join(timeout=1)
        self.cpu_processes = []
        self.cpu_stop_event = None
        self.cpu_info = self._empty_cpu()
        return True

    def start_cpu(self, percent: int, duration_seconds: int, cause: str | None = None) -> dict[str, object]:
        with self.lock:
            replaced = self._stop_cpu_locked("replaced")
            self.cpu_generation += 1
            generation = self.cpu_generation
            workers = max(1, math.ceil(CPU_LIMIT_MILLICORES / 1000))
            started = utc_now()
            ends = datetime.fromtimestamp(started.timestamp() + duration_seconds, timezone.utc)
            stop_event = multiprocessing.Event()
            processes = [
                multiprocessing.Process(
                    target=cpu_worker,
                    args=(percent, duration_seconds, stop_event),
                    daemon=True,
                    name=f"cpu-load-{index + 1}",
                )
                for index in range(workers)
            ]
            for process in processes:
                process.start()
            self.cpu_stop_event = stop_event
            self.cpu_processes = processes
            self.cpu_info = {
                "running": True,
                "percent": percent,
                "workers": workers,
                "started_at": iso_utc(started),
                "ends_at": iso_utc(ends),
            }
            # Fault-style warnings: Xora's log tool only surfaces error/warning lines (demo scenario HighCPU).
            log_event(
                "warning",
                "worker_hot_loop",
                message="request worker stuck in retry loop, CPU usage climbing",
                cpu_limit_millicores=CPU_LIMIT_MILLICORES,
                **({"cause": cause} if cause else {}),
            )
            threading.Thread(
                target=self._watch_cpu,
                args=(generation, processes),
                daemon=True,
                name="cpu-watch",
            ).start()
            threading.Thread(
                target=self._report_pressure,
                args=("cpu", generation, stop_event),
                daemon=True,
                name="cpu-pressure",
            ).start()
            return {
                "accepted": True,
                "kind": "cpu",
                "percent": percent,
                "workers": workers,
                "duration_seconds": duration_seconds,
                "ends_at": iso_utc(ends),
                "replaced_previous": replaced,
            }

    def _watch_cpu(self, generation: int, processes: list[multiprocessing.Process]) -> None:
        for process in processes:
            process.join()
        with self.lock:
            if generation != self.cpu_generation or self.cpu_processes is not processes:
                return
            self.cpu_processes = []
            self.cpu_stop_event = None
            self.cpu_info = self._empty_cpu()

    def _stop_mem_locked(self, reason: str) -> bool:
        if not self.mem_info["running"] and not self.mem_blocks:
            return False
        if self.mem_stop_event is not None:
            self.mem_stop_event.set()
        self.mem_blocks.clear()
        self.mem_info = self._empty_mem()
        gc.collect()
        return True

    def start_mem(
        self, mb: int, duration_seconds: int, ramp_seconds: int, cause: str | None = None
    ) -> tuple[dict[str, object], threading.Event]:
        current_rss = rss_bytes()
        with self.lock:
            replaced = self._stop_mem_locked("replaced")
            self.mem_generation += 1
            generation = self.mem_generation
            started = utc_now()
            ends = datetime.fromtimestamp(started.timestamp() + duration_seconds, timezone.utc)
            stop_event = threading.Event()
            allocation_gate = threading.Event()
            self.mem_stop_event = stop_event
            self.mem_info = {
                "running": True,
                "target_mb": mb,
                "allocated_mb": 0,
                "started_at": iso_utc(started),
                "ends_at": iso_utc(ends),
            }
            thread = threading.Thread(
                target=self._run_mem,
                args=(generation, mb, duration_seconds, ramp_seconds, stop_event, allocation_gate),
                daemon=True,
                name="mem-load",
            )
            self.mem_thread = thread
            # Fault-style warning for demo scenario HighRAM (see cpu counterpart).
            log_event(
                "warning",
                "cache_unbounded_growth",
                message="in-memory cache eviction disabled, heap growing",
                memory_limit_mb=MEMORY_LIMIT_BYTES // 1048576,
                **({"cause": cause} if cause else {}),
            )
            thread.start()
            threading.Thread(
                target=self._report_pressure,
                args=("mem", generation, stop_event),
                daemon=True,
                name="mem-pressure",
            ).start()
            return {
                "accepted": True,
                "kind": "mem",
                "mb": mb,
                "ramp_seconds": ramp_seconds,
                "duration_seconds": duration_seconds,
                "memory_limit_bytes": MEMORY_LIMIT_BYTES,
                "expect_oom": mb * 1048576 + current_rss >= MEMORY_LIMIT_BYTES,
                "ends_at": iso_utc(ends),
                "replaced_previous": replaced,
            }, allocation_gate

    def _run_mem(
        self,
        generation: int,
        mb: int,
        duration_seconds: int,
        ramp_seconds: int,
        stop_event: threading.Event,
        allocation_gate: threading.Event,
    ) -> None:
        # The handler opens this gate only after the complete 202 response is written.
        # This lets an OOM-inducing request reach the client before allocation begins.
        while not allocation_gate.wait(0.05):
            if stop_event.is_set():
                return
        if stop_event.is_set():
            return
        started_monotonic = time.monotonic()
        for index in range(mb):
            if stop_event.is_set():
                return
            if ramp_seconds:
                target_time = started_monotonic + ((index + 1) * ramp_seconds / mb)
                if stop_event.wait(max(0, target_time - time.monotonic())):
                    return
            block = bytearray(1048576)
            for offset in range(0, len(block), 4096):
                block[offset] = 1
            with self.lock:
                if generation != self.mem_generation or stop_event.is_set():
                    return
                self.mem_blocks.append(block)
                self.mem_info["allocated_mb"] = len(self.mem_blocks)
        remaining = duration_seconds - (time.monotonic() - started_monotonic)
        if remaining > 0 and stop_event.wait(remaining):
            return
        with self.lock:
            if generation != self.mem_generation:
                return
            self.mem_blocks.clear()
            self.mem_info = self._empty_mem()
            self.mem_stop_event = None
            self.mem_thread = None
            gc.collect()

    def _report_pressure(self, kind: str, generation: int, stop_event) -> None:
        """Log a measured resource-pressure warning every PRESSURE_REPORT_SECONDS while the load runs."""
        last_usec, last_time = cgroup_cpu_usec(), time.monotonic()
        while not stop_event.wait(PRESSURE_REPORT_SECONDS):
            with self.lock:
                current = self.cpu_generation if kind == "cpu" else self.mem_generation
                info = self.cpu_info if kind == "cpu" else self.mem_info
                if generation != current or not info["running"]:
                    return
            if kind == "mem":
                working_set = rss_bytes()
                # Only near the limit: the incident log tool collapses repeats and shows the first sample.
                if working_set * 100 >= MEMORY_LIMIT_BYTES * 80:
                    log_event(
                        "warning",
                        "memory_pressure",
                        message="cache size approaching container memory limit",
                        working_set_mb=working_set // 1048576,
                        memory_limit_mb=MEMORY_LIMIT_BYTES // 1048576,
                        usage_pct=round(working_set * 100 / MEMORY_LIMIT_BYTES),
                    )
                continue
            now_usec, now_time = cgroup_cpu_usec(), time.monotonic()
            if now_usec is not None and last_usec is not None:
                cores = (now_usec - last_usec) / 1e6 / (now_time - last_time)
                log_event(
                    "warning",
                    "cpu_saturation",
                    message="request workers saturating CPU limit, requests being throttled",
                    usage_pct=round(cores * 100000 / CPU_LIMIT_MILLICORES),
                    cpu_limit_millicores=CPU_LIMIT_MILLICORES,
                )
            last_usec, last_time = now_usec, now_time

    def stop_all(self) -> dict[str, object]:
        stopped: list[str] = []
        with self.lock:
            self.cpu_generation += 1
            if self._stop_cpu_locked("stop"):
                stopped.append("cpu")
            self.mem_generation += 1
            if self._stop_mem_locked("stop"):
                stopped.append("mem")
        result = {"stopped": stopped, "rss_bytes": rss_bytes()}
        return result

    def status(self) -> dict[str, object]:
        with self.lock:
            return {
                "service": SERVICE,
                "pod": os.environ.get("HOSTNAME", "local"),
                "cpu_limit_millicores": CPU_LIMIT_MILLICORES,
                "memory_limit_bytes": MEMORY_LIMIT_BYTES,
                "cpu": dict(self.cpu_info),
                "mem": dict(self.mem_info),
                "rss_bytes": rss_bytes(),
            }


STATE = LoadState()


class ApiError(ValueError):
    pass


def integer_parameter(data: dict[str, object], name: str, default: int, minimum: int, maximum: int) -> int:
    raw = data.get(name, default)
    if isinstance(raw, bool):
        raise ApiError(f"{name} phải là số nguyên từ {minimum} đến {maximum}.")
    try:
        value = int(raw)
    except (TypeError, ValueError):
        raise ApiError(f"{name} phải là số nguyên từ {minimum} đến {maximum}.") from None
    if str(raw).strip() != str(value) or not minimum <= value <= maximum:
        raise ApiError(f"{name} phải là số nguyên từ {minimum} đến {maximum}.")
    return value


class SimulatorHandler(BaseHTTPRequestHandler):
    server_version = "LoadSimulator/1.2"

    def log_message(self, _format: str, *args: object) -> None:
        return

    def _common_headers(self) -> None:
        self.send_header("Access-Control-Allow-Origin", CORS_ALLOW_ORIGIN)

    def _send_json(self, status: int, payload: dict[str, object], *, log_request: bool = True) -> None:
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self._common_headers()
        self.end_headers()
        self.wfile.write(body)
        if log_request:
            self._log_request(status)

    def _error(self, status: int, code: str, message: str) -> None:
        self._send_json(status, {"error": code, "message": message})

    def _log_request(self, status: int) -> None:
        if urlsplit(self.path).path in CONTROL_PATHS:
            return  # load-control calls stay out of the service log so the fault reads like a real incident
        log_event("info" if status < 400 else "warning", "http_request", method=self.command, path=self.path, status=status)

    def _parameters(self) -> dict[str, object]:
        query = {key: values[-1] for key, values in parse_qs(urlsplit(self.path).query, keep_blank_values=True).items()}
        length_header = self.headers.get("Content-Length", "0")
        try:
            length = int(length_header)
        except ValueError:
            raise ApiError("Content-Length không hợp lệ.") from None
        if length < 0 or length > MAX_BODY_BYTES:
            raise ApiError("JSON body vượt giới hạn 64 KiB.")
        if not length:
            return query
        if self.headers.get_content_type() != "application/json":
            raise ApiError("Body phải có Content-Type: application/json.")
        try:
            body = json.loads(self.rfile.read(length).decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise ApiError("JSON body không hợp lệ.") from None
        if not isinstance(body, dict):
            raise ApiError("JSON body phải là một object.")
        query.update(body)
        return query

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self._common_headers()
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Content-Length", "0")
        self.end_headers()
        self._log_request(204)

    def do_GET(self) -> None:
        path = urlsplit(self.path).path
        if path == "/":
            try:
                body = PAGE_PATH.read_bytes()
            except OSError:
                self._send_json(500, {"error": "page_missing", "message": "Không tìm thấy trang test."})
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Security-Policy", CSP)
            self._common_headers()
            self.end_headers()
            self.wfile.write(body)
            return
        if path == "/healthz":
            self._send_json(200, {"status": "ok"}, log_request=False)
            return
        if path == "/status":
            self._send_json(200, STATE.status(), log_request=False)
            return
        if path in ("/cpu", "/mem", "/stop"):
            self._error(405, "method_not_allowed", "Endpoint này yêu cầu phương thức POST.")
            return
        self._error(404, "not_found", "Không tìm thấy endpoint.")

    def do_POST(self) -> None:
        path = urlsplit(self.path).path
        if path not in ("/cpu", "/mem", "/stop"):
            if path in ("/", "/healthz", "/status"):
                self._error(405, "method_not_allowed", "Endpoint này yêu cầu phương thức GET.")
            else:
                self._error(404, "not_found", "Không tìm thấy endpoint.")
            return
        try:
            params = self._parameters()
            if path == "/cpu":
                percent = integer_parameter(params, "percent", 90, 1, 100)
                duration = integer_parameter(params, "duration_seconds", 300, 10, 1800)
                self._send_json(202, STATE.start_cpu(percent, duration))
            elif path == "/mem":
                mb = integer_parameter(params, "mb", 256, 1, 1024)
                duration = integer_parameter(params, "duration_seconds", 300, 10, 1800)
                ramp = integer_parameter(params, "ramp_seconds", 0, 0, duration)
                response, allocation_gate = STATE.start_mem(mb, duration, ramp)
                try:
                    self._send_json(202, response)
                finally:
                    allocation_gate.set()
            else:
                self._send_json(200, STATE.stop_all())
        except ApiError as exc:
            self._error(400, "invalid_parameter", str(exc))


def report_snapshots(stop_event: threading.Event, period: float = SNAPSHOT_SECONDS) -> None:
    """Log the pod's limits and usage periodically so logs show the normal baseline before any fault."""
    last_usec, last_time = cgroup_cpu_usec(), time.monotonic()
    while not stop_event.wait(period):
        now_usec, now_time = cgroup_cpu_usec(), time.monotonic()
        cpu_pct = None
        if now_usec is not None and last_usec is not None:
            cpu_pct = round((now_usec - last_usec) / 1e6 / (now_time - last_time) * 100000 / CPU_LIMIT_MILLICORES)
        last_usec, last_time = now_usec, now_time
        log_event(
            "info",
            "resource_snapshot",
            cpu_usage_pct=cpu_pct,
            cpu_limit_millicores=CPU_LIMIT_MILLICORES,
            working_set_mb=rss_bytes() // 1048576,
            memory_limit_mb=MEMORY_LIMIT_BYTES // 1048576,
        )


def start_configured_fault(stop_event: threading.Event, delay: float = FAULT_DELAY_SECONDS) -> None:
    """Start the fault a bad config rollout causes (RETRY_STRATEGY=aggressive / CACHE_EVICTION=off)."""
    retry = os.environ.get("RETRY_STRATEGY") == "aggressive"
    no_eviction = os.environ.get("CACHE_EVICTION") == "off"
    # Warning level on purpose: the incident tools surface only warning/error lines, so the risky setting is visible evidence.
    if retry:
        log_event("warning", "config_override", message="retry backoff disabled by RETRY_STRATEGY=aggressive",
                  setting="RETRY_STRATEGY", value="aggressive", backoff_ms=0)
    if no_eviction:
        log_event("warning", "config_override", message="in-memory cache eviction disabled by CACHE_EVICTION=off",
                  setting="CACHE_EVICTION", value="off")
    if stop_event.wait(delay):
        return
    if retry:
        STATE.start_cpu(100, FAULT_SECONDS, cause="RETRY_STRATEGY=aggressive")
    if no_eviction:
        _, allocation_gate = STATE.start_mem(450, FAULT_SECONDS, 120, cause="CACHE_EVICTION=off")
        allocation_gate.set()


def create_server(host: str = HOST, port: int = PORT) -> ThreadingHTTPServer:
    return ThreadingHTTPServer((host, port), SimulatorHandler)


def main() -> None:
    multiprocessing.freeze_support()
    server = create_server()
    stop_once = threading.Event()

    def shutdown(_signum: int, _frame: object) -> None:
        if not stop_once.is_set():
            stop_once.set()
            threading.Thread(target=server.shutdown, daemon=True).start()

    if threading.current_thread() is threading.main_thread():
        signal.signal(signal.SIGTERM, shutdown)
        signal.signal(signal.SIGINT, shutdown)
    log_event("info", "server_start", host=HOST, port=server.server_address[1])
    threading.Thread(target=report_snapshots, args=(stop_once,), daemon=True).start()
    threading.Thread(target=start_configured_fault, args=(stop_once,), daemon=True).start()
    try:
        server.serve_forever(poll_interval=0.2)
    finally:
        STATE.stop_all()
        server.server_close()
        log_event("info", "server_stop")


if __name__ == "__main__":
    main()
