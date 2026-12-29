# Orvexa Threat Model & Pre-Alpha Risk Register (`THREAT_MODEL.md`)

This document defines the security boundaries, type-enforced invariants, clinical safety airlock, and pre-alpha compiler/stdlib risk mitigations for **Orvexa**, a multi-tenant clinical AI decision-support OS built in **Blood (`0.0.26`)**.

---

## 1. System Scope & Trust Boundaries

```text
  Untrusted / External Zone                 Trusted Host Boundary (Loopback Only)
  ─────────────────────────                 ─────────────────────────────────────
  [Clinicians / Web WASM / API Clients]
                 │
                 │ HTTPS (TLS 1.2 / 1.3)
                 ▼
  [Caddy / nginx Reverse Proxy]  ──(1)──►  [Orvexa API: pkg/http @ 127.0.0.1:8080]
   - Terminates TLS                         - Validates bearer token & mints TenantScope
   - Enforces headers, 1 MiB body limit,    - Enforces refined domain types & ApiPageSize
     & per-IP/tenant rate limits            - Rejects unsigned record release (airlock)
                                                       │
                    ┌──────────────────────────────────┼──────────────────────────────────┐
                    ▼                                  ▼                                  ▼
           [Postgres (pkg/pg)]              [External HttpCall]                [Observability / Logs]
            - tenant_id on all rows          - PubMed / openFDA / RxNorm        - std.Log / pkg/otel
            - linear DbTx transactions       - Model inference endpoints        - Opaque IDs & enums ONLY
            - TenantScope + ScopedQuery      - Timeouts, retries, backoff       - Zero PhiText allowed
```

### Core Security Invariants
1. **Zero `std.Unsafe`:** Application code never invokes `std.Unsafe` or `unsafe` blocks; package capability manifests (`package.blood`) forbid raw unsafe escape hatches.
2. **Zero TLS in Blood:** Blood binds plain HTTP strictly to `http.LOOPBACK` (`127.0.0.1:8080`, validated by `orvexa.api.validate_loopback_bind`) behind Caddy/nginx (`PROXY.md`).
3. **Zero PHI in Logs, Traces, or Errors:** Patient identifiers, free-text clinical notes, and model outputs never cross into `stdout`/`stderr`, `std.Log`, `pkg/otel`, HTTP error bodies, or proxy access logs.
4. **Clinical Safety Airlock:** No AI output can transition to `Released` without an explicit clinician `SignatureRecord`, and no output is presented as an autonomous diagnosis.
5. **Pinned Pre-Alpha Toolchain:** `toolchain: "0.0.26"` (`workspace.blood`) and `package.lock` are pinned; no mid-build `blood update`.

---

## 2. Multi-Tenant Isolation Model

Orvexa enforces tenant isolation through **compile-time capability typing**, **package visibility boundaries**, **storage schema discipline**, and **property-based verification**, rather than developer convention alone.

### 2.1 Type-Level `TenantScope` & `ScopedQuery`
- Authentication at the HTTP API boundary (`orvexa.api.ApiAuthConfig`) verifies the caller's bearer token and cross-checks `X-Tenant-Id` / request body `tenant_id` before calling `orvexa.store.TenantScope.from_auth(tenant_id, issued_at)`.
- Both `orvexa.store.TenantScope` (`priv tenant_id`, `priv issued_at`) and `orvexa.store.ScopedQuery` (`priv tenant_id`, `priv query`) have **private (`priv`) fields** (`store/scope.blood`). Outside `orvexa.store`, fabricating a `TenantScope` or unscoped `ScopedQuery` is rejected by `blood check` with `privacy_violation`.
- Downstream packages (`orvexa.pipeline`, `orvexa.api`, `orvexa.obs`, etc.) do not depend on `sql` directly; attempting to bypass `orvexa.store` with raw `sql.frag(...)` is rejected with `undeclared_dep`.
- Every `Store` and `DbTx` query builder and repository function requires `scope: TenantScope` as its first argument; plain primitive IDs (`u64`, `str`, `i32`) are banned from public `domain/` signatures (`TenantId`, `CaseId`, `PatientOpaqueId`, `ClinicianId`, `SignatureId` are distinct nominal wrappers over `NonZeroId`).
- **Runtime proof cross-check:** Every `TenantScope.*` builder and `DbTx.*` method asserts `aggregate.tenant_id == scope.tenant_id() == tx.tenant_id()`, failing `StoreError.TenantMismatch` on any mismatch.

