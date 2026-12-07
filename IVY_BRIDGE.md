# unlarp-ivybridge — Static Binary Translator for Pre-Haswell CPUs

`unlarp-ivybridge` extends `larp` so titles compiled for Xbox Series X|S (AMD Zen 2) can execute natively on older Intel CPUs such as **Ivy Bridge (e.g. Core i5-3570K)** that support `AVX1`, `SSE4.2`, `F16C`, `AES`, `PCLMULQDQ`, `POPCNT`, and `RDRAND`, but lack:

- **AVX2**
- **FMA3**
- **BMI1 / BMI2**
- **LZCNT / TZCNT**
- **MOVBE**

Instead of relying on dynamic JIT emulators like Intel SDE, `unlarp-ivybridge` rewrites unsupported instructions in memory at load time before title threads start.

---

## Summary of Changes Added

### 1. Static Binary Rewriter (`apps/larp/src/ivy_bridge_rewriter.rs` & `apps/larp/src/ivy_bridge.rs`)
- **CPUID Feature Detection (`host_support`)**: Checks `LZCNT`, `AVX2`, `BMI1`, `BMI2`, `FMA`, and `MOVBE` at startup. On modern CPUs with all features present, the rewriter is a no-op.
- **1:1 In-Place AVX1 Substitutions** (zero trampoline overhead):
  - `Vextracti128` → `Vextractf128`
  - `Vinserti128` → `Vinsertf128`
  - `Vperm2i128` → `Vperm2f128`
  - `Vbroadcasti128` → `Vbroadcastf128`
  - `Vpmaskmovd` / `Vpmaskmovq` → `Vmaskmovps` / `Vmaskmovpd`
  - `Vpblendd` → `Vblendps`
  - `Vpxor` / `Vpor` / `Vpand` / `Vpandn` (`ymm`) → `Vxorps` / `Vorps` / `Vandps` / `Vandnps` (`ymm`)
- **Near-Image Trampolines (`CodeSlab`)**:
  - **FMA3**: `Vfmadd*`, `Vfmsub*`, `Vfnmadd*`, `Vfnmsub*`, `Vfmaddsub*`, `Vfmsubadd*` (`132/213/231` × `ps/pd/ss/sd`), preserving scalar upper lanes (`[127:32]` / `[127:64]`) and avoiding red-zone stack assumptions on Windows x64.
  - **Broadcasts**: `Vbroadcastss`, `Vbroadcastsd`, `Vpbroadcastb/w/d/q` (register and memory sources).
  - **BMI1 / BMI2 / ZCNT / MOVBE**: `Andn`, `Blsr`, `Blsi`, `Blsmsk`, `Bextr`, `Bzhi`, `Lzcnt`, `Tzcnt`, `Shlx`, `Shrx`, `Sarx`, `Rorx`, `Mulx`, `Pext`, `Pdep`, `Movbe` (16/32/64-bit) with exact `EFLAGS` (`CF`/`ZF`/`SF`/`OF`) semantics and `dst == RCX` safety.
  - **AVX2 Integer, Extend, Mask & Cross-Lane Ops**: Split-128 AVX1 lowering for 256-bit integer ops/shifts/compares/packs/unpacks/shuffles/blends, `Vpmovsx*` / `Vpmovzx*`, `Vpmovmskb`, `Vpblendvb`, `Vpermq` / `Vpermpd`, `Vpermd` / `Vpermps`, and variable shifts (`Vpsllvd`, `Vpsrlvd`, `Vpsravd`, `Vpsllvq`, `Vpsrlvq`).
- **Control-Flow Safe Short-Instruction Fusion**:
  - Parses PE `.pdata` function bounds, `.reloc` (`DIR64`) code pointers, and direct branch targets so 4-byte unsupported instructions safely fuse forward or backward into a 5-byte `jmp rel32` slot when possible, relocating `[rip + disp32]` and `[rsp + disp]` operands cleanly.

### 2. Loader Slab Allocator & `ud2` VEH Trap Fallback (`crates/larp-loader/`)
- [`crates/larp-loader/src/tls.rs`](crates/larp-loader/src/tls.rs) & [`crates/larp-loader/src/lib.rs`](crates/larp-loader/src/lib.rs):
  - Added `CodeSlab` (`alloc_near`, `seal` with `PAGE_EXECUTE_READ` + `FlushInstructionCache`) within ±1 GiB of mapped images.
  - Added `patch_code` for single-pass `VirtualProtect` + `FlushInstructionCache` patching per executable section.
