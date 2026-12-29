# Orvexa — Session Handoff (`HANDOFF.md`)

**Date:** 2026-12-29  
**Workspace:** `C:\Users\PCD\hello\calculator\orvexa`  
**Toolchain:** `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)` + LLVM `23.1.7` (Windows 11 Pro `x86_64`)

---

## 1. Accomplished (Phases 0–10 Complete)

All 14 Blood workspace packages and all Section 5 deliverables are implemented, verified on a cold-cache `--db` store, and ready for Gate 10 review:

- **Phase 0–1 (`workspace.blood`, `docs/VERSIONS.md`, `docs/CONVENTIONS.md`, `docs/DECISIONS.md`):** Pinned Blood `0.0.26`, locked 28 offline `v0.0.26` packages (`package.lock`), isolated capabilities (`caps: []` on `domain/` and `ui_shared/`).
- **Phase 2 (`domain/`):** 13 refined integer bounds, nominal IDs (`TenantId`, `CaseId`, `PatientOpaqueId`, `ClinicianId`, `SignatureId`), medical codes (`Icd10Code`, `SnomedCode`), non-`Show` `PhiText`, `AssessmentState`, `LEGAL_TRANSITIONS`, and `CaseLifecycle.transition`.
- **Phase 3 (`effects/`):** Typed effects (`Db`, `Clock`, `HttpCall`, `Env`, `Log`, `Rand`, `AuditSink`) with live + deterministic fake layers.
- **Phase 4 (`store/`):** Postgres DDL (`store/migrations/001_initial.sql`), sealed `TenantScope` / `ScopedQuery`, `linear struct DbTx`, `Store.Pg`, `Store.Memory`, and cross-tenant property tests (`verify.property`).
- **Phase 5 (`audit/`):** Append-only BLAKE3 hash-chained audit log (`AuditStore.Pg` / `AuditStore.Memory`) with `linear struct AuditTicket` and failure-injection property tests.
- **Phase 6 (`knowledge/`, `agents/`, `pipeline/`):** PubMed/openFDA/RxNorm/model adapters behind `HttpCall` + `pkg/schedule` retries/backoff/jitter, 5 specialty-named agents (`<Specialty> agent`), `LeaseBook` + `linear struct AgentLease`, `ReviewNotice`, and `std.tasks.Tasks.Deterministic` VM concurrency tests (`@tag("vm")`).
- **Phase 7 (`verify/`):** `pkg/verify` 185-state / 278-edge exhaustive `Spec.explore` proof (`PROVED`), `Spec.conform` over real `CaseLifecycle.transition` (which caught the real `Signed -> Released` payload overwrite bug fixed in `76caaaa`), 4/4 `verify.breaks` mutants caught, 185-trace `LeaseBook` replay, and Mermaid `verify/STATECHART.md`.
- **Phase 8 (`api/`, `docs/PROXY.md`):** Loopback-only (`127.0.0.1:8080`) `pkg/http` JSON API, bearer auth -> `TenantScope`, `Idempotency-Key` BLAKE3 fingerprinting, `ApiPageSize` (`1..=100`), mandatory Caddy/nginx TLS termination (`docs/PROXY.md`), and 11-route `"CANARY_"` PHI grep-assertion tests.
- **Phase 9 (`ui_shared/`, `app/`, `web/`, `tui/`):** Shared 3-screen `pkg/ui` Physician Workstation (`Queue` -> `Review` -> `SignOff`) compiled to native desktop (`dist/orvexa-app.exe`), `wasm32-unknown --emit cdylib` (`web/dist/orvexa_web.wasm`, zero imports) + HTML5 `<canvas>`, `wasm32-wasip1` (`web/dist/orvexa_wasi.wasm`), and Admin TUI (`dist/orvexa-tui.exe`).
- **Phase 10 (`obs/`, `docs/BENCH.md`, `docs/THREAT_MODEL.md`, `README.md`, `docs/BLOOD_NOTES.md`):**
  - `obs/obs.blood` & `obs/obs_tests.blood`: PHI-free OpenTelemetry (`pkg/otel`) tracing across all 7 stages (`intake`, `router`, `specialist_agent`, `knowledge_retrieval`, `synthesis`, `clinician_review`, `release_airlock`), W3C `traceparent`/`tracestate`, `BatchProcessor`, `MemoryExporter`, OTLP JSON & Proto encoding, and `"CANARY_"` grep assertions across normal, degraded, and failed runs.
  - `obs/bench.blood` & `docs/BENCH.md`: 4 pure `-O3` hot-path benchmarks (`bench_case_intake` 10.33 ns, `bench_state_transitions` 268.5 ns, `bench_json_roundtrip` 2155.8 ns / 311.7 MB/s, `bench_retrieval_fanout` 1344.2 ns).
  - Integrated `docs/THREAT_MODEL.md` (and removed temporary `orvexa_specs/`), updated `docs/DECISIONS.md` (`D-009`), wrote `README.md` and `docs/BLOOD_NOTES.md` with verified `file:line` citations.