### 2.2 Postgres `tenant_id` Scoping & `linear struct DbTx`
- **Every tenant-scoped table** (`store/migrations/001_initial.sql`) carries a non-null `tenant_id` column: `tenants`, `cases`, `case_medications`, `assessments`, `citations`, `clinician_signatures`, and `audit_log`.
- Primary keys, foreign keys, and uniqueness constraints (including `idempotency_key` on `cases`) are scoped by `(tenant_id, ...)` so an ID or idempotency key from Tenant A cannot collide with or reference a row belonging to Tenant B.
- **Linear transactions:** `orvexa.store.DbTx` (`store/tx.blood`) is a `linear struct` bound to `scope.tenant_id()`. Omitting `DbTx.commit(move tx)` or `DbTx.rollback(move tx)` / `DbTx.rollback_quiet(move tx)` on any branch (including `?` early exits) fails compilation with `linear_not_consumed`.
- **PHI at-rest columns:** `cases.chief_complaint_enc`, `cases.clinical_notes_enc`, and `assessments.summary_enc` store `BYTEA` (`sql.Val.Bytes`). Production deployments must pair this with external/KMS envelope encryption prior to persistence because pre-alpha `std.crypto` is unaudited.

### 2.3 Cross-Tenant Isolation Verification
- **Compile-time barriers:** `orvexa.store` privacy (`privacy_violation`), package deps (`undeclared_dep`), mandatory `TenantScope` arity (`argument_arity_mismatch`), and nominal ID types (`type_mismatch`).
- **Cross-tenant property tests:** `store/store_tests.blood` (`verify.property(seed: 404, trials: 120)`) generates arbitrary pairs `(tenant_a, tenant_b)` where `tenant_a != tenant_b`, writes cases and idempotency keys under `tenant_a`, and proves that reads, listings, idempotency lookups, and cross-scoped `DbTx` operations under `tenant_b` return `.None` / empty or fail `StoreError.TenantMismatch`.

---

## 3. PHI Handling & Zero-PHI-in-Logs Boundary

Protected Health Information (PHI) — patient identifiers, clinical histories, free-text case notes, and LLM-generated assessment summaries — must never appear in operational telemetry or error responses.

### 3.1 Type-Level Containment (`PhiText` & `std.Redacted`)
- **`PhiText` non-`Show` wrapper (`domain/ids.blood`):** Free-text clinical inputs (`PatientCase.chief_complaint`, `PatientCase.clinical_notes`) and model outputs (`AssessmentOutput.summary`) are wrapped in `PhiText`, which **does not implement or derive `std.Show`** or `std.Json`.
  - Because Blood's string interpolation (`"$x"`), `std.text.show<T: Show>`, and `std.Log` formatting require `std.Show`, passing `PhiText` into any log statement, OTel attribute, or error message fails compilation.
  - Downstream envelopes/DTOs carrying `PhiText` (`ReviewEnvelope`, `ReleasedRecord`, `StoredCase`, `WorkstationCase`, `CaseIntakeRequest`, `CaseReviewRequest`, `AssessmentDto`, `CaseDetailResponse`) likewise omit `std.Show`.
- **`std.Redacted<T>`:** Credentials, API tokens, and sensitive ingestion strings use `std.Redacted<str>`, which renders `<redacted>` under `std.Show` and requires `.expose()` / `PhiText.from_redacted(...)` at controlled boundaries.

