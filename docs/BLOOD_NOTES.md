# Blood `0.0.26` Field Notes (`BLOOD_NOTES.md`)

This document maps each of Blood's four distinctive language features to exact `file:line` locations in Orvexa, followed by every place pre-alpha Blood `0.0.26` pushed back and the engineering workaround used.

---

## 1. Typed Effects (`needs` / `fails` / `provide` & Offline Test Layers)

Every effectful boundary in Orvexa declares its dependencies in `needs { ... }` and error set in `fails { ... }`, while `domain/` and `ui_shared/` enforce `caps: []` with zero `needs`.

- **Pure domain boundary (zero `needs`):**
  - `domain/state.blood:123-127` (`CaseLifecycle.transition` declares `fails { DomainError }` with zero `needs`)
  - `domain/refined.blood:51-79` (`RetryCount.next`, `SourceMask.*` pure operations)
- **Effect services and live/fake layers (`orvexa.effects`):**
  - `effects/effects.blood:17-65` (`Clock`, `Clock.Live`, `Clock.Fixed`, `Clock.Fake` + `ClockFakeCtrl`)
  - `effects/effects.blood:68-111` (`Rand`, `Rand.Live`, `Rand.Fake`)
  - `effects/effects.blood:114-150` (`Env`, `Env.Live`, `Env.Fake`)
  - `effects/effects.blood:163-239` (`Log`, `Log.Live`, `Log.Fake` + `LogFakeCtrl`)
  - `effects/effects.blood:243-340` (`run_stub_case_pipeline` wiring all 7 services: `Db`, `Clock`, `HttpCall`, `Env`, `Log`, `Rand`, `AuditSink`)
- **Offline `http.Client.Stub` + `http.Call.FromClient` + `HttpCall.Live` bridge:**
  - `effects/effects_tests.blood:49-95` (zero-network end-to-end test using `Clock.Fake`, `Rand.Fake`, `Env.Fake`, `Log.Fake`, `HttpCall.Fake`, `Db.Fake`, `AuditSink.Fake`, plus `http.Client.Stub` -> `HttpCall.Live`)
  - `knowledge/knowledge.blood:267-301` (`post_json_with_retry_http_call` declaring `needs { orvexa.effects.HttpCall, std.sys.Clock } fails { KnowledgeError }`)
  - `pipeline/pipeline.blood:430-447` (`retrieve_synthesize_to_review` declaring explicit `Store`, `AuditStore`, `Clock`, `AuditSink`, `Log`, `HttpCall`, `std.sys.Clock`)
  - `pipeline/pipeline_tests.blood:503-513` (swapping the full pipeline offline with `Store.Memory`, `AuditStore.Memory`, `http.Client.Stub`, `Clock.Fixed`, `Log.Fake`, `AuditSink.Fake`)
- **Offline HTTP API & OTel test layers:**
  - `api/api_tests.blood:38-93` (`TestStdLog` implementing `std.Log` + `TestStdLogCtrl` in memory) and `api/api_tests.blood:650-661` (`http.call_req` over `OrvexaApiApp`)
  - `obs/obs_tests.blood:125-156` (full 7-stage traced pipeline offline with `OrvexaTracer.seeded` + `MemoryExporter`)

---

## 2. Ownership Without Lifetimes & `linear` Handles

Orvexa relies on single-owner moves (`move x`), scoped borrows (`view T from { x }`), and `linear struct` handles that turn resource or audit leaks on error paths into compile-time errors (`linear_not_consumed`).

- **Linear database transactions (`DbTx`):**
  - `store/tx.blood:8-11` (`pub linear struct DbTx`)
  - `store/tx.blood:62-83` (`begin_tx`, `DbTx.commit(move tx)`, `DbTx.rollback(move tx)`, `DbTx.rollback_quiet(move tx)`)
  - `store/tx.blood:160-178` & `pipeline/pipeline.blood:234-252` (consuming `tx` via `DbTx.rollback_quiet(move tx)` inside `catch` blocks on `?` failure)
- **Linear audit-step tickets (`AuditTicket`):**
  - `audit/audit.blood:39-44` (`pub linear struct AuditTicket`)
  - `pipeline/pipeline.blood:194-213` (`record_ticket_ok` and `record_ticket_failure_best_effort` consuming `move ticket`)
  - `pipeline/pipeline.blood:299-316` & `audit/audit_tests.blood:42-57` (both normal and error branches consume `ticket`)
- **Linear specialist-agent leases (`AgentLease`):**
  - `pipeline/pipeline.blood:34-39` (`pub linear struct AgentLease`)
  - `pipeline/pipeline.blood:89-127` (`acquire_agent_lease` and `AgentLease.release(move lease, book)`)
  - `pipeline/pipeline.blood:373-403` & `pipeline/pipeline.blood:458-566` (every failure path releases the `AgentLease` before failing)
