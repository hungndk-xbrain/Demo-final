# load-simulator – System Overview (cluster xora-eks-demo)

Document type: system specification. Owner: SDO demo team.

## What runs

| Item | Value |
|---|---|
| Cluster | `xora-eks-demo` (AWS EKS), node group `ng-ondemand`, t3.medium (allocatable about 1930m CPU, 3.2 GiB), scaled manually |
| Workload | Deployment `load-simulator`, namespace `demo-load`, Service `load-simulator` (ClusterIP 8080), 1 replica, no HPA |
| Resources | CPU request 250m, **limit 1000m**; memory request 128Mi, **limit 512Mi** |
| Code | Python, image `python:3.14-slim`, script mounted from a ConfigMap. Image and code do not change between revisions |
| Configuration | Environment variables on the Deployment. A change of env creates a new ReplicaSet and a new pod with the same image |
| Monitoring | Grafana Alloy (`monitoring` namespace) sends container metrics, kube-state-metrics and pod logs to Grafana |

## Normal behaviour (baseline)

- CPU below 5% of the limit, memory working set about 30-50 MB, 0 restarts.
- One `resource_snapshot` info log every 60 seconds; no warning lines.

## Alerts and severity

| Alert | Condition | Grafana label | Xora severity |
|---|---|---|---|
| `EKSPodHighCPU` | CPU above 85% of limit for 2 min | `severity: warning` | SEV3 |
| `EKSPodHighMemory` | Working set above 80% of limit for 1 min | `severity: warning` | SEV3 |

## Known bad configurations

| Env value | Effect | Runbook |
|---|---|---|
| `RETRY_STRATEGY=aggressive` | Retries without backoff, CPU saturates the 1000m limit | runbook-highcpu.md |
| `CACHE_EVICTION=off` | In-memory cache never evicts, memory grows to the 512Mi limit | runbook-highram.md |

The fault starts about 75 seconds after the new pod starts and the service logs the setting at start (`config_override`).

## Rules for reading an incident

1. **The newest revision is the first suspect.** A ReplicaSet created minutes before the fault with an unchanged image is a configuration change, not a no-op.
2. **One change, one incident.** CPU and memory incidents come from different revisions. Lines of the other incident do not change the conclusion.
3. **The node is never the cause here.** One pod is capped at 1000m / 512Mi on a node with much more allocatable; node pressure needs several pods.
4. **Restarts drop old logs.** The new pod's logs start at its rollout; missing earlier lines is expected.
