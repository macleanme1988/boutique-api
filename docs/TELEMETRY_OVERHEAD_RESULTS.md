# Task 5: Telemetry overhead on the Linux and Windows VMs

## 1. Aim

Measure what OpenTelemetry instrumentation costs the Boutique API in latency, throughput, CPU and memory, and how that cost changes with (a) telemetry ON or OFF, (b) the trace sampling rate (1 %, 10 %, 100 %) and (c) the batch export interval (short or long). The same benchmark was run on the Linux VM (Docker Engine) and on the Windows VM (Docker Desktop, WSL 2).

## 2. Method

**System under test.** `meguu22/boutique-api:v1.0.0` (digest `sha256:6f3a2e21...354a`) with PostgreSQL 16, deployed with the same Compose file on both VMs (deployment study, `docs/DEPLOYMENT_STUDY.md`). Telemetry is switched with environment variables only, so no image was rebuilt between configurations.

**Configurations (7).**

| Name | Telemetry | Trace sampling | Span/log batch delay | Metric export interval |
|---|---|---|---|---|
| OFF | off | n/a | n/a | n/a |
| 100 % short / long | on | 100 % | 500 ms / 30 s | 1 s / 30 s |
| 10 % short / long | on | 10 % | 500 ms / 30 s | 1 s / 30 s |
| 1 % short / long | on | 1 % | 500 ms / 30 s | 1 s / 30 s |

Sampling used `parentbased_traceidratio`. The settings map to `OTEL_TRACES_SAMPLER_ARG`, `OTEL_BSP_SCHEDULE_DELAY`, `OTEL_BLRP_SCHEDULE_DELAY` and `OTEL_METRIC_EXPORT_INTERVAL`.

**Telemetry sink.** The API exports over OTLP/gRPC to an OpenTelemetry Collector (`otel/opentelemetry-collector-contrib:0.119.0`) whose only exporter is `nop`: it receives and discards all traces, metrics and logs. The measurement therefore isolates the cost inside the application (instrumentation and export), not the cost of Prometheus, Tempo, Loki or Grafana.

**Load.** k6 `1.0.0` ran as a container on the same Docker network as the API, with 4 constant virtual users. The same script was used on both VMs (`deploy/perf/k6/workflow.js`). The assignment's workflow (Login, Browse, Add to Cart, Checkout) was adapted because the API has no login or cart:

| Assignment step | Request used |
|---|---|
| Login | `GET /categories` (storefront landing) |
| Browse | `GET /products?category_id=...` and `GET /products/{id}` |
| Add to cart | `GET /search?q=Bench...` |
| Checkout | `POST /orders` (creates an order and reserves stock) |

**Measurements.** k6 reported requests per second and p50/p95/p99 latency. CPU % (100 % = one core) and memory of the API, database and collector containers were sampled about every 2 s with `docker stats` during the measured window.

**Procedure.** Each configuration: recreate the API (and collector when ON), wait until `/health` answers, run a warm-up (discarded), then the measured run. Repetitions used a blocked design: every configuration once per repetition, with the order reversed on even repetitions so that drift does not favour one configuration.

| | Linux VM | Windows VM |
|---|---|---|
| Warm-up / measured run | 20 s / 60 s | 30 s / 90 s |
| Repetitions | 3 (all 7 configurations) | 2 for six configurations, 1 extra pair (see section 6) |
| Virtual users | 4 | 4 |

The Windows run was made longer because that VM is much slower and produced few requests per run. Within each platform all configurations use identical settings.

**Overhead.** Because VM speed drifts over time (especially on Windows), the main overhead figures are *paired*: each ON run is compared only with the OFF run of the same repetition, and the table reports the median across pairs with the range. Throughput loss is (OFF − ON) / OFF. Latency and CPU-per-request changes are (ON − OFF) / OFF, where CPU per request is (API + collector CPU %) divided by requests per second. Scripts: `deploy/perf/analyze.py` (means and standard deviations) and `deploy/perf/paired.py` (paired overhead).

## 3. Results: Linux VM (3 repetitions)

Mean ± standard deviation over 3 repetitions. No run had request errors.

