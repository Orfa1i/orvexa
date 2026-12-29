# Orvexa Architecture & Build Decisions

## D-001: Toolchain Pinning & Windows LLVM Path
- **Decision**: Pin `toolchain: "0.0.26"` in `workspace.blood`; never run `blood update`.
- **Context**: `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)` on Windows 11 Pro (`10.0.26300` x64). `C:\Program Files\LLVM\bin` and `winget` are absent, while LLVM `23.1.7` (`clang.exe`, `lld-link.exe`, `wasm-ld.exe`) is installed at `C:\Users\PCD\AppData\Local\Programs\llvm\bin`.
- **Resolution**: Prepend `C:\Users\PCD\AppData\Local\Programs\llvm\bin` (and Rustup `gcc-ld`) to `$env:PATH`. Scratch gate (`blood check`, `blood test`, `blood build --release`) passed with default target without AVX2/`x86-64-v3` traps, so `BLOOD_CPU` is left unset unless a future build traps.

## D-002: 14-Member Blood Workspace vs. Standalone Package
- **Decision**: Use a 14-member Blood workspace (`workspace.blood`) instead of a single standalone `package.blood`.
- **Why**:
  1. **Compile-time capability isolation**: `orvexa.domain` (`domain/`) and `orvexa.ui_shared` (`ui_shared/`) declare `caps: []`, so the Blood compiler itself rejects any accidental host I/O or `provide { std.sys.Host }`.
  2. **Target separation (`wasm32-unknown` vs native)**: `orvexa.web` (`web/`) depends only on `orvexa.domain`, `orvexa.ui_shared`, `ui`, `ui.tokens`, and `abi` — avoiding `pg`, `http`, `terminal`, `tui`, and `ui.app` C/socket/console dependencies.
  3. **Distinct FFI surfaces**: `orvexa.app` (`ui` + `ui.app` with `allow_ffi: true` and `blood_ui_live_relayout_cb`) and `orvexa.tui` (`tui` + `terminal` with `caps: [.Env], allow_ffi: true`) stay cleanly isolated from backend services.
  4. **Grant & Dep exclusivity**: Blood forbids a package from appearing in both a `Dep` edge and a root `Grant`. Placing `grants` in `workspace.blood` for non-direct transitive packages (`http -> tls`, `http -> tls.io`) while keeping `schedule`, `pg`, `sql`, `ui`, and `terminal` on explicit member `Dep` edges satisfies `blood pkg lock` and `blood check`.

## D-003: Offline Package Cache & Uncached Package Substitutions
- **Decision**: Lock dependencies with `blood pkg lock --offline` against the 28 pre-cached `v0.0.26` packages in `C:\Users\PCD\AppData\Local\blood\cache\v1\pkgs`.
- **Context**: Outbound connectivity to `github.com:443` fails in this environment, and four packages (`log`, `config`, `bsqlite` required by `sql.sqlite`, and `ui.web`) were not populated in the local offline cache.
- **Substitutions**:
  - `std.Log` (built-in stdlib service) replaces `pkg/log`.
  - `std.sys.Env` + `std.json` + `std.Redacted` replaces `pkg/config`.
  - `sql` + `sql.pg` + `pg` (with an in-memory fake `orvexa.effects.Db` layer for offline tests) replaces `sql.sqlite`/`bsqlite`.
  - `orvexa.web` uses `ui` + `ui.tokens` + `abi` until `ui.web` is available in the cache.
- **Reversibility**: Adding any of the four back later is a manifest-only `Dep` + `blood pkg lock` addition once cache/network access is present.

## D-004: Type-Level Tenant Isolation (`TenantScope`, `ScopedQuery`, and `linear struct DbTx`)
- **Decision**: Enforce multi-tenant isolation at the Blood type and package-visibility boundary inside `orvexa.store`, backed by Postgres composite keys `(tenant_id, ...)` in `store/migrations/001_initial.sql` and a deterministic offline `Store.Memory` layer.
- **How cross-tenant / unscoped queries fail at compile time or the type boundary**:
  1. **Sealed `TenantScope` and `ScopedQuery` (`priv` fields)**: Both `TenantScope` (`priv tenant_id`, `priv issued_at`) and `ScopedQuery` (`priv tenant_id`, `priv query`) have private fields. Attempting to fabricate a `TenantScope` or unscoped `ScopedQuery` outside `orvexa.store` is rejected by `blood check` with `[check] rejected privacy_violation: priv struct literal is sealed to its own package and namespace`.
  2. **Package boundary (`undeclared_dep`)**: Downstream packages (`orvexa.pipeline`, `orvexa.api`, etc.) do not depend on `sql` directly; attempting to invoke `sql.frag(...)` directly is rejected with `[check] rejected undeclared_dep`.
  3. **Mandatory `TenantScope` parameter**: Every `Store` and `DbTx` query builder/repository function requires `scope: TenantScope` as its first argument; calling `orvexa.store.load_case_once(cid)` without `TenantScope` is rejected with `[check] rejected argument_arity_mismatch: expected 2 arguments, got 1`. Passing a `CaseId` in place of `TenantScope` is rejected as `type_mismatch`.
  4. **Runtime proof cross-check**: When a domain aggregate (`PatientCase`, `CaseLifecycle`, `AssessmentOutput`) or `DbTx` carries its own `tenant_id`, every `TenantScope.*` builder and `DbTx.*` method verifies `aggregate.tenant_id == scope.tenant_id() == tx.tenant_id()`, failing `StoreError.TenantMismatch` on any mismatch.