### 3.2 Telemetry, Error, and Proxy Boundaries

| Surface | Allowed Data | Prohibited Data | Enforcement |
|---|---|---|---|
| `std.Log` / `stdout` / `stderr` | `TenantId`, `CaseId`, event tag (`case_intaken`, `assessment_released`), timestamps | `PhiText`, patient names, MRNs, notes, LLM outputs, raw SQL payloads | `PhiText` has no `std.Show`; `orvexa.effects.Log` accepts opaque IDs + static event names only |
| `pkg/otel` (`orvexa.obs`) spans & OTLP exports | Stage name (`intake`..`release_airlock`), `tenant.id`, `case.id`, `orvexa.specialty`, `orvexa.agent`, `orvexa.confidence`, `orvexa.degraded_sources`, `orvexa.state`, W3C `traceparent`/`tracestate` (`orvexa_tenant=t<id>`) | Prompt text, clinical complaints/notes, clinician amendments, model summaries | `StageTraceMeta` accepts typed domain IDs/enums/counts only — zero `PhiText` fields |
| HTTP JSON error responses (`orvexa.api`) | `ErrorEnvelope { code, request_id, message }` fixed static categories | Raw JSON/query/path input echoes, stack/SQL fragments, `PhiText` | Fixed error-mapping helper; input echoes stripped |
| Proxy access logs (`PROXY.md`) | Timestamp, method, normalized `$uri`, status, bytes | Query string, `Authorization`, `Cookie`, `Idempotency-Key`, request/response bodies | Caddy `format filter` / nginx `orvexa_no_phi` log format |

### 3.3 Canary PHI Grep-Assertion Tests
- **`api/api_tests.blood`:** Injects `"CANARY_*"` strings into patient complaints, clinical notes, clinician amendments, malformed JSON, invalid vitals, idempotency conflicts, query strings, paths, and auth failures across 11 error paths and full happy-path execution, then decodes all `ErrorEnvelope`s and captures `TestStdLog` records to assert **zero** occurrences of `"CANARY_"`.
- **`obs/obs_tests.blood`:** Feeds `"CANARY_*"` strings through all 7 traced pipeline stages (normal, degraded RxNorm 503, and failed intake), exports spans via `otel.BatchProcessor` -> `otel.MemoryExporter`, encodes via `otel.encode_spans_json`, `otel.encode_export_trace_json`, and `otel.encode_export_trace_request`, and asserts **zero** `"CANARY_"` substrings anywhere in `SpanData`, OTLP/JSON, or OTLP/Protobuf bytes.
- **`audit/audit_tests.blood` & `effects/effects_tests.blood`:** Verify zero `"CANARY_PHI"` / `"SENTINEL_PHI"` leaks into `AuditRecord` `Show`/`Json` or `Log.Fake` snapshots.

---

## 4. Clinical Safety Airlock

Orvexa is strictly a **clinical decision-support** system. It never presents an AI output as a settled diagnosis or allows any automated path to release a clinical record without clinician sign-off.

### 4.1 `AssessmentState` & `pkg/verify` 185-State Airlock Proof
The core lifecycle (`AssessmentState` and `CaseLifecycle.transition` in `domain/state.blood`) is exhaustively verified by `orvexa.verify` (`verify/model.blood`, `verify/sut.blood`, `verify/verify_tests.blood`):