- [`crates/larp-loader/src/ud2_traps.rs`](crates/larp-loader/src/ud2_traps.rs) & [`crates/larp-loader/src/console_insn.rs`](crates/larp-loader/src/console_insn.rs):
  - Fallback handler for rare 4-byte instructions that cannot be fused with neighbors (`ud2` `0F 0B`), emulating GPR/flags and 256-bit `YMM` registers via Windows `LocateXStateFeature` / `SetXStateFeaturesMask` (`XSTATE_AVX`).
- [`crates/larp-loader/src/crash.rs`](crates/larp-loader/src/crash.rs) & [`crates/larp-loader/src/windows.rs`](crates/larp-loader/src/windows.rs):
  - Added startup step logging and emulated instruction hit counters.

### 3. Runtime Wiring, Project Rename & Dependencies
- [`Cargo.toml`](Cargo.toml) & `Cargo.lock`: Enabled `iced-x86` `"encoder"` feature for trampoline code generation.
- [`apps/larp/Cargo.toml`](apps/larp/Cargo.toml) & [`apps/larp/src/main.rs`](apps/larp/src/main.rs): Renamed package and CLI/executable to `unlarp-ivybridge`.
- [`apps/larp/src/run.rs`](apps/larp/src/run.rs): Runs `ivy_bridge::install_image` across the main executable, startup title DLLs, and dynamically loaded DLLs (`LateDlls::load`) before execution begins; also adds an OOM diagnostic entry hook (`0x2219620`).
- [`crates/larp-gpu/src/pipeline/make.rs`](crates/larp-gpu/src/pipeline/make.rs): Prioritizes compute pipelines and previously drawn graphics pipelines (`drawn-pipelines.txt`) ahead of bulk warmup pipelines during initial `listed()` queueing to minimize first-use hitches and dropped draws. Also supports `LARP_ON_DEMAND_PIPELINES=1` to skip bulk pre-queuing and menu input hold, and `LARP_PIPELINE_ASYNC_GRAPHICS=1` (with `LARP_PIPELINE_WAIT_MS`) so non-lasting graphics pipelines keep compiling asynchronously in background workers instead of stalling title render threads on subsequent frames.
- [`.cargo/config.toml`](.cargo/config.toml): Targets `-C target-cpu=ivybridge` on `x86_64-pc-windows-msvc` so the emulator/runtime itself uses native Ivy Bridge instructions (AVX1, F16C, AES, POPCNT, SSE4.2) alongside `lto = "thin"`.
- [`run-diag.bat`](run-diag.bat) & [`run-play.bat`](run-play.bat) & [`preload-pipelines.bat`](preload-pipelines.bat): Helper launchers configured for 720p, `LARP_ON_DEMAND_PIPELINES=1` (dynamic on-demand compilation for instant menu access), `LARP_PIPELINE_ASYNC_GRAPHICS=1` + `LARP_PIPELINE_WAIT_MS=2`, 4C/4T thread tuning (`LARP_PRELOAD_THREADS=2`, `LARP_SUBRENDER_WORKERS=5`, `LARP_DSTORAGE_WORKERS=2`), `LARP_PIPELINE_HOLD_PRIORITY=normal`, and dedicated offline cache warmup (`LARP_PRELOAD=1`, `LARP_PRELOAD_THREADS=4`).

---

## Building & Testing

Requires MSVC toolchain (`x86_64-pc-windows-msvc`) and `DXC` (`dxc.exe`):

```powershell
$env:DXC = "C:\path\to\dxc.exe"
cargo +stable-x86_64-pc-windows-msvc build --release -p unlarp-ivybridge
```

Run the native hardware execution tests (verifies translated FMA, broadcasts, BMI1/2, LZCNT/TZCNT, `MOVBE`, flags, `dst == RCX`, permutes, variable shifts, and `ud2` `XSTATE_AVX` traps directly on the host CPU):

```powershell
cargo +stable-x86_64-pc-windows-msvc test --release -p larp-loader ud2_traps
cargo +stable-x86_64-pc-windows-msvc test --release -p unlarp-ivybridge ivy_bridge_rewriter::tests
```
