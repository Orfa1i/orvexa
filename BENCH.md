# Orvexa Benchmarks & Artifact Sizes

> Phase 9 records WASM bundle sizes and surface build metrics. Phase 10 adds `blood bench` hot-path latency and throughput measurements.

## 1. Environment

- **Compiler**: `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)`
- **OS / Arch**: Windows 11 Pro (`10.0.26300` x86_64)
- **LLVM / Linker**: LLVM `23.1.7` (`clang.exe`, `lld-link.exe`, `wasm-ld.exe`)
- **Node.js / Browser Verification**: Node `v22.19.0`, Google Chrome (headless)

## 2. WebAssembly Artifact Sizes (Phase 9)

All WASM artifacts are built from the shared `orvexa.ui_shared` (`caps: []`) + `orvexa.domain` (`caps: []`) codebase with zero `std.Unsafe`.

| Artifact | Target | Build Command | Raw Bytes | Gzipped Bytes (`gzip -9`) | Imports Required | Runtime Verification |
|---|---|---|---|---|---|---|
| `web/dist/orvexa_web.wasm` | `wasm32-unknown` (`--emit cdylib`, `--opt z`) | `blood build web --target wasm32-unknown --emit cdylib --opt z -o web/dist/orvexa_web.wasm` | `638,986` B (`624.0 KiB`) | `249,702` B (`243.8 KiB`) | `[]` (zero imports) | Instantiated in Node `v22.19.0` (Queue -> Review -> Edit Note -> SignOff -> Released) and rendered on HTML5 `<canvas>` in headless Chrome |
| `web/dist/orvexa_wasi.wasm` | `wasm32-wasip1` (`--opt z`) | `blood build web --target wasm32-wasip1 --opt z -o web/dist/orvexa_wasi.wasm` | `29,913` B (`29.2 KiB`) | `13,692` B (`13.4 KiB`) | `wasi_snapshot_preview1` | Executed in Node `node:wasi` (`exit code 0`, verified `orvexa.ui_shared` + `orvexa.domain` airlock transitions) |

## 3. Native UI Surface Builds (Phase 9)

| Surface | Package | Build Command | Result |
|---|---|---|---|
| Native Desktop Physician Workstation | `orvexa.app` (`pkg/ui` + `ui.app` + `ui.kit`) | `blood build app` | `ok: built orvexa.app.main -> app.exe` |
| Native Admin Operator TUI | `orvexa.tui` (`pkg/tui` + `pkg/terminal`, zero C) | `blood build tui` | `ok: built orvexa.tui.main -> tui.exe` |

## 4. Hot-Path Benchmarks (`blood bench`)

_To be populated in Phase 10 (case intake, state transitions, JSON serialization, retrieval fan-out)._