- **Exhaustive state space:** `Spec.explore` proves **185 reachable states** and **278 transitions** (`is_exhausted() == true`) with zero invariant violations.
- **Hard Airlock Invariant:** From every reachable state — including every error, timeout, partial-retrieval degradation, rejection, and retry path (`0..=5`) — `Released` is **unreachable** without a valid non-rejected `SignatureRecord` (`ClinicianId`, `SignatureId`, `EpochNs`, `ReviewDecision`) and non-empty `Citation`s (`for_clinician_review: true`).
- **Real Bug Caught by `Spec.conform`:** Initial conformance testing flagged `violated orvexa_conform release_with_edited_content conform.accepted`: `Signed -> Released` previously accepted an edited `AssessmentOutput` payload. Fixed in commit `76caaaa` (`domain/state.blood:142-144`) by rejecting `from is .Signed && (assessment.is_some() || signature.is_some())` with `DomainError.ImmutableAfterSign`.
- **Single-Specialist Mutual Exclusion:** `verify/verify_tests.blood` replays all 185 model traces against `orvexa.pipeline.LeaseBook` and linear `AgentLease`, proving `active_leases <= 1` and double-acquisition fails `PipelineError.CaseAlreadyLeased`.
- **Fail-First Mutation Gate:** All 4 `verify.breaks` mutants (`MutantUnsignedRelease`, `MutantDoubleAssign`, `MutantMutateAfterSign`, `MutantIllegalFailRecovery`) are caught (`verify.assert_all_break`).

### 4.1a Persistence & Identity Enforcement (added 2026-12-29)
The pure-function proof above does not cover persistence or identity. These are enforced separately:
- **Signer identity (P-1):** `POST /v1/cases/{id}/review` and `/release` require a `ClinicianSigner` token (`TokenRole`). The `ClinicianId` comes from the token record, and the `SignatureId` is minted server-side. Request bodies cannot name a clinician. `ServiceIntake` tokens (the default for `ORVEXA_API_TOKEN` unless `ORVEXA_TOKEN_ROLE=clinician_signer` and `ORVEXA_CLINICIAN_ID` are set) receive `403 signer_role_required`.
- **Optimistic concurrency (P-7):** `CaseLifecycle.version` plus store compare-and-set. Stale or concurrent writes fail `StoreError.StaleVersion` (`409 stale_version`). Review requests must echo `expected_version`.
- **Immutability at the store and DB layer (P-2):** `guard_lifecycle_write` refuses any write to Signed/Released except `Signed -> Released` with an identical payload. Migration `002_version_immutability.sql` adds `BEFORE UPDATE` triggers.
- **Audit atomicity (P-3):** each step stages its write, appends the audit record, then commits. A failed audit append rolls the write back. Failure-path audit errors surface as `AuditFailure` and are never swallowed.

### 4.2 Mandatory Output & UX Safeguards
1. **Decision Support Only:** Every synthesized assessment carries `for_clinician_review: true` and `ReviewNotice.ForClinicianReviewDecisionSupportOnly` (`"FOR CLINICIAN REVIEW — DECISION SUPPORT ONLY"`), displayed prominently on `orvexa.ui_shared` (`Queue`, `Review`, `SignOff`) and API DTOs.
2. **Mandatory Confidence Band Degradation:** Partial failure of external sources (`PubMed`, `openFDA`, `RxNorm`) omits the failed source bit from `SourceMask` and degrades `ConfidenceBand` via `ConfidenceBand.degrade_for_sources`; missing `ModelEndpoint` yields `ConfidenceBand.Insufficient`.
3. **No Fabricated Citations:** Empty citations fail `KnowledgeError.InsufficientEvidence` / `DomainError.MissingCitations`; citations are never invented.
4. **Non-Anthropomorphic Agent Naming:** Specialist agents are strictly `Internal Medicine agent`, `Cardiology agent`, `Neurology agent`, `Paediatrics agent`, and `Emergency Medicine agent`.

---

## 5. Pre-Alpha Risk Register

Blood `0.0.26` is a pre-alpha systems language. The following register tracks known toolchain risks, their impact on Orvexa, and implemented mitigations.

