# Toolchain & Environment Versions

- **Compiler**: `blood 0.0.26 (#2be6ca2d, store vintage #33f2e756)` (tag `v0.0.26`)
- **Blood binary**: `C:\Users\PCD\AppData\Local\Programs\Blood\bin\blood.exe`
- **Clang**: `clang version 23.1.7` (`6532c21545b74e8dbc62183785d397da73e2442e`), target `x86_64-pc-windows-msvc`
- **Clang path**: `C:\Users\PCD\AppData\Local\Programs\llvm\bin\clang.exe`
- **lld-link**: `LLD 23.1.7` (`C:\Users\PCD\AppData\Local\Programs\llvm\bin\lld-link.exe`, fallback `C:\Users\PCD\.rustup\toolchains\stable-x86_64-pc-windows-msvc\lib\rustlib\x86_64-pc-windows-msvc\bin\gcc-ld\lld-link.exe`)
- **wasm-ld**: `LLD 23.1.7` (`C:\Users\PCD\AppData\Local\Programs\llvm\bin\wasm-ld.exe`, fallback `C:\Users\PCD\.rustup\toolchains\stable-x86_64-pc-windows-msvc\lib\rustlib\x86_64-pc-windows-msvc\bin\gcc-ld\wasm-ld.exe`)
- **OS**: Microsoft Windows 11 Pro `10.0.26300` (64-bit, `x86_64`)
- **CPU target note**: Native builds tested and pass with default `x86_64-pc-windows-msvc` (no AVX2/`x86-64-v3` traps observed on scratch gate; `BLOOD_CPU` left unset unless trapping occurs).
