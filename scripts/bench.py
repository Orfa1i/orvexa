"""Reproduce Orvexa's benchmarks and render the charts used in README.md.

Usage (from the repo root, with `blood` and LLVM on PATH):

    python scripts/bench.py            # run blood bench + measure artifacts + render charts
    python scripts/bench.py --charts   # re-render charts from the saved results.json only

Outputs (all in docs/assets/benchmarks/):
    results.json        raw `blood bench --format=json` output + environment + artifact sizes
    hot-paths.svg       median / p95 ns per iteration, per benchmark
    artifact-sizes.svg  raw and gzip -9 sizes of the release binaries and wasm bundles

Standard library only: no third-party packages are needed.
"""

from __future__ import annotations

import gzip
import json
import platform
import subprocess
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "assets" / "benchmarks"
RESULTS = OUT / "results.json"

ARTIFACTS = [
    ("orvexa-app.exe", "dist/orvexa-app.exe", "Native desktop workstation"),
    ("orvexa-api.exe", "dist/orvexa-api.exe", "Loopback HTTP JSON API"),
    ("orvexa-tui.exe", "dist/orvexa-tui.exe", "Admin operator TUI"),
    ("orvexa_web.wasm", "web/dist/orvexa_web.wasm", "Browser canvas client"),
    ("orvexa_wasi.wasm", "web/dist/orvexa_wasi.wasm", "WASI airlock check"),
]

WORKLOAD = {
    "bench_case_intake": "Refinement checks on IDs, age, 6 vitals, ICD-10/SNOMED + lifecycle start",
    "bench_state_transitions": "Full 8-step legal lifecycle Intake to Released",
    "bench_retrieval_fanout": "Triage + decode 4 source responses + confidence degradation",
    "bench_json_roundtrip": "std.json encode + decode of an assessment with 3 citations",
}


def run(cmd: list[str]) -> str:
    out = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, check=False)
    if out.returncode != 0:
        sys.exit(f"command failed ({out.returncode}): {' '.join(cmd)}\n{out.stderr or out.stdout}")
    return out.stdout


def cpu_name() -> str:
    if platform.system() == "Windows":
        try:
            ps = ["powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_Processor).Name"]
            return subprocess.run(ps, capture_output=True, text=True, check=True).stdout.strip()
        except (OSError, subprocess.CalledProcessError):
            pass
    return platform.processor() or "unknown"


def os_name() -> str:
    ver = platform.version()
    if platform.system() == "Windows":
        # platform.release() reports "10" on Windows 11; build >= 22000 is Windows 11.
        build = int(ver.split(".")[-1]) if ver.split(".")[-1].isdigit() else 0
        return f"Windows {'11' if build >= 22000 else platform.release()} (build {ver}) {platform.machine()}"
    return f"{platform.system()} {platform.release()} {platform.machine()}"


def measure() -> dict:
    bench = json.loads(run(["blood", "bench", "obs", "--format=json"]))
    if not bench.get("ok"):
        sys.exit("blood bench reported failure")
    sizes = []
    for name, rel, role in ARTIFACTS:
        p = ROOT / rel
        if not p.exists():
            print(f"skip size: {rel} not built")
            continue
        raw = p.read_bytes()
        sizes.append({"name": name, "path": rel, "role": role, "raw_bytes": len(raw),
                      "gzip9_bytes": len(gzip.compress(raw, compresslevel=9, mtime=0))})
    return {
        "date": date.today().isoformat(),
        "environment": {
            "blood": run(["blood", "--version"]).strip(),
            "os": os_name(),
            "cpu": cpu_name(),
            "python": platform.python_version(),
        },
        "bench": bench["benchmarks"],
        "artifacts": sizes,
    }


# ---------------------------------------------------------------- SVG rendering (stdlib only)
BG, FG, MUTED, GRID = "#0b1a22", "#eaf6fb", "#9fbccb", "#21414f"
C1, C2 = "#3fc7f0", "#f2a33a"
FONT = "Segoe UI, Helvetica, Arial, sans-serif"