- **Linear transactions**: `DbTx` is a `linear struct` bound to `scope.tenant_id()`. Omitting `DbTx.commit(move tx)` or `DbTx.rollback(move tx)` on any branch (including `?` early returns) fails compilation with `[access] rejected linear_not_consumed`.
- **PHI at-rest columns**: `cases.chief_complaint_enc`, `cases.clinical_notes_enc`, and `assessments.summary_enc` use Postgres `BYTEA` (`sql.Val.Bytes`). Production deployments must pair this with envelope/KMS encryption before persistence because pre-alpha `std.crypto` is unaudited.

## D-005: Tamper-Evident BLAKE3 Audit Chain & Linear `AuditTicket` (Non-FIPS Scope)
- **Decision**: Implement `orvexa.audit` as an append-only per-tenant hash chain computing `entry_hash = blake3("orvexa.audit.v1|" || prev_hash || seq || timestamp_ns || tenant_id || case_id || event_kind || clinician_id || payload_hash)` (via `std.hash.Blake3` + `std.enc.hex_32`), with `AuditTicket` modeled as a `linear struct`.
- **Linear enforcement**: Starting any audited pipeline step via `begin_step(...)` returns a linear `AuditTicket` that must be consumed by `AuditTicket.record_ok(move ticket, ...)` or `AuditTicket.record_failure(move ticket, ...)`. Dropping a ticket on any `?` or error path is a compile error (`linear_not_consumed`).
- **Zero PHI in audit entries**: `AuditRecord` stores opaque IDs (`TenantId`, `CaseId`, `Option<ClinicianId>`), `AuditEventKind`, `EpochNs`, and `HashDigest` only; clinical payloads are represented strictly by their one-way `payload_hash` (`hash_phi_digest`).
- **Pre-alpha crypto caveat (also documented in `THREAT_MODEL.md`)**: Per Blood `0.0.26` warnings, `std.hash.Blake3` is unaudited pre-alpha code. Orvexa's audit hash chain provides **tamper-evidence** against casual/accidental log modification, gaps, or reordering — NOT FIPS-140 cryptographic certification or a replacement for Postgres/OS access controls.

## D-006: Exhaustive `pkg/verify` State-Machine Proof & Immutability Fix (`Signed -> Released`)
- **Decision**: Model the complete clinical lifecycle (`AssessmentState`, `AgentLabel`, `LeaseBook`/`AgentLease` active count, `AssessmentOutput` content revision, `SignatureRecord`, immutability latch, and `RetryCount` `0..=5`) in `verify/model.blood` (`OrvexaModel`), verify conformance via `Spec.conform` (`verify/sut.blood` over real `orvexa.domain.CaseLifecycle.transition`) and exhaustive trace replay over `orvexa.pipeline.LeaseBook`/`AgentLease`, and render the `@derive(verify.Statechart)` Mermaid `stateDiagram-v2` output in `verify/STATECHART.md`.
- **Real Bug Caught by `Spec.conform`**: During initial Gate 7 conformance checking, `Spec.conform` rejected `CaseLifecycle.transition` with `violated orvexa_conform release_with_edited_content conform.accepted`: when `from is .Signed` and `next is .Released`, `CaseLifecycle.transition` previously allowed `TransitionPayload { assessment: .Some(edited), .. }` to overwrite `lc.assessment` after clinician sign-off.
- **Resolution**: `domain/state.blood` (`76caaaa`) now rejects `from is .Signed && (assessment.is_some() || signature.is_some())` with `DomainError.ImmutableAfterSign`. Re-running `Spec.explore` and `Spec.conform` proves all 185 reachable states and 278 edges (`depth 18`) with all 4 fail-first `verify.breaks` mutants caught.

## D-007: Loopback HTTP JSON API (`api/`), Mandatory Edge TLS Proxy (`PROXY.md`), and API Pagination (`1..=100`)
- **Decision**: Expose Orvexa's HTTP/1.1 JSON API (`orvexa.api`) strictly on `http.LOOPBACK` (`127.0.0.1:8080`, matching `PROXY.md`), rejecting any non-loopback host/address or port `0` in `validate_loopback_bind` before binding a socket, and terminating external TLS 1.2/1.3 in Caddy or nginx (`PROXY.md`).
- **Pagination bound (`ApiPageSize = 1..=100`)**: `orvexa.domain.PageSize` (`1..=200`) is retained in `domain/refined.blood` (used internally for bounded text lengths and `store/` queries), while `orvexa.api.ApiPageSize` (`u16 where self >= 1 && self <= 100`) enforces the tighter `1..=100` HTTP API page-size invariant at `GET /v1/cases`.
- **Auth, idempotency, and PHI isolation**: `OrvexaApiApp` authenticates bearer tokens via `ApiAuthConfig` (returning `401` on missing/unknown tokens and `403` on suspended tokens or `X-Tenant-Id`/body tenant mismatches) before minting `TenantScope`, enforces mandatory `Idempotency-Key` on `POST /v1/cases` using canonical BLAKE3 intake payload fingerprints (`200` replay vs `409 Conflict`), and emits PHI-free `ErrorEnvelope { code, request_id, message }` responses and structured `std.Log` events.