---

## 2. Key Decisions & Why

See `docs/DECISIONS.md` (`D-001` through `D-009`):
- **D-002/D-003:** 14-member workspace for capability/target separation; offline substitutions for 4 uncached packages (`std.Log`, `std.sys.Env`+`std.json`+`std.Redacted`, `sql.pg`+`Store.Memory`, `orvexa.web` JSON `FrameBuffers` bridge).
- **D-006:** Fixed `Signed -> Released` immutability bypass caught by `Spec.conform` (`76caaaa`).
- **D-008:** Declared `pkg/ui` shortcuts at `depth == 0` to bypass `pkg/ui/routing/authority.blood` container-shortcut pruning bug without `std.Unsafe`.
- **D-009:** Tagged `Tasks.Deterministic` concurrency test `@tag("vm")` (`pipeline/pipeline_tests.blood:375`) so `blood test --release --all-reaching --skip-tag vm` executes all 46 native `-O3` tests cleanly while `blood test --all-reaching` (dev) and `--engine vm` execute the VM fiber test.

---

## 3. Current Verification State (Cold-Cache `--db` Sweep)

All 12 checks passed sequentially on a fresh temporary `--db` store:
1. `blood check`: `ok: check`
2. `blood lint`: `ok: 0 lint findings`
3. `blood test --all-reaching`: `47/47 passed` (`0 failed, 0 skipped, 0 refused`)
4. `blood test --release --all-reaching --skip-tag vm`: `46/46 passed` (`0 failed, 0 skipped, 0 refused`)
5. `blood test pipeline -k "concurrency" --engine vm`: `1/1 passed`
6. `blood test verify`: `5/5 passed`
7. `blood bench`: 4/4 benchmarks passed (`-O3`)
8. `blood build --release api -o dist\orvexa-api.exe`: `2,432,000` B
9. `blood build --release app -o dist\orvexa-app.exe`: `1,507,840` B
10. `blood build --release tui -o dist\orvexa-tui.exe`: `960,000` B
11. `blood build web --target wasm32-unknown --emit cdylib --opt z -o web\dist\orvexa_web.wasm`: `638,986` B
12. `blood build web --target wasm32-wasip1 --opt z -o web\dist\orvexa_wasi.wasm`: `29,913` B

---

## 4. Known Stubs, Pre-Alpha Caveats, & Concrete Next Steps

- **External backends in live deployment:** Connect `Store.Pg` + `AuditStore.Pg` (`sql.pg.Pooled`) to a live PostgreSQL instance running `store/migrations/001_initial.sql`, set `ORVEXA_API_TOKEN` / `ORVEXA_TENANT_ID` and knowledge/model endpoint URLs, and deploy behind Caddy/nginx (`docs/PROXY.md`).
- **KMS / Envelope Encryption:** Add an external KMS/encryption wrapper around `cases.*_enc` / `assessments.summary_enc` `BYTEA` payloads before persistence (`std.crypto` in Blood `0.0.26` is unaudited).
- **WASM / Live API wiring:** Wire `orvexa.web` / `orvexa.app` state refresh to live `orvexa.api` endpoints (currently initialized from `sample_workstation_state()` for standalone/offline review).
- **Live OTLP Export:** Wire `OrvexaTracer` batch flushing into `otel.http` / `otel.grpc` to forward PHI-free spans from `dist/orvexa-api.exe` to a collector.

---

## 5. Session 2026-12-29 (b): Blueprint + safety patches P-1 / P-2 / P-3 / P-7

**Done**
- `docs/DESIGN_BLUEPRINT.md` (`75af3bd`): full trust/UX/formal blueprint, red-teamed against the real code. It found 5 defects outside the `pkg/verify` proof boundary and indexes 18 patches (P-1…P-18).
- `7d696a2`: P-7 version CAS (Memory + Pg SQL), P-2 store guard + migration 002 triggers, P-3 audit-before-commit with no swallowed audit errors.
- `65280e3`: P-1. `TokenRole` + signer-bound tokens; review/release require `ClinicianSigner`; server-minted `SignatureId`; `CaseReviewRequest { action, expected_version, edited_summary? }`; `version` on case DTOs.

**Verification (this session)**
- `blood check` ok · `blood lint` 0 findings · `blood test --all-reaching` 51/51 · `blood test --release --all-reaching --skip-tag vm` 50/50.
- Live `dist/orvexa-api.exe` (rebuilt, 2,442,240 B): a service token with a forged `clinician_id` → `403 signer_role_required` on review and release; reads → 200.
- Load: `/v1/cases` at concurrency 32 → 9,930 req/s, p99 7.09 ms, about 6 MB of memory (unchanged).

