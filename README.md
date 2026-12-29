# Orvexa — Multi-Tenant Clinical AI Decision-Support OS (Blood `0.0.26`)

Orvexa is an end-to-end clinical AI decision-support platform implemented in **Blood** (`anomalyco/blood`, pinned at **`blood 0.0.26`**). Every surface — HTTP JSON API, Postgres/in-memory storage, tamper-evident audit log, external medical knowledge fan-out, specialist agent pipeline, formal `pkg/verify` state-machine proofs, OpenTelemetry observability, native desktop physician workstation, WebAssembly browser client, and admin operator TUI — lives in one Blood monorepo and shares identical domain types.

> **Clinical Safety & Security Posture:**
> - **Decision support only:** Every AI output carries a `ConfidenceBand`, explicit source-backed `Citation`s, and a `"FOR CLINICIAN REVIEW — DECISION SUPPORT ONLY"` state (`InReview`). No path can reach `Released` without a clinician `SignatureRecord`.
> - **Zero TLS in Blood:** Blood binds plain HTTP strictly to `127.0.0.1:8080`. Production deployments **must** terminate TLS 1.2/1.3 in front using Caddy or nginx (see [PROXY.md](PROXY.md)).
> - **Zero PHI in logs/traces/errors:** `PhiText` intentionally does not implement `std.Show` or `std.Json`.
> - **Zero `std.Unsafe`:** No `unsafe` blocks anywhere in application code.

---

## 1. Pinned Toolchain

- **Blood:** `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)` (pinned in `workspace.blood` and `VERSIONS.md`)
- **LLVM / Linker:** LLVM `23.1.7` (`clang.exe`, `lld-link.exe`, `wasm-ld.exe`)
- **OS:** Windows 11 Pro (`x86_64`)

On Windows PowerShell 5.1, ensure LLVM and Rustup `gcc-ld` are prepended to `$env:PATH` before running `blood`:

```powershell
$env:PATH = "C:\Program Files\LLVM\bin;C:\Users\PCD\AppData\Local\Programs\llvm\bin;C:\Users\PCD\.rustup\toolchains\stable-x86_64-pc-windows-msvc\lib\rustlib\x86_64-pc-windows-msvc\bin\gcc-ld;$env:PATH"
```

---

## 2. Workspace Map (14 Packages)

| Package | Directory | Purpose |
|---|---|---|
| `orvexa.domain` | `domain/` | Pure refined/nominal types, `PhiText`, `AssessmentState`, `CaseLifecycle.transition` (`caps: []`, zero `needs`). |
| `orvexa.effects` | `effects/` | Typed effect services (`Db`, `Clock`, `HttpCall`, `Env`, `Log`, `Rand`, `AuditSink`) with live and deterministic fake layers. |
| `orvexa.store` | `store/` | Multi-tenant Postgres (`sql.pg`) & `Store.Memory` backend, `TenantScope`, `ScopedQuery`, `linear struct DbTx`, SQL DDL (`store/migrations/001_initial.sql`). |
| `orvexa.audit` | `audit/` | Append-only BLAKE3 hash-chained audit log (`AuditStore.Pg` / `AuditStore.Memory`) with `linear struct AuditTicket`. |
| `orvexa.knowledge` | `knowledge/` | PubMed, openFDA, RxNorm, and model endpoint adapters over `HttpCall` + `pkg/schedule` retries/backoff/jitter + confidence degradation. |
| `orvexa.agents` | `agents/` | Pure triage Router + 5 specialist AI agents (`Internal Medicine agent`, `Cardiology agent`, `Neurology agent`, `Paediatrics agent`, `Emergency Medicine agent`). |
| `orvexa.pipeline` | `pipeline/` | 7-stage clinical pipeline, `LeaseBook` + `linear struct AgentLease`, `ClinicianAction` review airlock, and `std.tasks.Tasks` concurrent runner. |
| `orvexa.verify` | `verify/` | `pkg/verify` 185-state exhaustive model check, `Spec.conform` over `CaseLifecycle`, 4 `verify.breaks` mutants, and `STATECHART.md`. |
| `orvexa.obs` | `obs/` | PHI-free OpenTelemetry (`pkg/otel`) 7-stage tracing, W3C `traceparent`/`tracestate` propagation, OTLP JSON/Proto encoding, and `blood bench` hot paths. |
| `orvexa.api` | `api/` | Loopback-only (`127.0.0.1:8080`) `pkg/http` JSON API with bearer auth, `Idempotency-Key` fingerprinting, `ApiPageSize` (`1..=100`), and PHI-free `ErrorEnvelope`. |
| `orvexa.ui_shared` | `ui_shared/` | Pure `pkg/ui` + `ui.kit` Physician Workstation (`Queue` -> `Review` -> `SignOff`) compiled identically for desktop and WASM (`caps: []`). |
| `orvexa.app` | `app/` | Native GPU-rendered Physician Workstation desktop app (`pkg/ui` + `ui.app`). |
| `orvexa.web` | `web/` | Browser WASM target (`wasm32-unknown --emit cdylib`) + HTML5 `<canvas>` shell (`web/index.html`, `web/app.js`) + optional `wasm32-wasip1` binary. |
| `orvexa.tui` | `tui/` | Admin Operator Console (`pkg/tui` + `pkg/terminal`): tenant queue depths, quarantined cases, `bt1_` replay tokens. |

