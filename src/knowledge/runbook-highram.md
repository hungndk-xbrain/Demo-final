# Runbook – HighRAM on load-simulator (EKSPodHighMemory)

Applies to: `load-simulator`, namespace `demo-load`, cluster `xora-eks-demo`. Severity: SEV3 (warning), rising if the pod is OOMKilled.

## Symptoms

- `EKSPodHighMemory` firing: working set above 80% of the 512Mi limit.
- Logs: `cache_unbounded_growth`, then `memory_pressure` with `usage_pct` 80 or more.
- Working set climbs over about 2 minutes and stays high; 0 restarts so far, node without pressure.

## Checks

1. **Newest revision:** was a ReplicaSet created a few minutes before `cache_unbounded_growth`?
2. **Configuration:** does the new pod log `config_override` with `CACHE_EVICTION=off`, and does `cache_unbounded_growth` carry `cause: CACHE_EVICTION=off`?
   - Yes → the rollout that set `CACHE_EVICTION=off` is the root cause. Stop here.
   - No `config_override`, growth proportional to requests → something kept per request; look for a code change.
3. **Limit and usage:** `kube_pod_container_resource_limits{namespace="demo-load", container="load-simulator", resource="memory"}` (536870912 bytes = 512Mi) and `container_memory_working_set_bytes` for the newest pod.
4. **OOM:** `kube_pod_container_status_last_terminated_reason{namespace="demo-load", reason="OOMKilled"}`. No series yet is expected: the incident is the risk of an OOMKilled restart.

## Mitigation

1. Roll back the revision that set the bad configuration:
   `kubectl -n demo-load rollout undo deployment/load-simulator`
2. If the rollback cannot be done now: raise the memory limit to 1Gi to avoid an OOMKilled restart (`kubectl -n demo-load set resources deployment/load-simulator --limits=memory=1Gi`).
3. Permanent: cache eviction with a size cap or TTL.

## Verify

`memory_pressure` stops, working set back to about 30-50 MB and flat for 30 minutes, no OOMKilled restart, alert resolved.
