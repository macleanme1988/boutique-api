#!/usr/bin/env python3
"""Compare the Linux and Windows deployment reports (standard library only; works on any Python 3.8+).

    python compare_reports.py reports/linux-<host>.txt reports/windows-<host>.txt  [-o reports/comparison.md]

Both reports are key=value text files written by linux/verify.sh and windows/verify.ps1.
Keys are sorted into three groups:
  MUST MATCH     - configuration and image identity. A difference here breaks the "identical deployment" claim.
  EXPECTED DIFF  - things that legitimately depend on the OS (kernel, Docker edition, memory use, timings ...).
  OTHER          - everything else, shown for completeness.
"""
import argparse
import re
import sys
from pathlib import Path

MUST_MATCH = [
    r"config\.env_sha256", r"config\.compose_sha256", r"config\.env_keys", r"config\.image_ref",
    r"config\.env_has_crlf", r"image\.repo_digest", r"image\.id", r"image\.architecture", r"image\.user",
    r"container\.\w+\.restart_policy", r"container\.api\.read_only", r"check\..*", r"verdict",
]
EXPECTED_DIFF = [
    r"host\..*", r"docker\..*", r"overhead\..*", r"stats\..*", r"latency\..*", r"deploy\.seconds",
    r"windows\..*", r"image\.size_mb", r"container\.\w+\.(state|health|restart_count)",
]
IGNORE = [r"report\..*", r"failed_checks"]
NOTES = {
    "image.id": "Same image should give the same id. It can differ if the two Docker installs use different image stores; image.repo_digest is the authoritative proof.",
    "config.env_sha256": "A mismatch with identical text usually means line endings (CRLF vs LF) or a BOM.",
    "config.compose_sha256": "A mismatch with identical text usually means line endings (CRLF vs LF).",
    "config.env_has_crlf": "Must be 0 on both: a CR character inside .env breaks values on Linux.",
}


def load(path):
    data = {}
    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        data[k.strip()] = v.strip()
    return data


def group(key):
    for pat in IGNORE:
        if re.fullmatch(pat, key):
            return None
    for pat in MUST_MATCH:
        if re.fullmatch(pat, key):
            return "MUST MATCH"
    for pat in EXPECTED_DIFF:
        if re.fullmatch(pat, key):
            return "EXPECTED DIFF"
    return "OTHER"


def esc(v):
    return v.replace("|", "\\|") if v else "(absent)"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("linux"); ap.add_argument("windows"); ap.add_argument("-o", "--output", default="reports/comparison.md")
    a = ap.parse_args()
    lin, win = load(a.linux), load(a.windows)
    keys = sorted(set(lin) | set(win))
    groups = {"MUST MATCH": [], "EXPECTED DIFF": [], "OTHER": []}
    problems = []
    for k in keys:
        g = group(k)
        if g is None:
            continue
        lv, wv = lin.get(k), win.get(k)
        same = lv == wv
        # a PASS (HTTP 200) vs PASS (HTTP 200) is a match; shorten check rows
        status = "match" if same else "DIFFERENT"
        if g == "MUST MATCH" and not same:
            status = "**DIFFERENT - investigate**"
            problems.append(k)
        if g == "MUST MATCH" and k.startswith("check.") and not (str(lv).startswith("PASS") and str(wv).startswith("PASS")):
            status = "**FAILED**"
            if k not in problems:
                problems.append(k)
        groups[g].append((k, lv, wv, status))
    lines = ["# Linux vs Windows deployment comparison", "",
             f"* Linux report:   `{a.linux}`", f"* Windows report: `{a.windows}`", ""]
    if problems:
        lines += ["## Result: differences that need an explanation", ""] + [f"* `{k}`: {NOTES.get(k, 'see table')}" for k in problems] + [""]
    else:
        lines += ["## Result: configuration and image are IDENTICAL; all service checks pass on both", ""]
    for title in ("MUST MATCH", "EXPECTED DIFF", "OTHER"):
        rows = groups[title]
        if not rows:
            continue
        lines += [f"## {title}", "", "| Key | Linux | Windows | Status |", "|---|---|---|---|"]
        lines += [f"| `{k}` | {esc(lv)} | {esc(wv)} | {st} |" for k, lv, wv, st in rows]
        lines.append("")
    out = Path(a.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    print(f"\nSaved to {out}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