**Breaking API change:** review bodies no longer accept `clinician_id` / `signature_id` and must send `expected_version`. Env tokens default to `service_intake`. To sign, set `ORVEXA_TOKEN_ROLE=clinician_signer` and `ORVEXA_CLINICIAN_ID=<id>`.

**Open / next**
1. P-11 + P-17: `web/index.html` inline `<style>` is blocked by the production CSP. Move it to `style.css` and add a headless-Chrome CSP test.
2. P-1 full form: OIDC sidecar + edge-header principal + step-up `auth_time`.
3. `Store.Pg` decode never loads assessment/signature (pre-existing). Fix it and run P-2/P-7 against a live Postgres in Docker.
4. P-4 idempotency on review/release; P-5 rate-limit keying; P-8 retrieval receipts.
5. **Git:** `origin` = `Orfa1i/orvexa`, whose `main` has an unrelated 4-commit history. Nothing has been pushed. The user must decide: a new branch, or replacing `main`.
6. **New defect (live run, 2026-12-29):** `case_id` / `signature_id` are random u64 values above 2^53 and are serialized as JSON numbers. JavaScript `JSON.parse` rounds them, so browser clients (including `web/app.js`) address the wrong case (404). Fix: serialize IDs as JSON strings, or cap generated IDs at 2^53. Live end-to-end demo script with stub upstreams: see this session's scratchpad (`stubs.mjs`, `demo.sh`). Not committed.

## 6. Session 2026-12-29 (c): Physician Workstation UI/UX redesign (`ui_shared/workstation.blood`)

Applied docs/DESIGN_BLUEPRINT.md §C to the shared `pkg/ui` workstation (desktop + wasm + same state machine):
- **Tokens:** `Pal` light/dark palettes (AAA state pairs, no green anywhere). Released = teal "locked", selection/focus = neutral blue, never red. Toggle `t` / app-bar button (`WorkstationState.light_theme`, `WorkstationMsg.ToggleTheme`).
- **Shell:** app bar (brand, Queue→Review→Sign-off stepper, tenant chip, clinician·signer chip), keycap footer hints, status line.
- **Queue:** columns CASE / SPECIALIST AGENT (rectangular chip, never avatar) / STATE pill (dot + label) / CONFIDENCE (4-rung ladder + label) / SOURCES (P F R M strip; missing = hollow ring + red letter, never omitted). Selected-case preview pane with per-source status and vitals tiles. No complaint/notes text in queue.
- **Review:** sticky decision-support banner (pre-signature only), vitals tiles with HIGH/LOW, "Model text · unverified" pill, numbered citations, explicit "X did not respond" rows. Locked records get a teal "SIGNED RECORD · READ ONLY" banner instead.
- **Sign-off:** "What you are signing" summary, degraded-evidence warning (lists failed sources), attestation card, airlock progress, teal locked confirmation.
- **Bugs fixed while walking the flow:** released sign-off Esc said "Return to Queue" but went to Review; locked records still bound Enter/e/r and opened the amendment editor (now guarded in `apply_msg` too); **adult HR/BP/RR ranges were flagging paediatric patients** — now adult-only (`is_adult`, >= 216 months), SpO2/temperature flags stay universal, peds caption shown.
- Window default 1280x820. Amendment field path centralised in `amend_field_id()` (layout moved it under `panes/left`).
- Verified: `blood check` ok, `blood lint` 0, `blood test --all-reaching` 53/53, `--release --skip-tag vm` 52/52; rebuilt `dist/orvexa-app.exe` + `web/dist/orvexa_web.wasm`; screenshots of every screen in both themes, including the release flow and the locked review.
- Not done: the web canvas painter (`web/app.js`) was not re-screenshotted in a browser; the inline `<style>` CSP issue in `web/index.html` is still open; and there is no motion/transition tokens pass yet.

## 7. Session 2026-12-29 (d): "Glass teal" look matched to user reference mock

