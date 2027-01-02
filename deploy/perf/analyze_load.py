#!/usr/bin/env python3
"""Tasks 6 and 7 analysis.  Usage (from the deploy folder):
    python perf/analyze_load.py perf/load-results/linux-ubunt perf/load-results/windows-WIN-VM
Reads, per profile (stress, spike, soak): <p>.summary.json, <p>_timeline.csv, <p>_stats.csv (docker stats), <p>_vm.csv (VM counters), <p>.meta
Writes perf/analysis/load/summary.md (tables + correlations) and SVG charts. Standard library only."""
import csv, glob, json, math, os, re, statistics as st, sys

PROFILES = ["stress", "spike", "soak"]
PAL = ["#4e79a7", "#e15759", "#59a14f", "#f28e2b", "#76b7b2", "#af7aa1"]
UN = {"b": 1, "kb": 1e3, "mb": 1e6, "gb": 1e9, "kib": 1024, "mib": 1024 ** 2, "gib": 1024 ** 3}
BIN = 5


def size_bytes(t):
    m = re.match(r"\s*([\d.]+)\s*([A-Za-z]+)", t or "")
    return float(m.group(1)) * UN.get(m.group(2).lower(), 1) if m else None


def fnum(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def read_meta(p):
    d = {}
    if os.path.exists(p):
        for tok in open(p).read().split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                d[k] = v
    return d


def read_timeline(p):
    out = {}
    if os.path.exists(p):
        for r in csv.DictReader(open(p)):
            e = int(float(r["epoch"]))
            out[e] = {k: fnum(r[k]) for k in ("t_s", "rps", "p50_ms", "p95_ms", "p99_ms", "err_pct", "vus")}
    return out


def binof(ts):
    return int(ts // BIN) * BIN


def read_stats(p):
    """-> {bin: {'api_cpu','db_cpu','api_mem_mb','db_mem_mb'}} averaged per 5 s bin"""
    acc = {}
    if not os.path.exists(p):
        return {}
    ansi = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
    for line in open(p, encoding="utf-8", errors="ignore"):
        f = ansi.sub("", line).strip().split(",")
        if len(f) < 4:
            continue
        ts, name, cpu, mem = fnum(f[0]), f[1], f[2].rstrip("%"), size_bytes(f[3].split("/")[0])
        cpu = fnum(cpu)
        if ts is None or cpu is None or mem is None:
            continue
        key = "db" if "db" in name else "api"
        e = acc.setdefault(binof(ts), {})
        e.setdefault(key + "_cpu", []).append(cpu)
        e.setdefault(key + "_mem_mb", []).append(mem / 1024 ** 2)
    return {b: {k: st.mean(v) for k, v in e.items()} for b, e in acc.items()}


def read_vm_linux(p):
    rows = []
    for r in csv.DictReader(open(p)):
        rows.append({k: fnum(v) for k, v in r.items()})
    out = {}
    for a, b in zip(rows, rows[1:]):
        dt = b["ts"] - a["ts"]
        if dt <= 0:
            continue
        cpus = ["cpu_user", "cpu_nice", "cpu_sys", "cpu_idle", "cpu_iowait", "cpu_irq", "cpu_softirq", "cpu_steal"]
        tot = sum(b[c] - a[c] for c in cpus)
        if tot <= 0:
            continue
        idle = (b["cpu_idle"] - a["cpu_idle"]) + (b["cpu_iowait"] - a["cpu_iowait"])
        out[binof(b["ts"])] = {"vm_cpu": 100 * (1 - idle / tot), "vm_iowait": 100 * (b["cpu_iowait"] - a["cpu_iowait"]) / tot,
                               "vm_avail_mb": b["mem_avail_kb"] / 1024,
                               "disk_mbs": ((b["disk_rd_sectors"] - a["disk_rd_sectors"]) + (b["disk_wr_sectors"] - a["disk_wr_sectors"])) * 512 / 1e6 / dt,
                               "net_mbs": ((b["net_rx_bytes"] - a["net_rx_bytes"]) + (b["net_tx_bytes"] - a["net_tx_bytes"])) / 1e6 / dt}
    return out


def read_vm_windows(p, meta):
    out = {}
    start = fnum(meta.get("vm_start_epoch"))
    step = fnum(meta.get("vm_interval_s")) or 5
    if start is None:
        return out
    with open(p, newline="", encoding="utf-8", errors="ignore") as f:
        rd = csv.reader(f)
        head = next(rd, None)
        if not head:
            return out
        names = [h.lower() for h in head]
        ci = next(i for i, n in enumerate(names) if "processor time" in n)
        mi = next(i for i, n in enumerate(names) if "available mbytes" in n)
        dr = next(i for i, n in enumerate(names) if "disk read" in n)
        dw = next(i for i, n in enumerate(names) if "disk write" in n)
        ni = [i for i, n in enumerate(names) if "network interface" in n]
        for k, row in enumerate(rd):
            if len(row) < len(head):
                continue
            cpu = fnum(row[ci])
            if cpu is None:
                continue
            net = sum(fnum(row[i]) or 0 for i in ni)
            out[binof(start + step * (k + 1))] = {"vm_cpu": cpu, "vm_iowait": None, "vm_avail_mb": fnum(row[mi]),
                                                  "disk_mbs": ((fnum(row[dr]) or 0) + (fnum(row[dw]) or 0)) / 1e6, "net_mbs": net / 1e6}
    return out


def pearson(xs, ys):
    pts = [(x, y) for x, y in zip(xs, ys) if x is not None and y is not None]
    if len(pts) < 5:
        return None
    mx, my = st.mean(p[0] for p in pts), st.mean(p[1] for p in pts)
    sx = math.sqrt(sum((p[0] - mx) ** 2 for p in pts))
    sy = math.sqrt(sum((p[1] - my) ** 2 for p in pts))
    return None if sx == 0 or sy == 0 else sum((p[0] - mx) * (p[1] - my) for p in pts) / (sx * sy)


def load_run(folder, p):
    meta = read_meta(os.path.join(folder, p + ".meta"))
    summ = None
    sp = os.path.join(folder, p + ".summary.json")
    if os.path.exists(sp):
        summ = json.load(open(sp))
    tl = read_timeline(os.path.join(folder, p + "_timeline.csv"))
    stats = read_stats(os.path.join(folder, p + "_stats.csv"))
    vmp = os.path.join(folder, p + "_vm.csv")
    vm = {}
    if os.path.exists(vmp):
        vm = read_vm_linux(vmp) if "cpu_user" in open(vmp).readline() else read_vm_windows(vmp, meta)
    if not tl:
        return None
    t0 = min(tl)
    merged = []
    for b in sorted(tl):
        row = dict(tl[b])
        row.update(stats.get(b, {}))
        row.update(vm.get(b, {}))
        row["t"] = b - t0
        merged.append(row)
    return {"summary": summ, "rows": merged, "meta": meta}


def col(rows, k):
    return [r.get(k) for r in rows]


def mean_peak(rows, k):
    v = [x for x in col(rows, k) if x is not None]
    return (st.mean(v), max(v)) if v else (None, None)


def f1(x, d=1):
    return "n/a" if x is None else f"{x:.{d}f}"


def line_svg(path, title, ylabel, series):
    pts = [p for s in series.values() for p in s if p[1] is not None]
    if not pts:
        return
    W, H, L, R, T, B = 820, 380, 70, 20, 44, 70
    xmax = max(p[0] for p in pts) or 1
    ymax = (max(p[1] for p in pts) or 1) * 1.1
    pw, ph = W - L - R, H - T - B
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" font-family="Arial,sans-serif" font-size="12"><rect width="{W}" height="{H}" fill="white"/>',
         f'<text x="{W/2}" y="22" text-anchor="middle" font-size="15" font-weight="bold">{title}</text>',
         f'<text x="16" y="{T+ph/2}" transform="rotate(-90 16 {T+ph/2})" text-anchor="middle">{ylabel}</text>',
         f'<text x="{L+pw/2}" y="{H-36}" text-anchor="middle">time since start of test (s)</text>']
    for i in range(6):
        y = T + ph - ph * i / 5
        o.append(f'<line x1="{L}" y1="{y:.1f}" x2="{W-R}" y2="{y:.1f}" stroke="#ddd"/><text x="{L-6}" y="{y+4:.1f}" text-anchor="end">{ymax*i/5:.4g}</text>')
        x = L + pw * i / 5
        o.append(f'<text x="{x:.1f}" y="{T+ph+16}" text-anchor="middle">{xmax*i/5:.0f}</text>')
    for si, (name, s) in enumerate(series.items()):
        d = " ".join(f"{L+pw*x/xmax:.1f},{T+ph-ph*y/ymax:.1f}" for x, y in s if y is not None)
        o.append(f'<polyline fill="none" stroke="{PAL[si%len(PAL)]}" stroke-width="2" points="{d}"/>')
        o.append(f'<rect x="{L+si*190}" y="{H-22}" width="12" height="12" fill="{PAL[si%len(PAL)]}"/><text x="{L+si*190+18}" y="{H-12}">{name}</text>')
    o.append("</svg>")
    open(path, "w").write("\n".join(o))


def main(folders):
    os.makedirs("perf/analysis/load", exist_ok=True)
    runs = {}
    for f in folders:
        name = os.path.basename(os.path.normpath(f))
        for p in PROFILES:
            r = load_run(f, p)
            if r:
                runs[(name, p)] = r
    md = ["# Tasks 6 and 7 - load tests and resource use\n", "## Load test results (Task 6)\n",
          "| Platform | Profile | Duration s | Peak VUs | Requests | Avg RPS | p50 ms | p95 ms | p99 ms | Max ms | Error % |", "|---|---|---|---|---|---|---|---|---|---|---|"]
    for (name, p), r in runs.items():
        s = r["summary"]
        if not s:
            continue
        L = s["latency_ms"]
        md.append(f"| {name} | {p} | {f1((s.get('duration_ms') or 0)/1000,0)} | {f1(s.get('vus_max'),0)} | {s['requests']} | {f1(s['rps'])} | {f1(L['p50'])} | {f1(L['p95'])} | {f1(L['p99'])} | {f1(L['max'],0)} | {f1(100*(s.get('failed_rate') or 0),2)} |")
    md += ["", "## Resource use during the tests (Task 7)\n",
           "CPU of the VM is 0-100 % of all vCPUs; container CPU is per core (100 % = one core). Memory is the minimum available. Disk and network are mean MB/s (Windows network is the sum of all adapters, virtual ones included).\n",
           "| Platform | Profile | VM CPU mean / peak % | API CPU mean / peak % | DB CPU mean / peak % | Min avail mem MB | Disk MB/s | Net MB/s |", "|---|---|---|---|---|---|---|---|"]
    for (name, p), r in runs.items():
        rows = r["rows"]
        vc, vp = mean_peak(rows, "vm_cpu"); ac, ap = mean_peak(rows, "api_cpu"); dc, dp = mean_peak(rows, "db_cpu")
        am = [x for x in col(rows, "vm_avail_mb") if x is not None]
        dk = mean_peak(rows, "disk_mbs")[0]; nt = mean_peak(rows, "net_mbs")[0]
        md.append(f"| {name} | {p} | {f1(vc)} / {f1(vp)} | {f1(ac)} / {f1(ap)} | {f1(dc)} / {f1(dp)} | {f1(min(am) if am else None,0)} | {f1(dk,2)} | {f1(nt,2)} |")
    md += ["", "## Correlation over the test timeline (Pearson r on 5-second bins)\n",
           "| Platform | Profile | RPS vs VM CPU | RPS vs API CPU | p95 vs VM CPU | p95 vs DB CPU | RPS vs disk | RPS vs network |", "|---|---|---|---|---|---|---|---|"]
    for (name, p), r in runs.items():
        rows = r["rows"]
        c = lambda a, b: f1(pearson(col(rows, a), col(rows, b)), 2)
        md.append(f"| {name} | {p} | {c('rps','vm_cpu')} | {c('rps','api_cpu')} | {c('p95_ms','vm_cpu')} | {c('p95_ms','db_cpu')} | {c('rps','disk_mbs')} | {c('rps','net_mbs')} |")
    md.append("")
    for (name, p), r in runs.items():
        rows = r["rows"]
        xy = lambda k: [(x["t"], x.get(k)) for x in rows]
        base = f"perf/analysis/load/{name}_{p}"
        line_svg(base + "_throughput.svg", f"{name} {p}: requests per second and virtual users", "RPS / VUs", {"RPS": xy("rps"), "VUs": xy("vus")})
        line_svg(base + "_latency.svg", f"{name} {p}: latency percentiles", "ms", {"p50": xy("p50_ms"), "p95": xy("p95_ms"), "p99": xy("p99_ms")})
        line_svg(base + "_cpu.svg", f"{name} {p}: CPU use", "CPU %", {"VM total (0-100)": xy("vm_cpu"), "API container": xy("api_cpu"), "DB container": xy("db_cpu")})
        line_svg(base + "_io.svg", f"{name} {p}: disk and network", "MB/s", {"disk": xy("disk_mbs"), "network": xy("net_mbs")})
        line_svg(base + "_errors.svg", f"{name} {p}: error rate", "% failed requests", {"errors": xy("err_pct")})
    names = sorted({n for n, _ in runs})
    if len(names) >= 2:
        for p in PROFILES:
            have = {n: runs[(n, p)] for n in names if (n, p) in runs}
            if len(have) >= 2:
                for k, t, yl in (("rps", "requests per second", "RPS"), ("p95_ms", "p95 latency", "ms"), ("vm_cpu", "VM CPU", "CPU % of VM")):
                    line_svg(f"perf/analysis/load/compare_{p}_{k}.svg", f"{p}: {t}, Linux vs Windows", yl,
                             {n: [(x["t"], x.get(k)) for x in r["rows"]] for n, r in have.items()})
    open("perf/analysis/load/summary.md", "w", encoding="utf-8").write("\n".join(md))
    print("\n".join(md))
    print("Wrote perf/analysis/load/summary.md and SVG charts")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1:])
