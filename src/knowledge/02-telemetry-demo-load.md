# load-simulator – Telemetry Guide

Document type: operations guide. Which signal answers which question, and where each connector can find it.

## Signals to check

| Question | Signal | Connector |
|---|---|---|
| Which revision is running, when was it created? | ReplicaSets of `load-simulator`, newest first; Deployment revision | EKS |
| Did the configuration change? | `config_override` warning at pod start (names the setting and value) | EKS logs |
| CPU and memory limits of the pod | `kube_pod_container_resource_limits{namespace="demo-load", container="load-simulator"}` (`resource="cpu"` in cores, `resource="memory"` in bytes) | Grafana |
| Requests of the pod | `kube_pod_container_resource_requests{namespace="demo-load", container="load-simulator"}` | Grafana |
| CPU usage and throttling | `container_cpu_usage_seconds_total`, `container_cpu_cfs_throttled_periods_total` for `container="load-simulator"` | Grafana |
| Memory working set | `container_memory_working_set_bytes{namespace="demo-load", container="load-simulator"}` | Grafana |
| Was the container OOMKilled? | `kube_pod_container_status_last_terminated_reason{namespace="demo-load"}`; `kube_pod_container_status_restarts_total` | Grafana |
| Is the pod healthy, which node? | Pod status, ready, restarts, node | EKS |

## What each connector shows

- **EKS logs show only warning and error lines.** Info lines are counted, not shown. Repeated lines are collapsed and the first sample is shown.
- **The Grafana connector queries a metrics datasource (Prometheus).** A log query there returns "Not log data". That is expected, not missing evidence; logs come from the EKS connector.
- **The EKS connector does not show pod env or resources.** Use the `config_override` log line for the env value and the kube-state-metrics queries above for limits, requests and the last termination reason.
- Metric series from earlier pods of the same Deployment (other pod names) appear in the same window. Compare by `pod` label and use the newest pod.

## Log events of load-simulator

| Event (level) | Meaning |
|---|---|
| `server_start` (info) | Pod started |
| `resource_snapshot` (info, every 60 s) | Baseline: `cpu_usage_pct`, `working_set_mb` and limits from the pod's own cgroup |
| `config_override` (warning, at start) | Service started with a known bad setting: `setting`, `value` |
| `worker_hot_loop` (warning) | HighCPU fault started; `cause` names the setting |
| `cpu_saturation` (warning, every 30 s) | CPU `usage_pct` of the limit |
| `cache_unbounded_growth` (warning) | HighRAM fault started; `cause` names the setting |
| `memory_pressure` (warning, every 30 s, only at 80% or more) | `working_set_mb`, `usage_pct` of the limit |