| Config | RPS | p50 ms | p95 ms | p99 ms | API CPU % | API mem MiB | Collector CPU % | Collector mem MiB |
|---|---|---|---|---|---|---|---|---|
| OFF | 86.9 ± 4.6 | 33.6 ± 1.4 | 112.6 ± 7.7 | 149.2 ± 13.7 | 90.4 ± 4.2 | 87.6 ± 9.9 | 0.0 | 0.0 |
| 100 % short | 66.1 ± 0.3 | 44.1 ± 0.6 | 144.8 ± 0.9 | 188.4 ± 8.7 | 98.4 ± 2.0 | 85.5 ± 4.6 | 0.8 ± 0.0 | 47.4 ± 9.1 |
| 100 % long | 65.3 ± 2.9 | 44.3 ± 1.4 | 146.9 ± 12.9 | 199.9 ± 16.3 | 98.8 ± 4.0 | 95.0 ± 7.0 | 0.5 ± 0.0 | 41.8 ± 0.6 |
| 10 % short | 70.6 ± 1.8 | 43.0 ± 2.2 | 129.9 ± 6.7 | 173.5 ± 15.3 | 97.2 ± 7.1 | 87.2 ± 12.9 | 0.6 ± 0.1 | 33.7 ± 2.1 |
| 10 % long | 72.9 ± 3.2 | 41.0 ± 1.6 | 126.8 ± 5.4 | 177.4 ± 16.7 | 95.9 ± 4.3 | 90.5 ± 7.7 | 0.3 ± 0.1 | 43.9 ± 13.2 |
| 1 % short | 75.1 ± 1.3 | 39.5 ± 0.4 | 124.6 ± 3.5 | 168.1 ± 6.8 | 97.1 ± 1.4 | 94.9 ± 27.5 | 0.6 ± 0.2 | 44.0 ± 12.1 |
| 1 % long | 74.2 ± 2.2 | 39.8 ± 0.4 | 126.7 ± 11.2 | 177.3 ± 15.4 | 97.2 ± 2.5 | 91.2 ± 7.4 | 0.2 ± 0.0 | 33.6 ± 3.3 |

Paired overhead versus OFF (median of 3 pairs, range in brackets; positive is worse):

| Config | Throughput loss | p50 | p95 | p99 | CPU per request |
|---|---|---|---|---|---|
| 100 % short | +23.7 % (+20 to +28) | +31.0 % (+27 to +37) | +26.8 % (+21 to +40) | +29.1 % (+19 to +32) | +47.3 % (+38 to +48) |
| 100 % long | +23.5 % (+18 to +32) | +29.8 % (+25 to +41) | +27.3 % (+13 to +54) | +44.6 % (+10 to +51) | +46.4 % (+40 to +53) |
| 10 % short | +18.3 % (+17 to +21) | +25.4 % (+23 to +35) | +12.2 % (+7 to +29) | +12.3 % (+8 to +29) | +30.6 % (+29 to +39) |
| 10 % long | +20.0 % (+8 to +20) | +25.1 % (+13 to +29) | +14.3 % (+1 to +24) | +21.1 % (+2 to +36) | +26.4 % (+24 to +31) |
| 1 % short | +13.7 % (+7 to +19) | +18.2 % (+11 to +23) | +7.2 % (+3 to +24) | +21.1 % (−2 to +22) | +24.4 % (+22 to +28) |
| 1 % long | +12.0 % (+10 to +21) | +21.0 % (+12 to +23) | +4.9 % (+2 to +33) | +11.6 % (+11 to +36) | +30.4 % (+18 to +31) |

## 4. Results: Windows VM

The Windows VM is far slower (about 6 to 26 requests per second against 66 to 87 on Linux) and its speed varied by a factor of about four between runs, so its means have very large standard deviations (for example OFF: 20.2 ± 13.1 requests per second). The paired comparison below is therefore the result to use; absolute Windows values should be read as indicative only.

Paired overhead versus OFF (median of 2 pairs, range in brackets):

| Config | Pairs | Throughput loss | p50 | p95 | p99 | CPU per request |
|---|---|---|---|---|---|---|
| 100 % short | 2 | +61.9 % (+49 to +75) | +348.6 % (+66 to +631) | +126.0 % (+100 to +152) | +159.0 % (+103 to +215) | +277.9 % (+156 to +400) |
| 100 % long | 2 | +49.5 % (+35 to +64) | +181.8 % (+67 to +296) | +53.8 % (+44 to +63) | +244.9 % (+75 to +415) | +162.2 % (+69 to +255) |
| 10 % short | 2 | +31.0 % (+26 to +36) | +79.0 % (+43 to +115) | +33.4 % (+10 to +57) | +38.0 % (+4 to +72) | +82.1 % (+80 to +84) |
| 10 % long | 2 | +30.1 % (+27 to +33) | +65.4 % (+45 to +86) | +23.5 % (+9 to +38) | +43.5 % (+42 to +45) | +60.2 % (+52 to +68) |
| 1 % short | 2 | +13.7 % (+7 to +20) | +51.5 % (+21 to +82) | −1.5 % (−23 to +20) | −2.8 % (−28 to +23) | +41.1 % (+41 to +42) |
| 1 % long | 2 | −17.4 % (−44 to +9) | +7.4 % (+5 to +10) | −15.0 % (−39 to +9) | −6.6 % (−21 to +7) | +4.7 % (−10 to +19) |

Windows pairs come from repetitions 1 and 2, except 100 % short, which uses repetitions 1 and 4. The 1 % long row spans both a loss and a gain, so it is not distinguishable from no overhead. The CPU-per-request values on Windows come from `docker stats` inside a heavily loaded nested VM; only their direction should be relied on.

