# Windows oneMath BLAS with AdaptiveCpp

This CMake entry point builds the oneMath 0.5.0 snapshot shipped with SuperNova as three Windows DLLs. It compiles oneMath's BLAS dispatcher and its existing OpenBLAS and cuBLAS adapters. The dispatcher loads the OpenBLAS adapter for the CPU and the cuBLAS adapter for an NVIDIA GPU. The CUDA Toolkit supplies cuBLAS, the CUDA runtime and the CUDA driver import library.

The adapter lives at `external/oneMath/supernova-windows`. The existing oneMath and SuperNova files can be used as delivered. Linux and WSL use the usual SuperNova installer and the regular oneMath source directory.

## Build and verify

From the SuperNova root, use a Visual Studio Developer PowerShell configured for x64. Have CMake 3.25 or newer, Ninja and Python available on `PATH`. Use the existing CUDA-enabled AdaptiveCpp installation with its `clang++.exe`, and the same CUDA Toolkit used to build that installation. Supply an x64 LP64 OpenBLAS development package with CBLAS enabled, MSVC-compatible import libraries and matching runtime DLLs.

```powershell
$acpp = "$PWD\build-supernova-windows\_deps\adaptivecpp-install"
$cuda = $env:CUDA_PATH                    # Set explicitly if this points to a different Toolkit.
$openblas = "$env:CONDA_PREFIX\Library"  # Or set this to your OpenBLAS installation prefix.

& .\external\oneMath\supernova-windows\Build.ps1 `
    -AdaptiveCppPrefix $acpp `
    -CudaRoot $cuda `
    -OpenBlasRoot $openblas `
    -Jobs 4
```

Set `-AdaptiveCppDir` if the AdaptiveCpp CMake config uses a layout other than `lib/cmake/AdaptiveCpp`. OpenBLAS normally uses `include` or `include/openblas` for headers, `lib/openblas.lib` or `lib/libopenblas.lib` for its import library and `bin` for DLLs. Use `-OpenBlasInclude` or `-OpenBlasLibrary` for other header and library layouts. Keep any extra vendor DLL directories on `PATH` for the run. Use a new `-BuildRoot` when switching compilers or CUDA Toolkit installations so CMake resolves libraries again.

| Step | What to check |
| --- | --- |
| Configure and build | CMake finds AdaptiveCpp, CUDA and a linkable LP64 OpenBLAS. Ninja builds `onemath.dll`, `onemath_blas_openblas.dll` and `onemath_blas_cublas.dll`. |
| Install | The DLLs are under `build-onemath-windows/install/bin`. The installed CMake package is under `build-onemath-windows/install/lib/cmake/oneMath`. |
| Probe | A separate CMake project imports the installed package and runs SuperNova's existing GEMM probe twice. The CPU test uses buffers with OpenBLAS. The CUDA test uses device USM with cuBLAS. Both tests must pass before calling this installation verified. |

The script keeps DLL search paths local to the run. In another application, use `find_package(oneMath CONFIG REQUIRED)` with `oneMath_DIR` set to the installed package directory. Select the same AdaptiveCpp installation and `ACPP_TARGETS=generic`. Link `ONEMATH::onemath` and apply AdaptiveCpp's `add_sycl_to_target` to your SYCL target. Make the package's `bin`, AdaptiveCpp's runtime, and the CUDA and OpenBLAS DLL directories visible to the application process.

If the CUDA test reports that it cannot select a device, check the CUDA backend in `acpp-info -l` and run SuperNova's usual AdaptiveCpp GPU device probe first. If the dispatcher reports a missing backend DLL, inspect the corresponding adapter with `dumpbin /DEPENDENTS` and check its dependencies in the process's DLL search path. If it reports a missing function table, check for `onemath_blas_table` with `dumpbin /EXPORTS` on the corresponding adapter.

## Upgrade path

The current oneMath snapshot skips AdaptiveCpp discovery on Win32 and excludes the cuBLAS subdirectory on Windows. The separate recipe invokes AdaptiveCpp directly, uses CMake's `FindCUDAToolkit`, generates oneMath's BLAS configuration from its own template and uses a linker definition file to export the cuBLAS function table by name. Upstream OpenBLAS already marks its table for export.

When updating the oneMath submodule, compare the adapter's explicit translation-unit lists against the upstream BLAS CMake recipes, then rebuild and run both tests. Keep this directory on a small branch of your **oneMath fork** if you want it versioned with the checkout. The parent SuperNova repository records the submodule commit. Once native upstream support passes the two installed-package tests on Windows, use the upstream build entry point for both platforms.

The current SuperNova CLI and core CMake have explicit Windows guards for oneMath. The adapter builds and verifies the dependency independently. Wiring it into `install-supernova.py --onemath` or `SUPERNOVA_ENABLE_ONEMATH=ON` on Windows is a separate integration change to SuperNova.

## Integrated LLVM package-version correction

Some integrated LLVM/AdaptiveCpp installations report the LLVM version (for example 20.1.8) as `AdaptiveCpp_VERSION`. The adapter validates the installed `etc/AdaptiveCpp/acpp-core.json` release fields instead; it accepts a mismatch only when the metadata identifies an integrated build and the reported package version equals the selected compiler version. No upstream or installed dependency files are rewritten. The installed oneMath package validates the real AdaptiveCpp release and Clang version again when consumed. Use the same AdaptiveCpp installation for build and use. For a nonstandard layout, pass `SUPERNOVA_ADAPTIVECPP_PREFIX` to CMake; Build.ps1 passes it automatically.

Run with a new `-BuildRoot` if switching toolchains or if an earlier build left a stale package. The preflight is a compile/link check; the two GEMM tests are the actual runtime validation. This adapter remains experimental until both native Windows tests pass.


## Windows CPU JIT linker workaround

The verified v2 configuration compiled and installed all three DLLs and passed
CUDA GEMM, but CPU GEMM failed during `LLVMToHost` JIT linking with an unresolved
`cblas_sgemm` diagnostic. The upstream OpenBLAS helper falls back to `single_task`
when `host_task` is not available. In generic SSCP, the native OpenBLAS call can
therefore reach the runtime linker, which does not receive the normal OpenBLAS
import library. The adapter now selects `omp.library-only` just for the OpenBLAS
DLL's compiler and linker launchers, using the same integrated clang++ and
AdaptiveCpp runtime. The dispatcher, cuBLAS DLL and consumer probe retain
`generic`. This does not change the OpenBLAS numerical code or queue semantics.
The launcher helper checks its expected format and tracks the changed rule as an
object dependency. A future AdaptiveCpp integration change fails clearly rather
than silently building the wrong flow.

Re-run Build.ps1 with the same dependencies and a new `-BuildRoot` (e.g.
`build-onemath-windows-v3`). Verify the OpenBLAS target commands contain
`--acpp-targets=omp.library-only` and the cuBLAS target commands contain
`--acpp-targets=generic`. Require both original CTest GEMM tests to pass; no
assertion, expected result, or failure status has been changed. For additional
runtime linker diagnostics set `ACPP_DEBUG_LEVEL=3` before invoking CTest. Use
`ctest --test-dir <build-root>/probe -V --no-tests=error` to see both test outputs.
This workaround is a candidate until tested on native Windows; the combined
compilation flows and runtime ABI must be verified there.
