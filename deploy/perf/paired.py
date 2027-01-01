#!/usr/bin/env python3
"""Paired overhead analysis for Task 5. Each ON run is compared ONLY with the OFF run of the SAME repetition, so slow-moving
changes in VM speed cancel out. Usage (from the deploy folder):
    python perf/paired.py perf/results/linux-ubunt perf/results/windows-WIN-VM
Writes perf/analysis/paired.md and paired_<platform>_<metric>.svg. Standard library only."""
import glob, json, os, re, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import analyze

ORDER, LABEL = analyze.ORDER, analyze.LABEL


def load_runs(folder):
    runs = {}  # (rep, cfg) -> dict
    for jp in glob.glob(os.path.join(folder, "rep*_*.json")):
        m = re.match(r"rep(\d+)_(.+)\.json$", os.path.basename(jp))
        if not m or m.group(2) not in LABEL:
            continue
        try:
            r = json.load(open(jp))
        except Exception:
            continue
        if (r.get("requests") or 0) < 100:
            continue
        row = {"rps": r["rps"], "p50": r["latency_ms"]["p50"], "p95": r["latency_ms"]["p95"], "p99": r["latency_ms"]["p99"]}
        sp = jp[:-5] + "_stats.csv"
        if os.path.exists(sp):
            s = analyze.read_stats(sp)
            if "api" in s:
                cpu = s["api"][0] + s.get("otel-collector", (0.0, 0.0))[0]
                row["cpu_per_req"] = cpu / r["rps"] if r["rps"] else None
        runs[(int(m.group(1)), m.group(2))] = row
    return runs


def rel(new, base, invert=False):
    if new is None or not base:
        return None
    return (base - new) / base * 100 if invert else (new - base) / base * 100


def summarize(vals):
    v = [x for x in vals if x is not None]
    if not v:
        return "n/a"
    return f"{st.median(v):+.1f}% ({min(v):+.0f} to {max(v):+.0f})" if len(v) > 1 else f"{v[0]:+.1f}%"


def analyse(name, runs):
    reps = sorted({r for r, _ in runs})
    cfgs = [c for c in ORDER if c != "off" and any((r, c) in runs for r in reps)]
    md = [f"## {name} (paired, each ON run vs the OFF run of the same repetition)\n",
          "Cells show the median change across pairs, with the range in brackets. Positive = worse.\n",
          "| Config | Pairs | Throughput loss | p50 | p95 | p99 | CPU per request |", "|---|---|---|---|---|---|---|"]
    table = {}
    for c in cfgs:
        cols = {"loss": [], "p50": [], "p95": [], "p99": [], "cpr": []}
        n = 0
        for r in reps:
            on, off = runs.get((r, c)), runs.get((r, "off"))
            if not on or not off:
                continue
            n += 1
            cols["loss"].append(rel(on["rps"], off["rps"], True))
            for k in ("p50", "p95", "p99"):
                cols[k].append(rel(on[k], off[k]))
            cols["cpr"].append(rel(on.get("cpu_per_req"), off.get("cpu_per_req")))
        table[c] = cols
        md.append(f"| {LABEL[c]} | {n} | " + " | ".join(summarize(cols[k]) for k in ("loss", "p50", "p95", "p99", "cpr")) + " |")
    md.append("")
    md.append("Pairs used: " + ", ".join(f"rep{r}" for r in reps if (r, "off") in runs) + " (reps with an OFF run).\n")
    for key, title, yl in (("loss", "Throughput loss vs OFF (paired median)", "% lower throughput"),
                           ("p95", "p95 latency increase vs OFF (paired median)", "% higher p95")):
        analyze.bar_svg(f"perf/analysis/paired_{name}_{key}.svg", f"{name}: {title}", yl, [LABEL[c] for c in cfgs],
                        {title: [max(st.median([x for x in table[c][key] if x is not None] or [0]), 0) for c in cfgs]})
    return "\n".join(md)


def main(folders):
    os.makedirs("perf/analysis", exist_ok=True)
    out = ["# Task 5 - paired telemetry overhead\n"]
    for f in folders:
        runs = load_runs(f)
        if runs:
            out.append(analyse(os.path.basename(os.path.normpath(f)), runs))
        else:
            print("no usable runs in", f)
    open("perf/analysis/paired.md", "w", encoding="utf-8").write("\n".join(out))
    print("\n".join(out))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1:])
