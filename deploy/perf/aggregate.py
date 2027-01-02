#!/usr/bin/env python3
"""Turns a k6 --out json .gz file into a small per-5-second timeline CSV (so the big file never has to be uploaded).
Usage: python aggregate.py run.ndjson.gz run_timeline.csv   (runs inside a python Docker image; standard library only)"""
import csv, gzip, json, re, sys
from datetime import datetime

BIN = 5


def epoch(s):
    s = s.replace("Z", "+00:00")
    s = re.sub(r"(\.\d{6})\d+", r"\1", s)
    return datetime.fromisoformat(s).timestamp()


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(p * len(v)))] if v else None


def main(src, dst):
    bins = {}
    with gzip.open(src, "rt") as f:
        for line in f:
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if o.get("type") != "Point":
                continue
            m = o["metric"]
            if m not in ("http_req_duration", "http_req_failed", "vus"):
                continue
            d = o["data"]
            b = int(epoch(d["time"]) // BIN) * BIN
            e = bins.setdefault(b, {"lat": [], "fail": [], "vus": []})
            if m == "http_req_duration":
                e["lat"].append(d["value"])
            elif m == "http_req_failed":
                e["fail"].append(d["value"])
            else:
                e["vus"].append(d["value"])
    if not bins:
        sys.exit("no points found")
    first = min(bins)
    with open(dst, "w", newline="") as out:
        w = csv.writer(out)
        w.writerow(["t_s", "epoch", "rps", "p50_ms", "p95_ms", "p99_ms", "err_pct", "vus"])
        for b in sorted(bins):
            e = bins[b]
            n = len(e["lat"])
            w.writerow([b - first, b, round(n / BIN, 2), pct(e["lat"], .5), pct(e["lat"], .95), pct(e["lat"], .99),
                        round(100 * sum(e["fail"]) / len(e["fail"]), 2) if e["fail"] else "", round(max(e["vus"]), 1) if e["vus"] else ""])
    print("wrote", dst, len(bins), "bins")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
