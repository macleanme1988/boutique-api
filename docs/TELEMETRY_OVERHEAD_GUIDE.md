# Task 5 - Telemetry overhead benchmark: method and how to run

## Question
How much do OpenTelemetry traces, metrics and logs cost in latency, throughput, CPU and memory, and how do sampling rate and batch export interval change that cost? Measured on the Linux VM and on the Windows VM.

## Method
- Same API image on both VMs (`meguu22/boutique-api:v1.0.0`, pinned digest); only environment variables change between runs, so no rebuild is needed.
- **Configurations (7):** telemetry OFF; ON with sampling 100 %, 10 %, 1 %, each with a short export interval (batch spans/logs 500 ms, metrics 1 s) and a long one (30 s).
- **Sink:** an OpenTelemetry Collector whose exporter is `nop`: it receives and discards. The measurement therefore isolates the application-side cost (SDK + export), not the cost of Prometheus/Tempo/Loki/Grafana.
- **Load:** k6 (container `grafana/k6:1.0.0` on the same Docker network), 4 constant VUs, 20 s warm-up (discarded), then 60 s measured. Workflow: landing -> browse -> search -> checkout (`perf/k6/workflow.js`). The API has no login or cart, so login is mapped to the storefront landing request and add-to-cart to product search; checkout is a real `POST /orders`.
- **Repetitions:** 3, in a blocked order (every config once per repetition, order reversed on even repetitions) so drift (disk cache, database growth) does not favour one configuration.
- **Metrics:** requests/s, p50/p95/p99 latency, error rate (k6); CPU % and memory of the API, database and collector containers (`docker stats`, sampled about every 2 s during the measured window). CPU % is per core: 100 % = one full core.
- **Overhead %** = (value with telemetry - value OFF) / value OFF; throughput loss = (OFF - ON) / OFF. CPU and memory overhead use API + collector against API alone.

## Known limits (state them in the report)
- k6 runs inside the same VM as the API, so they compete for 2 vCPUs. This applies equally to every configuration and both VMs, but absolute numbers are lower than with an external load generator.
- Trace sampling affects traces only. Metrics and logs are still exported at 100 %, so 1 % sampling cannot remove the whole cost.
- With the long interval (30 s) the span queue (default 2048) can fill at 100 % sampling, and the SDK then drops spans. That is part of the trade-off, not an error.
- The database grows between runs (each run creates products and orders); blocked ordering spreads this effect.
- Windows VM uses `docker-compose.windows.yml` (30 s health timeout), as in the deployment study.

## Run it (Linux VM)
```bash
cd ~/boutique-api/deploy
bash perf/run_bench.sh --quick      # 1-2 minutes, checks everything works
bash perf/run_bench.sh              # full run, roughly 45-60 minutes
bash perf/run_bench.sh --first-rep 1 --reps 1 --configs "off on-s100-short"   # re-run chosen configs only
```
## Run it (Windows VM, PowerShell)
```powershell
cd C:\Users\vboxuser\boutique-api-main\deploy
Set-ExecutionPolicy -Scope Process Bypass
.\perf\run_bench.ps1 -Quick
.\perf\run_bench.ps1
```
Results land in `deploy/perf/results/<platform>-<hostname>/` (JSON per run, stats CSV per run, `env.txt`, `index.csv`). Both scripts restore the normal stack (telemetry off) at the end.

## Analyse (on the laptop, with both result folders in the repo)
```powershell
python perf\analyze.py perf\results\linux-ubunt perf\results\windows-WIN-VM
```
Produces `perf/analysis/tables.md` and SVG charts (throughput, p95, p99, CPU, memory per platform, plus Linux-vs-Windows).
