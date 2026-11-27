import http.client
import importlib.util
import json
import pathlib
import sys
import threading
import unittest
import unittest.mock


ROOT = pathlib.Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("simulator", ROOT / "simulator.py")
simulator = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
sys.modules[SPEC.name] = simulator
SPEC.loader.exec_module(simulator)


class ApiTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = simulator.create_server("127.0.0.1", 0)
        cls.port = cls.server.server_address[1]
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        simulator.STATE.stop_all()
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=2)

    def tearDown(self):
        simulator.STATE.stop_all()

    def request(self, method, path, body=None, headers=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        encoded = None if body is None else json.dumps(body).encode()
        actual_headers = dict(headers or {})
        if encoded is not None:
            actual_headers.setdefault("Content-Type", "application/json")
        connection.request(method, path, body=encoded, headers=actual_headers)
        response = connection.getresponse()
        content = response.read()
        result = (response.status, dict(response.getheaders()), content)
        connection.close()
        return result

    def test_health_and_status(self):
        status, headers, body = self.request("GET", "/healthz")
        self.assertEqual(200, status)
        self.assertEqual({"status": "ok"}, json.loads(body))
        self.assertEqual("*", headers["Access-Control-Allow-Origin"])
        status, _, body = self.request("GET", "/status")
        self.assertEqual(200, status)
        self.assertEqual("load-simulator", json.loads(body)["service"])

    def test_cpu_boundaries_and_invalid_values(self):
        for percent in (1, 100):
            status, _, body = self.request("POST", f"/cpu?percent={percent}&duration_seconds=10")
            self.assertEqual(202, status)
            self.assertEqual(percent, json.loads(body)["percent"])
        for path in (
            "/cpu?percent=0&duration_seconds=10",
            "/cpu?percent=101&duration_seconds=10",
            "/cpu?percent=1.5&duration_seconds=10",
            "/cpu?percent=90&duration_seconds=9",
            "/cpu?percent=90&duration_seconds=1801",
        ):
            status, _, body = self.request("POST", path)
            self.assertEqual(400, status, path)
            self.assertEqual("invalid_parameter", json.loads(body)["error"])

    def test_json_body_wins_over_query(self):
        status, _, body = self.request(
            "POST", "/cpu?percent=10&duration_seconds=10", {"percent": 25, "duration_seconds": 10}
        )
        self.assertEqual(202, status)
        self.assertEqual(25, json.loads(body)["percent"])

    def test_memory_boundaries_and_invalid_values(self):
        status, _, body = self.request("POST", "/mem?mb=1&duration_seconds=10&ramp_seconds=0")
        self.assertEqual(202, status)
        self.assertEqual(1, json.loads(body)["mb"])
        for path in (
            "/mem?mb=0&duration_seconds=10",
            "/mem?mb=1025&duration_seconds=10",
            "/mem?mb=1&duration_seconds=99999",
            "/mem?mb=1&duration_seconds=10&ramp_seconds=11",
        ):
            status, _, body = self.request("POST", path)
            self.assertEqual(400, status, path)
            self.assertEqual("invalid_parameter", json.loads(body)["error"])

    def test_stop_is_idempotent(self):
        first, _, first_body = self.request("POST", "/stop")
        second, _, second_body = self.request("POST", "/stop")
        self.assertEqual(200, first)
        self.assertEqual(200, second)
        self.assertEqual([], json.loads(first_body)["stopped"])
        self.assertEqual([], json.loads(second_body)["stopped"])

    def test_memory_pressure_warnings_stop_with_load(self):
        lines = []
        original_log, original_period = simulator.log_event, simulator.PRESSURE_REPORT_SECONDS
        original_limit = simulator.MEMORY_LIMIT_BYTES
        simulator.log_event = lambda level, event, **fields: lines.append((level, event, fields))
        simulator.PRESSURE_REPORT_SECONDS = 0.05
        simulator.MEMORY_LIMIT_BYTES = 1048576
        original_rss = simulator.rss_bytes
        simulator.rss_bytes = lambda: 900 * 1024  # 88% of the 1 MiB limit, also on hosts without /proc
        try:
            status, _, _ = self.request("POST", "/mem?mb=1&duration_seconds=10")
            self.assertEqual(202, status)
            threading.Event().wait(0.3)
            simulator.STATE.stop_all()
            count = len([line for line in lines if line[1] == "memory_pressure"])
            threading.Event().wait(0.2)
        finally:
            simulator.log_event, simulator.PRESSURE_REPORT_SECONDS = original_log, original_period
            simulator.MEMORY_LIMIT_BYTES, simulator.rss_bytes = original_limit, original_rss
        self.assertIn(("warning", "cache_unbounded_growth"), [line[:2] for line in lines])
        pressure = [line for line in lines if line[1] == "memory_pressure"]
        self.assertGreater(count, 0)
        self.assertEqual("warning", pressure[0][0])
        self.assertEqual(1, pressure[0][2]["memory_limit_mb"])
        self.assertGreaterEqual(pressure[0][2]["usage_pct"], 80)
        self.assertEqual(count, len(pressure))  # reporter exited after stop

    def test_resource_snapshots_log_limits_until_stopped(self):
        lines = []
        original_log = simulator.log_event
        simulator.log_event = lambda level, event, **fields: lines.append((level, event, fields))
        stop = threading.Event()
        try:
            thread = threading.Thread(target=simulator.report_snapshots, args=(stop, 0.05))
            thread.start()
            threading.Event().wait(0.3)
            stop.set()
            thread.join(timeout=1)
        finally:
            simulator.log_event = original_log
        self.assertFalse(thread.is_alive())
        self.assertGreater(len(lines), 0)
        level, event, fields = lines[0]
        self.assertEqual(("info", "resource_snapshot"), (level, event))
        self.assertEqual(simulator.CPU_LIMIT_MILLICORES, fields["cpu_limit_millicores"])
        self.assertEqual(simulator.MEMORY_LIMIT_BYTES // 1048576, fields["memory_limit_mb"])

    def test_load_control_leaves_only_fault_lines_in_log(self):
        lines = []
        original_log = simulator.log_event
        simulator.log_event = lambda level, event, **fields: lines.append((level, event, fields))
        try:
            self.assertEqual(202, self.request("POST", "/cpu?percent=1&duration_seconds=10")[0])
            self.assertEqual(202, self.request("POST", "/mem?mb=1&duration_seconds=10")[0])
            self.assertEqual(200, self.request("POST", "/stop")[0])
        finally:
            simulator.log_event = original_log
        self.assertEqual(
            [("warning", "worker_hot_loop"), ("warning", "cache_unbounded_growth")], [line[:2] for line in lines]
        )

    def test_config_rollout_starts_fault(self):
        stop = threading.Event()
        lines = []
        with unittest.mock.patch.dict(simulator.os.environ, {"RETRY_STRATEGY": "aggressive"}, clear=False),                 unittest.mock.patch.object(simulator, "log_event", lambda level, event, **f: lines.append((event, f))):
            simulator.os.environ.pop("CACHE_EVICTION", None)
            simulator.start_configured_fault(stop, delay=0)
        self.assertEqual(["config_override", "worker_hot_loop"], [line[0] for line in lines[:2]])
        self.assertEqual("RETRY_STRATEGY=aggressive", lines[1][1]["cause"])
        status = simulator.STATE.status()
        self.assertTrue(status["cpu"]["running"])
        self.assertEqual(100, status["cpu"]["percent"])
        self.assertFalse(status["mem"]["running"])
        simulator.STATE.stop_all()
        with unittest.mock.patch.dict(simulator.os.environ, {}, clear=True):
            simulator.start_configured_fault(stop, delay=0)
        self.assertFalse(simulator.STATE.status()["cpu"]["running"])
        stop.set()
        simulator.start_configured_fault(stop, delay=0)  # pod shutting down: no fault starts

    def test_cpu_duty_cycle_math(self):
        self.assertEqual((0.001, 0.099), simulator.cpu_cycle_durations(1))
        busy, sleeping = simulator.cpu_cycle_durations(90)
        self.assertAlmostEqual(0.09, busy)
        self.assertAlmostEqual(0.01, sleeping)
        self.assertEqual((0.1, 0.0), simulator.cpu_cycle_durations(100))

    def test_page_contract(self):
        status, headers, body = self.request("GET", "/")
        page = body.decode("utf-8")
        self.assertEqual(200, status)
        self.assertEqual("text/html; charset=utf-8", headers["Content-Type"])
        self.assertEqual("no-store", headers["Cache-Control"])
        self.assertEqual(simulator.CSP, headers["Content-Security-Policy"])
        for text in ("Tạo tải CPU", "Tạo tải RAM", "Dừng tất cả", "Trạng thái"):
            self.assertIn(text, page)
        for path in ("'/cpu'", "'/mem'", "'/stop'", "'/status'"):
            self.assertIn(path, page)
        lowered = page.lower()
        for forbidden in ("http://", "https://", "<script src", "<link"):
            self.assertNotIn(forbidden, lowered)
        self.assertNotIn("innerHTML", page)

    def test_options_and_method_errors(self):
        status, headers, _ = self.request("OPTIONS", "/anything")
        self.assertEqual(204, status)
        self.assertEqual("GET, POST, OPTIONS", headers["Access-Control-Allow-Methods"])
        status, _, body = self.request("GET", "/cpu")
        self.assertEqual(405, status)
        self.assertEqual("method_not_allowed", json.loads(body)["error"])
        status, _, body = self.request("GET", "/missing")
        self.assertEqual(404, status)
        self.assertEqual("not_found", json.loads(body)["error"])


class StaticFilesTest(unittest.TestCase):
    def test_configmap_matches_sources(self):
        content = (ROOT / "k8s" / "configmap.yaml").read_text(encoding="utf-8")

        def block(key, next_key=None):
            start_marker = f"  {key}: |\n"
            start = content.index(start_marker) + len(start_marker)
            end = len(content) if next_key is None else content.index(f"  {next_key}: |\n", start)
            lines = content[start:end].splitlines()
            return "\n".join(line[4:] for line in lines) + "\n"

        self.assertEqual((ROOT / "simulator.py").read_text(encoding="utf-8"), block("simulator.py", "index.html"))
        self.assertEqual((ROOT / "index.html").read_text(encoding="utf-8"), block("index.html"))

    def test_manifests_match_contract(self):
        deployment = (ROOT / "k8s" / "deployment.yaml").read_text(encoding="utf-8")
        service = (ROOT / "k8s" / "service.yaml").read_text(encoding="utf-8")
        combined = deployment + service
        for required in (
            "service: load-simulator",
            "app.kubernetes.io/part-of: xora-demo",
            "cpu: 250m",
            "memory: 128Mi",
            'cpu: "1"',
            "memory: 512Mi",
            "path: /healthz",
            "runAsNonRoot: true",
            "readOnlyRootFilesystem: true",
            "type: ClusterIP",
        ):
            self.assertIn(required, combined)
        for forbidden in ("LoadBalancer", "NodePort", "hostPort", "kind: Ingress"):
            self.assertNotIn(forbidden, combined)


if __name__ == "__main__":
    unittest.main()
