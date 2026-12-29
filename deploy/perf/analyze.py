#!/usr/bin/env python3
"""Task 5 analysis. Usage:  python perf/analyze.py perf/results/linux-ubunt perf/results/windows-WIN-VM
Reads rep*_<config>.json (k6 summary) and rep*_<config>_stats.csv (docker stats) from each folder and writes,
into perf/analysis/: tables.md (benchmark + overhead tables) and SVG charts. Standard library only."""
import csv, glob, json, os, re, statistics as st, sys

ORDER = ["off", "on-s100-short", "on-s100-long", "on-s10-short", "on-s10-long", "on-s1-short", "on-s1-long"]
LABEL = {"off": "OFF", "on-s100-short": "100% short", "on-s100-long": "100% long", "on-s10-short": "10% short",
         "on-s10-long": "10% long", "on-s1-short": "1% short", "on-s1-long": "1% long"}
UNIT = {"b": 1 / 1048576, "kib": 1 / 1024, "mib": 1, "gib": 1024, "kb": 1 / 1000 / 1.048576, "mb": 1 / 1.048576, "gb": 1000 / 1.048576}


def mem_mib(text):
    m = re.match(r"\s*([\d.]+)\s*([A-Za-z]+)", text)
    return float(m.group(1)) * UNIT.get(m.group(2).lower(), 1) if m else None


def read_stats(path):
    """returns {service: (mean_cpu_percent, mean_mem_mib)}; service = api, db, otel-collector"""
    acc = {}
    ansi = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
    with open(path, encoding="utf-8", errors="ignore") as f:
        for line in f:
            parts = ansi.sub("", line).strip().split(",", 3)
            if len(parts) < 4:
                continue
            _, name, cpu, mem = parts
            try:
                c = float(cpu.strip().rstrip("%"))
            except ValueError:
                continue
            m = mem_mib(mem)
            svc = "otel-collector" if "otel" in name else ("db" if "db" in name else "api")
            if m is not None:
                acc.setdefault(svc, []).append((c, m))
    return {s: (st.mean(c for c, _ in v), st.mean(m for _, m in v)) for s, v in acc.items()}


def load(folder):
    data = {}
    for jp in sorted(glob.glob(os.path.join(folder, "rep*_*.json"))):
        m = re.match(r"rep(\d+)_(.+)\.json$", os.path.basename(jp))
        if not m:
            continue
        rep, cfg = int(m.group(1)), m.group(2)
        try:
            r = json.load(open(jp))
        except Exception:
            continue
        if (r.get("requests") or 0) < 100:
            print("skipping failed/short run:", jp)
            continue
        row = {"rps": r.get("rps"), "p50": r["latency_ms"]["p50"], "p95": r["latency_ms"]["p95"], "p99": r["latency_ms"]["p99"],
               "err": 100 * (r.get("failed_rate") or 0)}
        sp = jp[:-5] + "_stats.csv"
        if os.path.exists(sp):
            s = read_stats(sp)
            row["api_cpu"], row["api_mem"] = s.get("api", (None, None))
            row["db_cpu"], row["db_mem"] = s.get("db", (None, None))
            c = s.get("otel-collector", (0.0, 0.0))
            row["col_cpu"], row["col_mem"] = c
            if row["api_cpu"] is not None:
                row["tel_cpu"] = row["api_cpu"] + row["col_cpu"]
                row["tel_mem"] = row["api_mem"] + row["col_mem"]
        data.setdefault(cfg, []).append(row)
    return data


def agg(rows, key):
    v = [r[key] for r in rows if r.get(key) is not None]
    if not v:
        return None, None, 0
    return st.mean(v), (st.stdev(v) if len(v) > 1 else 0.0), len(v)


def fmt(m, s, d=1):
    return "n/a" if m is None else (f"{m:.{d}f} ± {s:.{d}f}" if s else f"{m:.{d}f}")


def pct(new, base, invert=False):
    if new is None or not base:
        return None
    return (base - new) / base * 100 if invert else (new - base) / base * 100


def pf(x):
    return "n/a" if x is None else f"{x:+.1f}%"