Figures (in `deploy/perf/analysis/`): `linux-ubunt_rps.svg`, `linux-ubunt_p95.svg`, `linux-ubunt_p99.svg`, `linux-ubunt_tel_cpu.svg`, `linux-ubunt_tel_mem.svg`, the same set for `windows-WIN-VM`, and `compare_rps.svg` and `compare_p95.svg` (Linux against Windows), plus the paired charts `paired_<platform>_loss.svg` and `paired_<platform>_p95.svg`.

## 5. Discussion: observability against performance

1. **Telemetry has a measurable cost.** On Linux, full tracing (100 % sampling) reduced throughput by about 24 % and raised p95 latency by about 27 %, with about 47 % more CPU per request. The extra work falls on the request path: creating spans, recording metrics and formatting logs.
2. **Sampling reduces the cost in order, but does not remove it.** On both VMs the order was the same: 100 % worst, 10 % in the middle, 1 % cheapest. Even at 1 % sampling, Linux lost 12 to 14 % of its throughput and used 24 to 30 % more CPU per request. This is consistent with a fixed cost that does not depend on the number of traces kept: metrics and logs were still exported in full, and the SDK still creates span objects for every request before deciding to drop them. This benchmark does not separate those contributions, so it is a likely explanation, not a proven one.
3. **The batch export interval had no reliable effect at this load.** Short (500 ms / 1 s) and long (30 s) intervals differ by less than the run-to-run ranges at every sampling level, and their order changes between rows. The honest conclusion is "no measurable effect here". A long interval can also make the span queue overflow at high sampling, which would drop telemetry instead of slowing the service; this was not measured.
4. **The same telemetry costs far more on Windows.** At 100 % sampling the throughput loss was about two to two and a half times the Linux figure. The Windows VM runs Docker inside WSL 2 inside nested virtualization on a 2-vCPU guest, and the Docker VM was already using most of its CPU while idle. One plausible explanation is that instrumentation competes with an already scarce CPU budget. The wide ranges and n = 2 mean this should be presented as a strong indication of direction, not a precise figure.
5. **Memory.** The API's own memory did not change in any consistent way (for example 87.6 ± 9.9 MiB OFF and 85.5 ± 4.6 MiB at 100 % short). The real memory cost is the collector container, about 34 to 47 MiB in these runs, plus the operational cost of running it.
6. **Practical recommendation.** Use head sampling of 10 % or lower in normal operation and raise it temporarily while debugging; plan for roughly 10 to 15 % less capacity with telemetry enabled at 10 %; and if the remaining cost must be smaller, reduce metric and log volume as well, because trace sampling alone leaves that part unchanged.

## 6. Limitations and deviations

- **Telemetry sink.** ON runs export to a discarding collector, so the cost of the full Prometheus, Tempo, Loki and Grafana stack from Task 2 is not included.
- **Workload.** The login and cart steps are stand-ins (section 2). The load is closed-loop with 4 users, so throughput and latency are linked.
- **Shared CPU.** k6 ran inside each VM and competed with the API for the 2 vCPUs. This applies equally to every configuration, but absolute values are lower than with an external load generator.
- **Linux repetition 1.** The `OFF` and `100 % short` runs of repetition 1 failed the first time because benchmark object names collided with the earlier quick test (HTTP 409 in k6 setup). They were re-run afterwards with unique names, so those two runs were taken later than the other repetition 1 runs.
- **Windows repetitions.** The Windows VM stopped unexpectedly several times during long runs (Windows System log events 41 and 6008, with no blue-screen event 1001), and Docker left containers stuck in `Created` state. Runs were resumed after each failure. As a result, Windows has 2 paired repetitions per configuration, with `100 % short` paired in repetitions 1 and 4, and the repetition 2 `OFF` run was measured about three hours after the other repetition 2 runs. Using paired comparisons is the mitigation. Windows measurement duration (90 s) and warm-up (30 s) differ from Linux (60 s and 20 s) for the reason given in section 2.
- **Statistics.** With n = 2 to 3 no significance tests were applied; ranges are reported instead.

## 7. Evidence in the repository

| Item | Path |
|---|---|
| Method and run instructions | `docs/TELEMETRY_OVERHEAD_GUIDE.md` |
| Benchmark scripts | `deploy/perf/run_bench.sh`, `deploy/perf/run_bench.ps1` |
| k6 workload | `deploy/perf/k6/workflow.js` |
| Collector config and Compose override | `deploy/perf/otel-collector-null.yaml`, `deploy/perf/docker-compose.otel.yml` |
| Raw results (k6 JSON and logs, `docker stats` CSV, environment) | `deploy/perf/results/linux-ubunt/`, `deploy/perf/results/windows-WIN-VM/` |
| Analysis scripts, tables and charts | `deploy/perf/analyze.py`, `deploy/perf/paired.py`, `deploy/perf/analysis/` |