| ID | Risk | Severity | Technical Cause | Mitigation & Verification Gate |
|---|---|---|---|---|
| **R-01** | **Unaudited Cryptography & TLS** (`std.crypto`, `std.hash.Blake3`, `pkg/tls`, `pkg/tls.io`, `pkg/http.tls`, `pkg/tls.openssl`) | **Critical** | Blood `0.0.26` marks all crypto and TLS packages as unaudited pre-alpha code, not for production. | 1. **Zero TLS in Blood:** `validate_loopback_bind` refuses any non-`127.0.0.1` bind; Caddy/nginx terminates TLS 1.2/1.3 (`PROXY.md`).<br>2. **Audit hash chain scope:** `std.hash.Blake3` in `audit/` is documented strictly as **tamper-evidence** against accidental/casual modification — not FIPS-validated cryptography.<br>3. **At-rest PHI:** `cases.*_enc` / `assessments.summary_enc` require external KMS/DB envelope encryption in production. |
| **R-02** | **Incomplete Blood Ownership Checker** | **High** | Blood `0.0.26` ownership analysis still accepts some unsafe aliasing/lifetime patterns; `blood check` is necessary but not sufficient. | 1. **Zero `std.Unsafe` / `unsafe`** across all 14 packages.<br>2. **Property tests (`verify.property`)** on domain boundaries, cross-tenant storage, audit tamper detection, and HTTP/JSON codecs.<br>3. **`linear` handles** (`DbTx`, `AuditTicket`, `AgentLease`) force compile-time consumption on all paths (`linear_not_consumed`). |
| **R-03** | **No 1.0 Language / Stdlib Stability** | **High** | Pre-1.0 Blood changes syntax, stdlib signatures, and `pkg/` APIs between releases. | 1. Pin `toolchain: "0.0.26"` in `workspace.blood` and lock all 28 cached deps in `package.lock`.<br>2. Record compiler commit, LLVM `23.1.7`, and OS in `VERSIONS.md`.<br>3. Never run `blood update` mid-build; run cold-cache verification sweeps (`--db $coldDb`). |
| **R-04** | **HashDoS on Unseeded Collections** | **Medium** | `std.Map`, `std.Set`, and `std.OrderedMap` in Blood `0.0.26` are unseeded. | Enforce `1 MiB` request body caps (`API_MAX_BODY_BYTES`) and per-IP/per-tenant rate limits at Caddy/nginx (`PROXY.md`), and use `std.SecureMap` where untrusted HTTP keys are indexed at scale. |
| **R-05** | **Silent Audit Drop on Error Paths** | **High** | `?` early returns could skip recording intake, review, or failure events. | `AuditTicket` (`audit/audit.blood`) is `linear`; every pipeline step consumes it via `record_ok` or `record_failure`, verified by failure-injection property tests (`audit/audit_tests.blood`). |
| **R-06** | **External Knowledge / Model Faults** | **High** | Upstream PubMed/openFDA/RxNorm/model endpoints may fail, time out, or return malformed payloads. | Wrap calls behind `HttpCall` + `pkg/schedule` exponential backoff + jitter + `max_elapsed`, degrade `ConfidenceBand` on partial failure, never fabricate citations, wrap outputs in `PhiText`, and enforce the `InReview -> Signed -> Released` airlock. |
| **R-07** | **WASM / Desktop Parity Drift & `pkg/ui` Shortcut Bug** | **Medium** | Physician desktop (`app/`) and web (`wasm32-unknown`) could diverge, or `pkg/ui/routing/authority.blood` fails to mount container-scoped `v.key(...)` shortcuts after Frame 1. | Share a single `orvexa.ui_shared` + `orvexa.domain` (`caps: []`) core across native and WASM, and declare window-level `v.key(...)` shortcuts at `depth == 0` (`ui_shared/workstation.blood:596-621`) without patching compiler cache or using `std.Unsafe`. |
| **R-08** | **Offline Cache Missing Optional Packages** | **Low** | `log`, `config`, `bsqlite`, and `ui.web` were absent from the offline `v0.0.26` cache. | Substituted `std.Log`, `std.sys.Env` + `std.json` + `std.Redacted`, `sql.pg` + `Store.Memory`, and `orvexa.web` JSON `FrameBuffers` + HTML5 `<canvas>` bridge (`DECISIONS.md` D-003, D-008). |