- **Atomic RC sharing & linear fiber tasks:**
  - `pipeline/pipeline.blood:58-85` (`LeaseBook` wrapping `std.sync.Shared<std.sync.Mutex<...>>` with explicit `.share()` / `.close(move book)`)
  - `pipeline/pipeline.blood:1007-1035` (`scope { ... }` spawning `Vec.new_linear<Task<...>>`, `fork { ... }`, and `Vec.drain_with` joining every linear `Task`)
- **Lifetime-free scoped `view` borrows:**
  - `domain/ids.blood:121-123` (`Icd10Code.as_str(c: Icd10Code) -> view str from { c }`)
  - `domain/ids.blood:229-231` (`PhiText.expose_view(p: PhiText) -> view str from { p }`)
  - `ui_shared/workstation.blood:469-478` (borrowing `c.citations.get_view(j)` and `PhiText.expose_view` without cloning collections)

---

## 3. Refinement & Nominal Types

Plain primitives (`u8`, `i32`, `u64`, `str`) are excluded from public `domain/` signatures; clinical bounds, opaque IDs, and PHI containment are encoded in the type system.

- **Refinement types (`type X = <base> where <condition>`):**
  - `domain/refined.blood:4-40` (all 13 clinical/operational bounds: `RetryCount` `<= 5`, `SourceMask` `<= 15`, `NonZeroId` `>= 1`, `AgeMonths` `<= 1500`, `HeartRateBpm` `20..=300`, `SystolicMmHg` `40..=320`, `DiastolicMmHg` `20..=220`, `SpO2Pct` `40..=100`, `RespRateBpm` `4..=80`, `TempTenthsC` `250..=450`, `DosageMg` `1..=100_000`, `PageSize` `1..=200`, `EpochNs` `>= 1`)
  - `api/types.blood:13-16` (`ApiPageSize` `1..=100` and `ApiPageNumber` `1..=10_000` enforced at `GET /v1/cases`)
- **Nominal domain identifiers and medical codes:**
  - `domain/ids.blood:5-71` (`TenantId`, `ClinicianId`, `CaseId`, `PatientOpaqueId`, `SignatureId`)
  - `domain/ids.blood:91-202` (`Icd10Code`, `SnomedCode`, `ExternalRefId`, `HashDigest` with `priv` inner `str` + `.check(...)` constructors)
- **PHI containment via missing `std.Show` + `std.Redacted<str>`:**
  - `domain/ids.blood:208-231` (`PhiText` derives `Eq` only — intentionally no `std.Show` or `std.Json`, preventing `"$phi"` interpolation)
  - `domain/ids.blood:214-226` (`PhiText.from_redacted` / `PhiText.to_redacted` over `std.Redacted<str>`)
  - `domain/domain_tests.blood:135-147` (verifying `PhiText.to_redacted()` never leaks PHI under `"$redacted"`)
- **Sealed multi-tenant query boundary (`priv` struct fields):**
  - `store/scope.blood:23-83` (`TenantScope` and `ScopedQuery` with `priv` fields sealed to `orvexa.store`)
  - `store/scope.blood:154-207` (every `SELECT`/`INSERT`/`UPDATE` query requires `TenantScope` and cross-checks `tenant_id`)

---

## 4. Verification (`pkg/verify`, Property Shrinking, & Deterministic Concurrency)

- **Exhaustive state-machine model checking (`Spec.explore` — 185 states, 278 edges):**
  - `verify/model.blood:4-26` (`@derive(..., verify.Statechart) enum ModelPhase`)
  - `verify/model.blood:110-210` (`OrvexaState`, `OrvexaAct`, `OrvexaModel` implementing `verify.Model<OrvexaState, OrvexaAct>`)
  - `verify/verify_tests.blood:3-56` (asserting `found.space.is_exhausted()`, `185` states, `278` edges, and verifying all 4 safety invariants across every reachable state)
- **Conformance testing (`Spec.conform`) & real bug caught:**
  - `verify/sut.blood:5-120` (`DomainLifecycleSut` implementing `verify.Sut<OrvexaState, OrvexaAct>` over `orvexa.domain.CaseLifecycle.transition`)
  - `verify/verify_tests.blood:106-112` (`sp.conform(space, mut sut, .{ name: "orvexa_conform" })`)
  - `domain/state.blood:136-144` (the fix from commit `76caaaa` rejecting `from is .Signed && (assessment.is_some() || signature.is_some())` with `ImmutableAfterSign`, caught when `Spec.conform` flagged `release_with_edited_content`)
- **Fail-first mutation gates (`verify.breaks`):**
  - `verify/model.blood:151-157` (4 mutants: `MutantUnsignedRelease`, `MutantDoubleAssign`, `MutantMutateAfterSign`, `MutantIllegalFailRecovery`)
  - `verify/verify_tests.blood:58-104` (`verify.breaks(...).assert_caught()` + `verify.assert_all_break(...)`)
- **Exhaustive trace replay against `LeaseBook` / `AgentLease`:**
  - `verify/verify_tests.blood:121-200` (replaying all 185 reachable model traces against `orvexa.pipeline.acquire_agent_lease` / `AgentLease.release`)
