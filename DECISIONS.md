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
