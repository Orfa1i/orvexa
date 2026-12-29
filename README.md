<p align="center">
  <a href="https://github.com/anomalyco/blood"><img src="docs/assets/blood-logo.png" alt="Blood programming language logo" width="300"></a>
  <br>
  <sub><b>Designed &amp; built with the <a href="https://github.com/anomalyco/blood">Blood programming language</a></b></sub>
</p>

# Orvexa — Clinical Decision-Support Workstation in Blood

**A multi-tenant clinical AI decision-support system, written end to end in the [Blood programming language](https://github.com/anomalyco/blood). It runs as a GPU-rendered desktop workstation, a WebAssembly client, a loopback JSON API and an operator TUI.**

[![Designed & Built with Blood](https://img.shields.io/badge/Designed%20%26%20Built%20with-Blood%200.0.26-8b1e2d?style=flat-square)](https://github.com/anomalyco/blood)
![Tests](https://img.shields.io/badge/tests-54%2F54%20passing-2ea44f?style=flat-square)
![Unsafe](https://img.shields.io/badge/std.Unsafe-0%20uses-1f6feb?style=flat-square)
![Targets](https://img.shields.io/badge/targets-win--x64%20%7C%20wasm32%20%7C%20wasip1-5a6b7b?style=flat-square)
![Status](https://img.shields.io/badge/status-experimental%20prototype-d29922?style=flat-square)

![Orvexa Case Queue: Vista-style glass workstation over an aurora background](docs/assets/screenshots/01-case-queue.png)

> **Not a medical device.** This is an experimental engineering prototype that runs on synthetic demo data. See [Scope & Clinical Disclaimer](#8-scope--clinical-disclaimer).

---

## 1. Why build it in Blood?

Orvexa exists to **stress-test the [Blood](https://github.com/anomalyco/blood) language on a real, safety-sensitive system** instead of toy examples. Clinical decision support is a demanding fit for a young language, because:

- **Safety rules must hold, not just usually hold.** An AI assessment must never reach `Released` without a clinician signature.
- **Patient data (PHI) must stay contained.** It must never reach logs, traces or error messages.
- **Tenants must stay isolated.** One tenant's queries must never return another tenant's rows.
- **Effects must be explicit and swappable.** HTTP calls, clocks, randomness and the database have to be replaceable with fakes so the whole pipeline can be tested offline and deterministically.

The aim was to find out whether Blood's type system, effect system, linear types and built-in verification can turn these rules into **compile-time or test-time guarantees**, and where a pre-alpha toolchain (`blood 0.0.26`) gets in the way.

Size: about 15.5k lines of Blood across 14 workspace packages, with 54 offline tests.

---

## 2. Key Blood language features demonstrated

Each feature below is used in production code. Follow the links to check how it works in practice. A fuller `file:line` index lives in [`docs/BLOOD_NOTES.md`](docs/BLOOD_NOTES.md).

| Blood feature | What it guarantees in Orvexa | Where |
|---|---|---|
| **Capability-scoped packages** (`caps: []`) | The clinical domain, the shared UI and the web build cannot touch the filesystem, network, clock or environment, because the package manifest grants them nothing. | [`domain/package.blood`](domain/package.blood), [`ui_shared/package.blood`](ui_shared/package.blood), [`web/package.blood`](web/package.blood), [`workspace.blood`](workspace.blood) |
| **Typed effects** (`needs { … } fails { … }` + `provide`) | Every side effect is visible in a function's signature, and failure sets are checked. Tests `provide` fake clocks, HTTP, logs and databases, so the 7-stage pipeline runs fully offline. | [`agents/agents.blood#L246`](agents/agents.blood#L246), [`effects/effects.blood`](effects/effects.blood), [`pipeline/pipeline_tests.blood`](pipeline/pipeline_tests.blood) |
| **Refinement types** (`type T = u8 where self <= 5`) | Vitals, ages, IDs, retry counts and source masks carry their clinical bounds in the type. Out-of-range values are rejected at the boundary by `.check()`. | [`domain/refined.blood#L4`](domain/refined.blood#L4) |
| **Nominal IDs with sealed fields** | `TenantId`, `CaseId` and `PatientOpaqueId` can't be mixed up, and tenant-scoped queries can only be built through `TenantScope`. | [`domain/ids.blood`](domain/ids.blood), [`store/`](store/) |
| **PHI containment by missing traits** | `PhiText` wraps `std.Redacted<str>` and deliberately does **not** implement `std.Show` or `std.Json`, so printing or serialising PHI is a compile error. | [`domain/ids.blood#L206`](domain/ids.blood#L206) |
| **Linear types** (`linear struct`) | Database transactions, audit tickets and agent leases must be consumed (committed, closed or released) exactly once. Leaking one is a compile error. | [`store/tx.blood#L8`](store/tx.blood#L8), [`audit/audit.blood#L39`](audit/audit.blood#L39), [`pipeline/pipeline.blood#L34`](pipeline/pipeline.blood#L34) |
| **Built-in verification** (`pkg/verify`) | Exhaustive model check of the case lifecycle (185 states), conformance testing of the real implementation against the model, and 4 deliberate mutants that must be caught. | [`verify/`](verify/), [`verify/STATECHART.md`](verify/STATECHART.md), [`verify/verify_tests.blood`](verify/verify_tests.blood) |
| **Property tests with shrinking** (`verify.property`) | Random cross-tenant pairs never leak rows; random pipelines keep the BLAKE3 audit hash chain intact. | [`store/store_tests.blood`](store/store_tests.blood), [`audit/audit_tests.blood`](audit/audit_tests.blood), [`domain/domain_tests.blood`](domain/domain_tests.blood) |
| **Deterministic concurrency** (`std.tasks`) | Multi-case runs on concurrent fibers replay reproducibly under the VM engine, including a duplicate-lease race. | [`pipeline/pipeline_tests.blood`](pipeline/pipeline_tests.blood) |
| **One UI codebase, two targets** (`pkg/ui`) | The same `draw`/`on` workstation code runs as a native D3D12 window and as a zero-import `wasm32` module painted onto `<canvas>`. | [`ui_shared/workstation.blood`](ui_shared/workstation.blood), [`app/app.blood`](app/app.blood), [`web/web.blood`](web/web.blood) |
| **Built-in tooling** | `blood check`, `lint`, `test`, `bench` and `build` for native, wasm and WASI, with no external build system. | [`scripts/bench.py`](scripts/bench.py) |

### Testing notes / developer experience

**What worked well**

- **Typed effects made offline testing the default.** Every pipeline test runs with no network or database, by swapping in `Clock.Fixed`, `http.Client.Stub`, `Store.Memory` and `AuditSink.Fake`.
- **`pkg/verify` found a real bug.** `Spec.conform` flagged a path where a signed assessment could still be edited before release. The fix is recorded in [`docs/BLOOD_NOTES.md`](docs/BLOOD_NOTES.md#4-verification-pkgverify-property-shrinking--deterministic-concurrency).
- **Linear types and missing-trait PHI containment** turned review-time rules ("always commit the transaction", "never log patient text") into compiler errors.
- **The UI ships small.** It is GPU-rendered from a ~1.5 MiB native binary, and the same code compiles to a 271 KiB (gzip) wasm module.
- **Tooling is self-contained.** One toolchain does everything: type-check, lint, test, benchmark and cross-compile.

**Early-ecosystem friction (blood 0.0.26)**

- **Offline package cache gaps.** `log`, `config`, `sql.sqlite` and `ui.web` were missing, so built-ins and a hand-written wasm/canvas bridge replaced them ([`docs/DECISIONS.md`](docs/DECISIONS.md)).
- **A `pkg/ui` bug.** Container-scoped shortcuts stopped working after screen changes, so all shortcuts are declared at root depth.
- **Linear-type rough edges.** Linear values inside `match (try …)` and `read` parameters need `try { … } catch` rewrites or explicit `move`/`clone`.
- **No formatter yet.** `blood fmt` reports "formatting is not implemented yet" in 0.0.26.
- **`blood bench` is limited.** It only accepts pure functions (no `needs`), so benchmarks cover the pure hot paths, not I/O.
- **Platform limits on Windows.** `pkg/ui` has no per-panel backdrop blur, only black drop shadows and no custom title bar, so the Vista glass look is built from gradients, lit glass quads and layered highlights.
- **Pre-alpha crypto and TLS are unaudited.** The API therefore binds to loopback only and relies on a reverse proxy for TLS ([`docs/PROXY.md`](docs/PROXY.md)).

---

## 3. Interface gallery

Native desktop workstation (`dist/orvexa-app.exe`, 1500×960 window), captured on Windows 11. All patient data is synthetic.

| | |
|---|---|
| ![Case Queue](docs/assets/screenshots/01-case-queue.png) **1. Case Queue.** Cases with their specialist agent, lifecycle state, LED confidence ladder and P/F/R/M source orbs (PubMed, openFDA, RxNorm, model endpoint). The preview panel flags abnormal vitals with `▲ HIGH` / `▼ LOW` tiles. | ![Case Review](docs/assets/screenshots/02-case-review.png) **2. Case Review.** A persistent "decision support only" banner, refined vitals, the chief complaint, the model synthesis marked *unverified*, and citations from each source. |
| ![Amend note](docs/assets/screenshots/03-amend-note.png) **3. Clinician amendment.** An optional free-text amendment before signing; the decision becomes `EditedAndAccepted`. | ![Sign-off](docs/assets/screenshots/04-sign-off-attested.png) **4. Sign-off.** An explicit attestation checkbox (Space) gates *Sign & Release*. The clinical airlock panel shows each gate. |
| ![Released](docs/assets/screenshots/05-released-locked.png) **5. Released (locked).** Signed records are immutable; corrections need an addendum case. | ![Queue after release](docs/assets/screenshots/06-queue-after-release.png) **6. Queue after release.** Case #1001 now shows *Released · locked*. |
| ![Degraded evidence](docs/assets/screenshots/07-review-degraded-paediatric.png) **7. Degraded evidence, paediatric case.** openFDA didn't respond, so its orb is hollow, a warning row shows, and confidence is lowered. Adult HR/BP/RR ranges are not applied to an 8-year-old. | ![View menu](docs/assets/screenshots/08-view-menu.png) **8. Menu bar.** Pearl-style menu with a working dropdown (View → Light theme). |
| ![Light theme](docs/assets/screenshots/09-light-theme-queue.png) **9. Light theme.** Same layout with the light palette (`t` toggles). | |

---

## 4. Benchmarks

![Hot-path latency chart](docs/assets/benchmarks/hot-paths.svg)

**What is measured:** pure hot paths from [`obs/bench.blood`](obs/bench.blood), run by `blood bench` at `-O3` with 15 samples per benchmark. Raw output, including allocation counts and RSS, is in [`docs/assets/benchmarks/results.json`](docs/assets/benchmarks/results.json).

| Benchmark | Workload | Median ns/iter | p95 ns/iter | Allocs/iter | MB/s |
|---|---|---:|---:|---:|---:|
| `bench_case_intake` | Refinement checks on IDs, age, 6 vitals, ICD-10/SNOMED + lifecycle start | 10.1 | 11.3 | 0 | – |
| `bench_state_transitions` | Full 8-step legal lifecycle, Intake → Released | 287.2 | 327.8 | 2 | – |
| `bench_retrieval_fanout` | Triage + decode 4 source responses + confidence degradation | 1,356.8 | 1,558.7 | 5 | – |
| `bench_json_roundtrip` | `std.json` encode + decode of an assessment with 3 citations | 2,177.1 | 2,364.5 | 3 | 308.7 |

![Artifact size chart](docs/assets/benchmarks/artifact-sizes.svg)

| Artifact | Role | Raw | gzip -9 |
|---|---|---:|---:|
| `orvexa-app.exe` | Native desktop workstation (`pkg/ui`, D3D12) | 1.52 MiB | 747 KiB |
| `orvexa-api.exe` | Loopback HTTP JSON API + full pipeline | 2.33 MiB | 1.16 MiB |
| `orvexa-tui.exe` | Admin operator TUI | 938 KiB | 446 KiB |
| `orvexa_web.wasm` | Browser canvas client (`wasm32-unknown`, `--opt z`, zero imports) | 696 KiB | 271 KiB |
| `orvexa_wasi.wasm` | WASI lifecycle/airlock check (`wasm32-wasip1`) | 29 KiB | 13 KiB |

**Environment:** `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)`, LLVM 23.1.7, Windows 11 Pro (build 10.0.26300, x64), Intel Core i5-10400F @ 2.90 GHz, 16 GB RAM, measured 2026-12-29. Medians vary by about ±5% between runs on this machine.

**Reproduce** (after the [Quick Start](#6-quick-start-build-run--benchmark) builds):

```bash
python scripts/bench.py            # runs blood bench, measures artifacts, rewrites results.json + both SVG charts
python scripts/bench.py --charts   # re-render charts from the saved results.json only
```

The script uses only the Python standard library. History and earlier phase numbers are in [`docs/BENCH.md`](docs/BENCH.md).

---

## 5. Architecture & project structure

```mermaid
flowchart LR
  subgraph pure["caps: [] — no I/O possible"]
    domain["orvexa.domain<br/>refined types · PhiText · CaseLifecycle"]
    ui["orvexa.ui_shared<br/>WorkstationState · draw · apply_msg"]
  end
  app["orvexa.app<br/>native window · D3D12"] --> ui
  web["orvexa.web<br/>wasm32 → canvas"] --> ui
  ui --> domain
  api["orvexa.api<br/>127.0.0.1:8080 JSON"] --> pipeline
  tui["orvexa.tui"] --> pipeline
  pipeline["orvexa.pipeline<br/>7 stages · AgentLease"] --> agents["orvexa.agents"] --> knowledge["orvexa.knowledge<br/>PubMed · openFDA · RxNorm · model"]
  pipeline --> store["orvexa.store<br/>Postgres · Memory · DbTx"]
  pipeline --> audit["orvexa.audit<br/>BLAKE3 chain"]
  pipeline --> obs["orvexa.obs<br/>OTel · bench"]
  agents & knowledge & store & audit --> effects["orvexa.effects<br/>Clock · Http · Db · Log · Rand"]
  pipeline --> domain
  verify["orvexa.verify<br/>model check · conform"] --> domain
```

**How the core and the interface connect**

- Every surface imports the same `orvexa.domain` types. The case lifecycle (`CaseLifecycle.transition`) is the single source of truth for which state changes are legal.
- The workstation UI ([`ui_shared/workstation.blood`](ui_shared/workstation.blood)) is a pure state machine: `draw(state, view)` renders, and `apply_msg(state, msg)` changes state only through domain transitions. That is why a released record is read-only in every UI.
- The **desktop app** ([`app/app.blood`](app/app.blood)) owns the native window, uploads the background image and drives `draw`/`on`.
- The **web build** ([`web/web.blood`](web/web.blood)) runs the same code in a headless scene and hands frame buffers to [`web/app.js`](web/app.js), which paints them onto `<canvas>`.
- The workstation runs on in-process synthetic cases. The full intake → retrieval → synthesis → review pipeline, with storage, audit and telemetry, is exposed separately by the loopback API and the TUI.

```text
orvexa/
├── workspace.blood        # 14-member workspace + toolchain pin
├── domain/                # pure clinical types, refinements, lifecycle (caps: [])
├── effects/               # typed effect services + live/fake layers
├── store/  audit/         # tenant-scoped storage (Postgres/Memory), BLAKE3 audit chain
├── knowledge/  agents/    # source adapters with retry/backoff, triage + 5 specialist agents
├── pipeline/              # 7-stage pipeline, AgentLease, clinician review airlock
├── verify/                # pkg/verify model, conformance SUT, STATECHART.md
├── obs/                   # OpenTelemetry tracing + bench.blood hot paths
├── api/  tui/             # loopback JSON API, admin operator console
├── ui_shared/             # shared physician workstation UI (caps: [])
├── app/                   # native desktop entry + assets/ (aurora background, converter)
├── web/                   # wasm entry, index.html, app.js canvas host
├── scripts/bench.py       # one-command benchmark + chart reproduction
└── docs/                  # design, decisions, threat model, proxy, notes
    └── assets/            # screenshots/ and benchmarks/ used by this README
```

---

## 6. Quick start (build, run & benchmark)

### Prerequisites

- **Blood toolchain `0.0.26`** from [anomalyco/blood](https://github.com/anomalyco/blood) (compiler, stdlib and the `pkg/*` packages Orvexa uses), pinned in [`workspace.blood`](workspace.blood) and [`docs/VERSIONS.md`](docs/VERSIONS.md).
- **LLVM** (`clang`, `lld-link`, `wasm-ld`) on `PATH`. Tested with LLVM 23.1.7.
- **Windows 10/11 x64** for the native desktop app (D3D12). The wasm and WASI builds work on any host.
- **Python 3.10+**, only for the benchmark script and the background-image converter.

On Windows PowerShell, put LLVM (and Rustup's `gcc-ld`, if that's where your `lld` lives) first on `PATH`:

```powershell
$env:PATH = "C:\Program Files\LLVM\bin;$env:USERPROFILE\.rustup\toolchains\stable-x86_64-pc-windows-msvc\lib\rustlib\x86_64-pc-windows-msvc\bin\gcc-ld;$env:PATH"
```

### Check and test

```powershell
blood check
blood lint
blood test --all-reaching                              # 54 tests, fully offline
blood test --release --all-reaching --skip-tag vm      # release build of the suite
```

### Run the desktop workstation

```powershell
python app/assets/make_rgba.py                         # aurora JPEG -> dist/assets/vista-aurora.rgba
blood build --release app -o dist/orvexa-app.exe
.\dist\orvexa-app.exe
```

If the `.rgba` file is missing, the app still starts and uses its gradient background. Keys: `↑/↓` or `j/k` select, `Enter` open/sign, `e` amend, `r` reject, `Space` attest, `Esc` back, `t` theme.

### Other surfaces

```powershell
blood build web --target wasm32-unknown --emit cdylib --opt z -o web/dist/orvexa_web.wasm   # then serve web/ over HTTP
blood build web --target wasm32-wasip1 --opt z -o web/dist/orvexa_wasi.wasm
blood build --release api -o dist/orvexa-api.exe    # needs ORVEXA_API_TOKEN and ORVEXA_TENANT_ID; TLS via docs/PROXY.md
blood build --release tui -o dist/orvexa-tui.exe
```

### Benchmark

```powershell
python scripts/bench.py
```

---

## 7. Documentation

- **Blood language:** [github.com/anomalyco/blood](https://github.com/anomalyco/blood) is the official repository: compiler, standard library, guides and the `pkg/ui`, `pkg/http`, `pkg/verify`, `pkg/otel` and other packages used here.

- [`docs/BLOOD_NOTES.md`](docs/BLOOD_NOTES.md): Blood feature → `file:line` index, plus every pre-alpha workaround
- [`docs/DECISIONS.md`](docs/DECISIONS.md): architecture decisions (D-001 …)
- [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md): tenant isolation, PHI containment, clinical airlock, risk register
- [`docs/DESIGN_BLUEPRINT.md`](docs/DESIGN_BLUEPRINT.md): clinical UX design blueprint
- [`docs/PROXY.md`](docs/PROXY.md): required Caddy/nginx TLS termination
- [`docs/CONVENTIONS.md`](docs/CONVENTIONS.md), [`docs/VERSIONS.md`](docs/VERSIONS.md), [`docs/BENCH.md`](docs/BENCH.md), [`verify/STATECHART.md`](verify/STATECHART.md)

---

## 8. Scope & clinical disclaimer

Orvexa is an **experimental engineering prototype and language-evaluation showcase**. It is **not** a certified medical device, and it has not been clinically validated or reviewed by any regulator.

- All patients, vitals, notes and citations are **synthetic demo data**.
- The specialist "agents" and their model outputs are decision-support stand-ins, labelled *unverified*.
- Blood `0.0.26` is pre-alpha. Its cryptography and TLS are explicitly unaudited.

Do not use this software for real patient care or with real patient data.