def esc(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def bar_chart(title: str, subtitle: str, rows: list[tuple[str, float, float]], unit: str,
              legend: tuple[str, str], fmt, ticks: list[float], log: bool) -> str:
    """Horizontal paired bars; log10 axis when values span orders of magnitude."""
    import math

    w, left, right, top, row_h = 960, 230, 120, 118, 58
    h = top + row_h * len(rows) + 78
    lo, hi = ticks[0], ticks[-1]
    span = w - left - right

    def x(v: float) -> float:
        if log:
            return left + span * (math.log10(v) - math.log10(lo)) / (math.log10(hi) - math.log10(lo))
        return left + span * (v - lo) / (hi - lo)

    s = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" '
         f'font-family="{FONT}">',
         f'<rect width="{w}" height="{h}" rx="12" fill="{BG}"/>',
         f'<text x="28" y="40" font-size="22" font-weight="600" fill="{FG}">{esc(title)}</text>',
         f'<text x="28" y="66" font-size="13.5" fill="{MUTED}">{esc(subtitle)}</text>']
    for d in ticks:
        gx = x(d)
        s.append(f'<line x1="{gx:.1f}" y1="{top - 8}" x2="{gx:.1f}" y2="{h - 64}" stroke="{GRID}"/>')
        s.append(f'<text x="{gx:.1f}" y="{h - 46}" font-size="12" fill="{MUTED}" text-anchor="middle">'
                 f'{esc(fmt(d))}</text>')
    cap = f"{unit}, log scale" if log else unit
    s.append(f'<text x="{left + span / 2:.1f}" y="{h - 20}" font-size="12" fill="{MUTED}" '
             f'text-anchor="middle">{esc(cap)}</text>')
    for i, (label, a, b) in enumerate(rows):
        y = top + i * row_h
        s.append(f'<text x="{left - 14}" y="{y + 25}" font-size="14" fill="{FG}" text-anchor="end">'
                 f'{esc(label)}</text>')
        for j, (v, c) in enumerate(((a, C1), (b, C2))):
            by = y + 6 + j * 21
            s.append(f'<rect x="{left}" y="{by}" width="{max(x(v) - left, 2):.1f}" height="17" rx="3" fill="{c}"/>')
            s.append(f'<text x="{x(v) + 6:.1f}" y="{by + 13}" font-size="12" fill="{FG}">{esc(fmt(v))}</text>')
    lx = left
    for name, c in zip(legend, (C1, C2)):
        s.append(f'<rect x="{lx}" y="{top - 34}" width="12" height="12" rx="2" fill="{c}"/>')
        s.append(f'<text x="{lx + 18}" y="{top - 24}" font-size="12.5" fill="{FG}">{esc(name)}</text>')
        lx += 110
    s.append("</svg>")
    return "\n".join(s) + "\n"


def fmt_ns(v: float) -> str:
    return f"{v:,.0f} ns" if v >= 100 else f"{v:.1f} ns"


MIB = 1048576.0


def fmt_mib(v: float) -> str:
    if v == 0:
        return "0"
    return f"{v / MIB:.2f} MiB" if v >= MIB else f"{v / 1024:.0f} KiB"


def render(r: dict) -> None:
    env = r["environment"]
    sub = f"{env['blood'].split(' (')[0]} · blood bench -O3 · {env['cpu']} · {r['date']}"
    rows = [(b["name"].split(".")[-1], b["stats"]["median_ns_per_iter"], b["stats"]["p95_ns_per_iter"])
            for b in sorted(r["bench"], key=lambda b: b["stats"]["median_ns_per_iter"])]
    (OUT / "hot-paths.svg").write_text(
        bar_chart("Orvexa hot paths: latency per operation", sub, rows, "nanoseconds per iteration",
                  ("median", "p95"), fmt_ns, [1.0, 10.0, 100.0, 1000.0, 10000.0], True), encoding="utf-8")
    rows = [(a["name"], a["raw_bytes"], a["gzip9_bytes"]) for a in r["artifacts"]]
    (OUT / "artifact-sizes.svg").write_text(
        bar_chart("Release artifact sizes", f"{env['blood'].split(' (')[0]} · release / --opt z builds · "
                  f"{r['date']}", rows, "file size", ("raw", "gzip -9"), fmt_mib,
                  [0.0, 0.5 * MIB, 1.0 * MIB, 1.5 * MIB, 2.0 * MIB, 2.5 * MIB], False), encoding="utf-8")


def table(r: dict) -> str:
    lines = ["| Benchmark | Workload | Median ns/iter | p95 ns/iter | Allocs/iter | MB/s |",
             "|---|---|---:|---:|---:|---:|"]
    for b in sorted(r["bench"], key=lambda b: b["stats"]["median_ns_per_iter"]):
        st, short = b["stats"], b["name"].split(".")[-1]
        mbs = f"{b['mb_per_sec']:.1f}" if b.get("mb_per_sec") else "-"
        lines.append(f"| `{short}` | {WORKLOAD.get(short, '')} | {st['median_ns_per_iter']:,.1f} | "
                     f"{st['p95_ns_per_iter']:,.1f} | {st['allocs_per_iter']:.0f} | {mbs} |")
    return "\n".join(lines)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    if "--charts" in sys.argv:
        r = json.loads(RESULTS.read_text(encoding="utf-8"))
    else:
        r = measure()
        RESULTS.write_text(json.dumps(r, indent=2) + "\n", encoding="utf-8")
    render(r)
    print(table(r))
    print(f"\nwrote {RESULTS.relative_to(ROOT)}, hot-paths.svg, artifact-sizes.svg")


if __name__ == "__main__":
    main()
