# Tasks 6 and 7 - load tests and resource monitoring: method and how to run

## Workload
One k6 script (`deploy/perf/k6/stress.js`), three profiles, run unchanged on the Linux and Windows VMs. The shopper workflow is the one used in Task 5 (landing, browse, search, checkout; login and cart are stand-ins because the API has neither). Every request has a 10 s timeout, so an overloaded server shows up as errors.

| Profile | Shape | Duration |
|---|---|---|
| stress | ramping VUs: 25 %, 50 %, 75 %, 100 % of the peak (90 s each), hold 120 s, ramp down 30 s | about 8.5 min |
| spike | 2 VUs for 60 s, jump to the peak in 10 s, hold 60 s, drop to 2 in 10 s, recover 120 s | about 4.5 min |
| soak | constant 4 VUs | 30 min |

Peak is 20 VUs on both VMs (`--maxvus`). Telemetry is OFF (the normal deployment), so the platform is tested, not the instrumentation.

## What is recorded for each profile (Task 7 uses the same runs)
- k6: summary JSON, HTML dashboard report, full event stream (gzip) and a 5-second timeline (requests per second, p50/p95/p99, error %, VUs).
- `docker stats` of the API and database containers about every 2 s.
- VM level every 5 s: Linux reads `/proc` (CPU, memory, disk, network); Windows uses `typeperf` (CPU, available memory, disk bytes/s, network bytes/s).
- Everything carries epoch timestamps (or a start epoch plus fixed interval on Windows), so it lines up with the k6 timeline.

## Run (Linux VM)
```bash
cd ~/boutique-api/deploy
bash perf/run_load.sh --quick                  # about 6 minutes: checks everything works
bash perf/run_load.sh --profiles "stress"      # one profile at a time is the safest
bash perf/run_load.sh --profiles "spike"
bash perf/run_load.sh --profiles "soak"        # 30 minutes
```
## Run (Windows VM)
```powershell
cd C:\Users\vboxuser\boutique-api-main\deploy
Set-ExecutionPolicy -Scope Process Bypass
.\perf\run_load.ps1 -Quick
.\perf\run_load.ps1 -Profiles "stress"
.\perf\run_load.ps1 -Profiles "spike"
.\perf\run_load.ps1 -Profiles "soak"
```
Results go to `deploy/perf/load-results/<platform>-<hostname>/`. Move the large `*.ndjson.gz` files out before uploading to GitHub (they are only needed to build the timeline).

## Analyse (laptop)
```powershell
cd C:\Users\Supremo\boutique-api\deploy
python perf\analyze_load.py perf\load-results\linux-ubunt perf\load-results\windows-WIN-VM
```
Writes `perf/analysis/load/summary.md` (load results, resource use, correlations) and SVG charts (throughput, latency, CPU, disk/network, errors per run, and Linux-vs-Windows comparisons).

## Limits to state in the report
- k6 runs inside each VM and shares the 2 vCPUs with the API and database.
- Windows VM: docker-container CPU is per core; VM network is summed over all adapters (virtual ones included); the VM has crashed under long load, so runs are done one profile at a time.
- The database grows during each run (orders are created); each profile starts from a fresh API container but not a fresh database.