- User supplied a reference mock (Gemini-generated, Windows Aero-style). Re-skinned `ui_shared/workstation.blood` to match it with native `pkg/ui` features: `ui.Style.gradient` (`ui.Gradient { from, to, vertical }`) and translucent `ui.Color.from_rgb(rgb, alpha)` panels over a vertical canvas gradient.
- Added a **working menu bar** (File / Edit / View / Tools / Help). `WorkstationState.menu_open`, messages `ToggleMenu`, `CloseMenu`, `ShowAbout`, `Quit` (`cmds.quit()` in `on` / `on_runner`). Any other message closes the menu. Esc closes it. Clicking outside closes it. Edit and Tools entries are dimmed and inert where they don't apply.
- Added a segmented stepper with › separators, glass header chips, a table header with column dividers aligned to the row gutters (`head_gutter`), a glowing selected row, orange flagged vital tiles with a `! HIGH` / `! LOW` badge, an info note, and a full-width footer bar.
- **Deviation from the blueprint, at the user's request:** High-confidence bars are now green, as in the mock. Every other blueprint rule still holds: released records are teal/locked; every state has a label as well as a colour; agents are chips.
- Default window is now 1500×960 (the screen is 1920×1032). `amend_field_id()` path is now `root/main/body/panes/left/amend_box/amend_field`.
- Not reproduced: the mock's curved aurora light streaks (`pkg/ui` has no path/rotation drawing in the API used here), the shield-shaped logo, and the icons in the chips.
- Verified: check ok, lint 0, 54/54 debug, 53/53 release. Screenshots of Queue, Review and Sign-off, plus a real mouse click on View → Light theme (the theme toggled and the menu closed).


## 8. Vista Aero Glass pass (2026-12-29)

- **Background:** the user's AI-generated aurora (`app/assets/vista-aurora.jpg`, 1920x1274) is converted to raw RGBA by `python app/assets/make_rgba.py` → `dist/assets/vista-aurora.rgba` (gitignored, about 9.8 MB). `app/app.blood` now opens the window itself (`ui.Window.open` + `run_with`), loads the RGBA from `<exe dir>/assets/` or `dist/assets/` and uploads it with `upload_image`. `draw()` cover-fits it behind every layer. If the file is missing, the UI falls back to the gradient canvas (this is also what the wasm build uses).
- **New primitives** in `ui_shared/workstation.blood`: `gloss` (50% split reflection), `bounce`, `bevel`, `Aero` + `aero()` (glossy control body), `stxt` (1px drop-shadow text), `panel()` (dark outer hairline + 28/8/.45 shadow + lit glass sheet), `orb`, `info_orb`, and the presets `aqua`, `smoke`, `crimson` and `tinted`.
- **Restyled:** pearl menu bar, shield logo, aqua stepper, beveled chips, Aqua/smoked/crimson buttons with recessed keycaps, ListView header with dividers, selected row (`#6BE5FF` rim + halo + gloss), LED confidence, 3D source orbs, copper `▲ HIGH` vital tiles, amber glass safety banner, blue (i) info orb, footer with a top highlight, glass attestation checkbox.
- **Layout change:** `amend_field_id()` now goes through the extra `glass` level (`...amend_box.glass.amend_field`).
- **Light theme:** chrome text (app bar, stepper, footer, screen titles) uses the fixed `Pal.chrome_text`/`chrome_muted`, because it always sits on the dark aurora or dark chrome.
- **Not possible in pkg/ui on Windows (stated, not faked):**
  - per-panel backdrop blur: the shell disables `UI_CAP_QUAD_FROST`;
  - coloured outer glow: shadows are black only, so the selected-row glow is a translucent halo ring instead;
  - restyling the native Win32 title bar;
  - real CSS text-shadow: faked with a stacked offset copy.

## 9. Repository polish for GitHub release (2026-12-29, not yet committed/pushed — awaiting user review)

- **Docs moved.** The 8 root design docs moved to `docs/` with `git mv`: BENCH, BLOOD_NOTES, CONVENTIONS, DECISIONS, DESIGN_BLUEPRINT, PROXY, THREAT_MODEL, VERSIONS. References in README, HANDOFF and the comments in `api/types.blood` and `ui_shared/workstation.blood` were updated. New `docs/00-INDEX.md`.
- **Screenshots.** `docs/assets/screenshots/01..09-*.png` are native captures (1502x992, DWM frame bounds) of: queue, review, amendment, sign-off, released, queue after release, degraded paediatric review, View menu, light theme.
- **Benchmarks.** `scripts/bench.py` (stdlib only) runs `blood bench obs --format=json`, measures artifact sizes, and writes `docs/assets/benchmarks/{results.json,hot-paths.svg,artifact-sizes.svg}`. `--charts` re-renders from the saved JSON.
- **README rewritten.** Covers: why Blood, a feature→file table, DX notes, gallery, benchmarks, architecture, quick start, disclaimer. All 75 relative links and anchors were checked by script.
- **`.gitignore`** now also excludes `*.rgba`, `__pycache__/`, `node_modules/`, `target/` and `.env*`.
- **Findings:**
  - `blood fmt` does not exist in 0.0.26, so earlier "fmt" runs were no-ops.
  - The footer status text can go stale after selecting a case with arrow keys: it says "Reviewing Case #1003" while #1001 is selected. Not fixed.
  - A third-party "FPS N/A | GPU" overlay appears over the title bar in the captures. It does not come from Orvexa.