- **Property tests with `std.Tape` shrinking (`verify.property`):**
  - `domain/domain_tests.blood:78-103` (250 trials over all 13 integer refinement types)
  - `store/store_tests.blood:58-124` (120 trials generating `(TenantA, TenantB)` pairs to verify zero cross-tenant leaks)
  - `audit/audit_tests.blood:60-120` (80 trials generating random 1..18-step pipelines with injected step failures verifying unbroken BLAKE3 chains)
- **Deterministic VM concurrency (`std.tasks.Tasks.Deterministic`):**
  - `pipeline/pipeline_tests.blood:389-451` (reproducible multi-case fiber interleaving and duplicate-case `CaseAlreadyLeased` race test under `--engine vm`)

---

## 5. Where Pre-Alpha Blood `0.0.26` Fought Back (and Workarounds)

1. **Offline package cache omitted `log`, `config`, `bsqlite` (`sql.sqlite`), and `ui.web` (`DECISIONS.md` D-003):**
   - *Pushback:* Outbound network is unavailable in this environment, and those 4 packages were not in the 28-package `v0.0.26` cache.
   - *Workaround:* Used built-in `std.Log`, `std.sys.Env` + `std.json` + `std.Redacted`, `sql.pg` + `Store.Memory` fake layer, and built a zero-import `wasm32-unknown --emit cdylib` bridge in `web/web.blood:182-282` (`std.hot` handles + `ui.Scene` + `ui.Window.headless` + JSON `FrameBuffers` painted onto HTML5 `<canvas>`).
2. **Workspace `Grant` vs member `Dep` exclusivity (`DECISIONS.md` D-002):**
   - *Pushback:* `blood pkg lock` rejects a package appearing in both a member `Dep` edge and a root `Grant`.
   - *Workaround:* Kept direct packages (`http`, `otel`, `pg`, `sql`, `schedule`, `ui`, `terminal`) on explicit member `Dep` edges, and placed transitive-only `Grant`s (`http -> tls`, `http -> tls.io`) in `workspace.blood:19-22`.
3. **`pkg/ui` scoped-shortcut pruning bug (`DECISIONS.md` D-008):**
   - *Pushback:* On Frame 1+ when `m.shortcuts.len() > 0`, `pkg/ui/routing/authority.blood` clears `m.ids` and refills it with shortcut IDs before `sync_keys` looks up `k.scope`, causing container-scoped `v.key(...)` shortcuts (`depth > 0`) to stop mounting after screen transitions.
   - *Workaround:* Instead of `std.Unsafe` or editing cached compiler packages, declared all screen shortcuts at `depth == 0` (`k.scope == ui.Id.none()`) in `ui_shared/workstation.blood:596-621`.
4. **Linear types inside `match (try ...)` & `read` parameters (`obs/obs.blood`, `obs/bench.blood`):**
   - *Pushback:* `match (try expr_returning_linear)` triggers `linear_copy`, and passing a `read` parameter into an owned struct triggers `moved_read_param` or `view_escapes`.
   - *Workaround:* Replaced `match (try ...)` with `try { ...? } catch { err => ... }` (`obs/obs.blood:398-410`), used explicit `move` or `.clone()`, and avoided moving out of borrowed `Option` patterns without `.clone()`.
5. **Type inference on `.None` and tuple vs struct enum variants:**
   - *Pushback:* `match x { .Some(v) => check(v), .None => .None }` fails `unsupported_type` when no expected type is annotated, and `otel.SpanStatus.Error` is a tuple variant `Error(str)` rather than a struct variant `Error { message: str }`.
   - *Workaround:* Added explicit `let x: Option<T> = ...` annotations and verified all `pkg/otel` signatures via `blood map --sig 'otel.*'` before writing `obs/`.
6. **`blood bench` rejects `needs`, `fails`, `requires`, and type parameters (`guide/perf.md`):**
   - *Pushback:* Any `pub fn bench_*` with `needs` exits 1 (`unsupported_service_needs`) before running any benchmark.
   - *Workaround:* Kept `obs/bench.blood` strictly pure (zero `needs`, handling `try/catch` internally), measuring real domain intake/refinement checks, full 8-state lifecycle transitions, `std.json` roundtrips, and 4-source evidence decoding + `ConfidenceBand.degrade_for_sources`.
7. **Pre-alpha `std.crypto`, `pkg/tls`, and unseeded `Map`/`Set`:**
   - *Pushback:* Blood `0.0.26` explicitly warns that crypto/TLS are unaudited and `std.Map`/`std.Set` are unseeded.
   - *Workaround:* Enforced loopback-only `127.0.0.1:8080` binding (`api/types.blood:36-52`), mandatory Caddy/nginx TLS termination with 1 MiB body limits and rate limits (`PROXY.md`), and scoped BLAKE3 strictly to non-FIPS audit tamper-evidence (`audit/audit.blood:17-20`).
