# Runbook – HighCPU on load-simulator (EKSPodHighCPU)

Applies to: `load-simulator`, namespace `demo-load`, cluster `xora-eks-demo`. Severity: SEV3 (warning).

## Symptoms

- `EKSPodHighCPU` firing: CPU above 85% of the 1000m limit.
- Logs: `worker_hot_loop`, then `cpu_saturation` with `usage_pct` 85-100.
- CFS throttled periods rising, 0 restarts, node without pressure.

## Checks

1. **Newest revision:** was a ReplicaSet created a few minutes before `worker_hot_loop`?
2. **Configuration:** does the new pod log `config_override` with `RETRY_STRATEGY=aggressive`, and does `worker_hot_loop` carry `cause: RETRY_STRATEGY=aggressive`?
   - Yes → the rollout that set `RETRY_STRATEGY=aggressive` is the root cause. Stop here.
   - No `config_override`, but request volume rose → load, not a fault; scale out.
   - Several pods saturated and the node shows CPU pressure → capacity problem; add a node.
3. **Limit:** confirm the limit is 1000m with `kube_pod_container_resource_limits{namespace="demo-load", container="load-simulator", resource="cpu"}` (value 1).

## Mitigation

1. Roll back the revision that set the bad configuration:
   `kubectl -n demo-load rollout undo deployment/load-simulator`
2. If the rollback cannot be done now: restart the pod to clear the stuck worker (`kubectl -n demo-load rollout restart deployment/load-simulator`); the fault returns while the bad env stays.
3. Permanent: exponential backoff and a retry cap in the request worker.

## Verify

`cpu_saturation` stops, CPU below 5% of the limit for 10 minutes, the new pod logs no `config_override`, alert resolved.