---

## 3. Running & Verifying Every Surface

### Type-check, Lint, and Full Offline Test Suite
```powershell
blood check
blood lint
blood test --all-reaching
blood test --release --all-reaching --skip-tag vm
```

### Formal State-Machine Model Check & Deterministic Concurrency Tests
```powershell
blood test verify
blood test pipeline -k "concurrency" --engine vm
```

### HTTP JSON API + Mandatory TLS Reverse Proxy
1. Start the loopback API server (binds strictly to `127.0.0.1:8080`):
   ```powershell
   $env:ORVEXA_API_TOKEN = "replace-with-secret-token"
   $env:ORVEXA_TENANT_ID = "1"
   blood build --release api -o dist\orvexa-api.exe
   .\dist\orvexa-api.exe
   ```
2. Place Caddy or nginx in front using the exact configurations in [`PROXY.md`](PROXY.md) so external clients connect only over HTTPS (TLS 1.2/1.3) with security headers, 1 MiB body limits, rate limiting, and PHI-free access logs.

### Physician Workstation (Native Desktop)
```powershell
blood run app
# Or build release binary:
blood build --release app -o dist\orvexa-app.exe
.\dist\orvexa-app.exe
```

### Web Client (`wasm32-unknown`) & Edge Binary (`wasm32-wasip1`)
```powershell
blood build web --target wasm32-unknown --emit cdylib --opt z -o web\dist\orvexa_web.wasm
blood build web --target wasm32-wasip1 --opt z -o web\dist\orvexa_wasi.wasm
```
Serve `web/` (`web/index.html`, `web/app.js`, `web/dist/orvexa_web.wasm`) behind your static/reverse-proxy server (or open via a local HTTP server). To verify the WASI target under Node.js (`v22+`):
```powershell
node -e "import('node:fs').then(async fs => { const { WASI } = await import('node:wasi'); const wasi = new WASI({ version: 'preview1' }); const mod = await WebAssembly.compile(fs.readFileSync('web/dist/orvexa_wasi.wasm')); const inst = await WebAssembly.instantiate(mod, wasi.getImportObject()); process.exit(wasi.start(inst)); })"
```

### Admin Operator TUI
```powershell
blood run tui
# Or build release binary:
blood build --release tui -o dist\orvexa-tui.exe
.\dist\orvexa-tui.exe
```

### Hot-Path Benchmarks (`blood bench`)
```powershell
blood bench
```
Measured results and artifact sizes are recorded in [`BENCH.md`](BENCH.md).

---

## 4. Key Documentation

- [`CONVENTIONS.md`](CONVENTIONS.md) — Namespace scheme, syntax rules, and safety invariants.
- [`DECISIONS.md`](DECISIONS.md) — Architecture and engineering judgment calls (`D-001` through `D-009`).
- [`PROXY.md`](PROXY.md) — Mandatory Caddy & nginx TLS-termination configurations.
- [`THREAT_MODEL.md`](THREAT_MODEL.md) — Multi-tenant isolation, PHI containment, clinical airlock proofs, and pre-alpha risk register.
- [`BENCH.md`](BENCH.md) — `blood bench` hot-path latencies, WASM sizes, and native binary sizes.
- [`BLOOD_NOTES.md`](BLOOD_NOTES.md) — Verified `file:line` index of Blood's 4 distinctive features and pre-alpha workarounds.
- [`VERSIONS.md`](VERSIONS.md) — Pinned compiler, LLVM, and OS versions.