def tables(name, data):
    cfgs = [c for c in ORDER if c in data]
    out = [f"## {name}\n", "### Benchmark results (mean ± sd over repetitions)\n",
           "| Config | n | RPS | p50 ms | p95 ms | p99 ms | Error % | API CPU % | API mem MiB | Collector CPU % | Collector mem MiB |",
           "|---|---|---|---|---|---|---|---|---|---|---|"]
    for c in cfgs:
        rows = data[c]
        cells = [fmt(*agg(rows, k)[:2], d) for k, d in (("rps", 1), ("p50", 1), ("p95", 1), ("p99", 1), ("err", 2), ("api_cpu", 1),
                                                         ("api_mem", 1), ("col_cpu", 1), ("col_mem", 1))]
        out.append(f"| {LABEL[c]} | {len(rows)} | " + " | ".join(cells) + " |")
    if "off" in data:
        b = {k: agg(data["off"], k)[0] for k in ("rps", "p50", "p95", "p99", "tel_cpu", "tel_mem", "api_cpu", "api_mem")}
        out += ["", "### Overhead versus telemetry OFF (positive = worse)\n",
                "| Config | Throughput loss | p50 | p95 | p99 | CPU (API+collector) | Memory (API+collector) |", "|---|---|---|---|---|---|---|"]
        for c in cfgs:
            if c == "off":
                continue
            a = {k: agg(data[c], k)[0] for k in b}
            out.append(f"| {LABEL[c]} | {pf(pct(a['rps'], b['rps'], True))} | {pf(pct(a['p50'], b['p50']))} | {pf(pct(a['p95'], b['p95']))} | "
                       f"{pf(pct(a['p99'], b['p99']))} | {pf(pct(a['tel_cpu'], b['tel_cpu']))} | {pf(pct(a['tel_mem'], b['tel_mem']))} |")
    out.append("")
    return "\n".join(out)


PAL = ["#4e79a7", "#e15759", "#59a14f", "#f28e2b", "#76b7b2", "#af7aa1", "#edc948"]


def bar_svg(path, title, ylabel, cats, series):
    """series = {name: [value per cat or None]} -> grouped bar chart as SVG"""
    W, H, L, R, T, B = 820, 400, 70, 20, 50, 90
    vals = [v for s in series.values() for v in s if v is not None]
    if not vals:
        return
    top = max(vals) * 1.15 or 1
    pw, ph = W - L - R, H - T - B
    gw = pw / len(cats)
    bw = gw * 0.8 / len(series)
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" font-family="Arial,sans-serif" font-size="12">',
         f'<rect width="{W}" height="{H}" fill="white"/>', f'<text x="{W/2}" y="24" text-anchor="middle" font-size="16" font-weight="bold">{title}</text>',
         f'<text x="16" y="{T+ph/2}" transform="rotate(-90 16 {T+ph/2})" text-anchor="middle">{ylabel}</text>']
    for i in range(6):
        y = T + ph - ph * i / 5
        o.append(f'<line x1="{L}" y1="{y}" x2="{W-R}" y2="{y}" stroke="#ddd"/><text x="{L-6}" y="{y+4}" text-anchor="end">{top*i/5:.4g}</text>')
    for ci, c in enumerate(cats):
        x0 = L + ci * gw + gw * 0.1
        for si, (sn, sv) in enumerate(series.items()):
            v = sv[ci]
            if v is None:
                continue
            h = ph * v / top
            o.append(f'<rect x="{x0+si*bw:.1f}" y="{T+ph-h:.1f}" width="{bw-2:.1f}" height="{h:.1f}" fill="{PAL[si%len(PAL)]}"/>')
        o.append(f'<text x="{L+ci*gw+gw/2:.1f}" y="{T+ph+16}" text-anchor="middle">{c}</text>')
    for si, sn in enumerate(series):
        o.append(f'<rect x="{L+si*170}" y="{H-30}" width="12" height="12" fill="{PAL[si%len(PAL)]}"/><text x="{L+si*170+18}" y="{H-20}">{sn}</text>')
    o.append("</svg>")
    open(path, "w").write("\n".join(o))


def main(folders):
    os.makedirs("perf/analysis", exist_ok=True)
    allp = {}
    md = ["# Task 5 - telemetry overhead results\n"]
    for f in folders:
        name = os.path.basename(os.path.normpath(f))
        data = load(f)
        if not data:
            print("no results in", f)
            continue
        allp[name] = data
        md.append(tables(name, data))
        cfgs = [c for c in ORDER if c in data]
        labs = [LABEL[c] for c in cfgs]
        for key, t, yl in (("rps", "Throughput", "requests per second"), ("p95", "p95 latency", "ms"), ("p99", "p99 latency", "ms"),
                           ("tel_cpu", "CPU of API + collector", "CPU % (100 = one core)"), ("tel_mem", "Memory of API + collector", "MiB")):
            bar_svg(f"perf/analysis/{name}_{key}.svg", f"{name}: {t}", yl, labs, {t: [agg(data[c], key)[0] for c in cfgs]})
    if len(allp) >= 2:
        names = list(allp)
        common = [c for c in ORDER if all(c in allp[n] for n in names)]
        for key, t, yl in (("rps", "Throughput, Linux vs Windows", "requests per second"), ("p95", "p95 latency, Linux vs Windows", "ms")):
            bar_svg(f"perf/analysis/compare_{key}.svg", t, yl, [LABEL[c] for c in common], {n: [agg(allp[n][c], key)[0] for c in common] for n in names})
    open("perf/analysis/tables.md", "w", encoding="utf-8").write("\n".join(md))
    print("\n".join(md))
    print("Wrote perf/analysis/tables.md and SVG charts")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1:])
