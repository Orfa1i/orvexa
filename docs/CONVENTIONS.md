# Orvexa Coding Conventions & Namespace Scheme (`blood 0.0.26`)

## 1. Workspace & Namespace Scheme

Every workspace member directory `<module>/` has package name `orvexa.<module>` and uses namespace `orvexa.<module>` (or `orvexa.<module>.<sublayer>` for internal submodules).

| Directory | Package Name | Namespace | Role & Capability Boundary |
|---|---|---|---|
| `domain/` | `orvexa.domain` | `orvexa.domain` | Pure domain types, refined types, `AssessmentState` & transitions. `caps: []`, zero `needs`. |
| `effects/` | `orvexa.effects` | `orvexa.effects` | Typed effect services (`Db`, `Clock`, `HttpCall`, `Env`, `Log`, `Rand`, `AuditSink`) + live/fake layers. |
| `store/` | `orvexa.store` | `orvexa.store` | Multi-tenant SQL/Postgres storage, tenant-scoped queries, `linear` transactions. |
| `audit/` | `orvexa.audit` | `orvexa.audit` | Append-only hash-chained audit log with `linear` entry/handle guarantees. |
| `knowledge/` | `orvexa.knowledge` | `orvexa.knowledge` | External medical knowledge adapters (PubMed, openFDA, RxNorm, model endpoint) via `HttpCall`. |
| `agents/` | `orvexa.agents` | `orvexa.agents` | Router + 5 specialist AI agents (`Internal Medicine agent`, `Cardiology agent`, `Neurology agent`, `Paediatrics agent`, `Emergency Medicine agent`). |
| `pipeline/` | `orvexa.pipeline` | `orvexa.pipeline` | Clinical assessment orchestration: intake -> route -> retrieve -> synthesize -> review -> sign -> release. |
| `verify/` | `orvexa.verify` | `orvexa.verify` | `pkg/verify` exhaustive state-machine model checks and safety invariant proofs. |
| `obs/` | `orvexa.obs` | `orvexa.obs` | PHI-free OpenTelemetry (`pkg/otel`) spans, trace context, and structured logs. |
| `api/` | `orvexa.api` | `orvexa.api` | Loopback-only (`127.0.0.1`) HTTP JSON API (`pkg/http`) with tenant auth & idempotency keys. |
| `ui_shared/` | `orvexa.ui_shared` | `orvexa.ui_shared` | Pure UI view models and clinical review presentation tokens (`caps: []`). |
| `app/` | `orvexa.app` | `orvexa.app` | Native desktop physician workstation (`pkg/ui` + `ui.app` + `ui.kit`). |
| `web/` | `orvexa.web` | `orvexa.web` | Browser WASM UI target (`wasm32-unknown`, `pkg/ui` + `ui.tokens` + `abi`). |
| `tui/` | `orvexa.tui` | `orvexa.tui` | Admin operator TUI (`pkg/tui` + `pkg/terminal`). |

## 2. Language & Syntax Rules (`blood 0.0.26`)

- **No `import` statements**: Start every file with `namespace orvexa.<module>` and reference external items by full qualified paths (`orvexa.domain.CaseId`, `std.text.join`). Bare names are limited to `@prelude` (`Vec`, `Option`, `Result`, `Map`, `Set`, `Ordering`, `NotFound`, `Eq`, `Copy`, `Storable`, `Shared`, `Mutex`, `Atomic`).
- **Comments**: `//` and `///` doc comments only. Never `/* */`.
- **Bindings & Ownership**: `let` is mutable (never `let mut`). Pass `mut x` or `move x` explicitly at call sites (`dot` receivers pass `mut` automatically). Prefer `.get_view(...)` over cloning `.get(...)`.
- **Signatures**: Return type precedes effects and failures:
  `pub fn f(x: T) -> U needs { S } fails { E }`
- **Visibility**: Mark exported items and struct fields `pub`; mark internal helpers and encapsulated fields `priv`.

## 3. Non-Negotiable Safety & Security Invariants

1. **Zero `std.Unsafe`**: Never use `std.Unsafe` or `unsafe` anywhere in application code.
2. **Zero TLS in Blood**: Blood listens exclusively on loopback plain HTTP (`127.0.0.1`). Production TLS 1.2/1.3 termination is handled by Caddy/nginx in front (`PROXY.md`).
3. **Zero PHI in Logs/Traces/Errors**: `PhiText` must NEVER implement or derive `std.Show` and must never be interpolated into `"$x"` strings, error messages, or log/OTel fields. Log opaque IDs only (`TenantId`, `CaseId`, `PatientOpaqueId`, `ClinicianId`).
4. **Domain Purity & Refined Types**: Zero `needs` clauses in `domain/`. No plain `u8`/`i32`/`u64`/`str` in public `domain/` function or struct signatures — wrap every domain quantity and identifier in refined or nominal types.
5. **Clinical Airlock**: Every AI output is decision support with a `ConfidenceBand`, explicit `Citation`s, and a `"For Clinician Review"` state (`InReview`). No path may reach `Released` without a clinician `SignatureRecord` (`Signed`).
6. **Tests**: Place tests in sibling `*_tests.blood` files (`tests` batch), runnable completely offline using fake `provide` layers.
