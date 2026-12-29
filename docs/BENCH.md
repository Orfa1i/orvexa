# Orvexa Benchmarks & Artifact Sizes

## Current results (2026-12-29, reproducible)

Reproduce with `python scripts/bench.py`. It runs `blood bench obs --format=json`, measures release artifact sizes (raw and gzip -9), and rewrites [`assets/benchmarks/results.json`](assets/benchmarks/results.json), [`hot-paths.svg`](assets/benchmarks/hot-paths.svg) and [`artifact-sizes.svg`](assets/benchmarks/artifact-sizes.svg).

Environment: `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)`, LLVM 23.1.7, Windows 11 Pro build 10.0.26300 x64, Intel Core i5-10400F @ 2.90 GHz, 16 GB RAM.

| Benchmark | Median ns/iter | p95 ns/iter | Allocs/iter | MB/s |
|---|---:|---:|---:|---:|
| `bench_case_intake` | 10.1 | 11.3 | 0 | – |
| `bench_state_transitions` | 287.2 | 327.8 | 2 | – |
| `bench_retrieval_fanout` | 1,356.8 | 1,558.7 | 5 | – |
| `bench_json_roundtrip` | 2,177.1 | 2,364.5 | 3 | 308.7 |

| Artifact | Raw bytes | gzip -9 bytes |
|---|---:|---:|
| `dist/orvexa-app.exe` | 1,590,272 | 765,142 |
| `dist/orvexa-api.exe` | 2,442,240 | 1,211,514 |
| `dist/orvexa-tui.exe` | 960,000 | 456,663 |
| `web/dist/orvexa_web.wasm` | 712,351 | 277,460 |
| `web/dist/orvexa_wasi.wasm` | 30,152 | 13,582 |

The desktop app grew from 1.44 MiB to 1.52 MiB, and the web wasm from 624 KiB to 696 KiB, since Phase 10. Both changes come from the workstation UI redesign (glass primitives, menu bar, image layer). Hot-path medians are within ±5% of the Phase 10 run.

---

## History (Phase 9 & 10 snapshot)

> Phase 9 records WASM bundle sizes and surface build metrics. Phase 10 adds `blood bench` hot-path latency and throughput measurements plus release native binary sizes.

## 1. Environment

- **Compiler**: `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)`
- **OS / Arch**: Windows 11 Pro (`10.0.26300` x86_64)
- **LLVM / Linker**: LLVM `23.1.7` (`clang.exe`, `lld-link.exe`, `wasm-ld.exe`)
- **Node.js / Browser Verification**: Node `v22.19.0`, Google Chrome (headless)

## 2. WebAssembly Artifact Sizes (Phase 9 & 10)

All WASM artifacts are built from the shared `orvexa.ui_shared` (`caps: []`) + `orvexa.domain` (`caps: []`) codebase with zero `std.Unsafe`.

| Artifact | Target | Build Command | Raw Bytes | Gzipped Bytes (`gzip -9`) | Imports Required | Runtime Verification |
|---|---|---|---|---|---|---|
| `web/dist/orvexa_web.wasm` | `wasm32-unknown` (`--emit cdylib`, `--opt z`) | `blood build web --target wasm32-unknown --emit cdylib --opt z -o web/dist/orvexa_web.wasm` | `638,986` B (`624.0 KiB`) | `249,702` B (`243.8 KiB`) | `[]` (zero imports) | Instantiated in Node `v22.19.0` (Queue -> Review -> Edit Note -> SignOff -> Released) and rendered on HTML5 `<canvas>` in headless Chrome |
| `web/dist/orvexa_wasi.wasm` | `wasm32-wasip1` (`--opt z`) | `blood build web --target wasm32-wasip1 --opt z -o web/dist/orvexa_wasi.wasm` | `29,913` B (`29.2 KiB`) | `13,692` B (`13.4 KiB`) | `wasi_snapshot_preview1` | Executed in Node `node:wasi` (`exit code 0`, verified `orvexa.ui_shared` + `orvexa.domain` airlock transitions) |

## 3. Release Native Binary Sizes (Phase 10)

| Surface | Package | Release Build Command | Artifact Path | Raw Bytes |
|---|---|---|---|---|
| Loopback HTTP JSON API | `orvexa.api` (`pkg/http` + full 7-stage pipeline) | `blood build --release api -o dist/orvexa-api.exe` | `dist/orvexa-api.exe` | `2,432,000` B (`2.32 MiB`) |
| Native Desktop Physician Workstation | `orvexa.app` (`pkg/ui` + `ui.app` + `ui.kit`) | `blood build --release app -o dist/orvexa-app.exe` | `dist/orvexa-app.exe` | `1,507,840` B (`1.44 MiB`) |
| Native Admin Operator TUI | `orvexa.tui` (`pkg/tui` + `pkg/terminal`, zero C) | `blood build --release tui -o dist/orvexa-tui.exe` | `dist/orvexa-tui.exe` | `960,000` B (`937.5 KiB`) |

## 4. Hot-Path Benchmarks (`blood bench`, `-O3`)

Measured in `obs/bench.blood` using `blood bench` (`-O3`, pure functions with zero `needs`):

| Benchmark | Workload | Median (`ns/iter`) | p95 (`ns/iter`) | Throughput (`MB/s`) | Peak RSS |
|---|---|---|---|---|---|
| `orvexa.obs.bench_case_intake` | Refinement `.check()` bounds (`NonZeroId`, `AgeMonths`, 6 vitals, `Icd10Code`, `SnomedCode`) + hemodynamic check + `CaseLifecycle.new` | `10.33` | `11.91` | `-` | `3.7 MiB` |
| `orvexa.obs.bench_state_transitions` | Full 8-step legal state sequence (`Intake -> Routed -> Assigned -> Retrieving -> Synthesized -> InReview -> Signed -> Released`) | `268.5` | `287.6` | `-` | `3.7 MiB` |
| `orvexa.obs.bench_json_roundtrip` | `std.json.encode` + `std.json.decode` of structured assessment + 3 source-backed citations + signature | `2155.8` | `2560.2` | `311.7` | `3.8 MiB` |
| `orvexa.obs.bench_retrieval_fanout` | Triage classification (`classify_case`) + 4-source JSON decoding (`PubMed`, `openFDA`, `RxNorm`, `ModelEndpoint`) + `SourceMask` & `ConfidenceBand.degrade_for_sources` | `1344.2` | `1806.5` | `-` | `3.7 MiB` |
