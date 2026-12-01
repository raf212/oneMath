# Windows oneMath adapter

This CMake project builds the pinned oneMath sources with the Windows x64 MSVC ABI and AdaptiveCpp's integrated Clang. It exports the dispatcher and the selected OpenBLAS and cuBLAS adapters as `ONEMATH::` targets. The Unix installer uses the upstream oneMath project.

## Adapter choices

`ENABLE_OPENBLAS_BACKEND` and `ENABLE_CUBLAS_BACKEND` control the targets, generated configuration and exports. Both default to ON for the original manual combined procedure. Use `-DENABLE_CUBLAS_BACKEND=OFF` for CPU only or `-DENABLE_OPENBLAS_BACKEND=OFF` for CUDA only. OpenBLAS needs `OPENBLAS_INCLUDE` and `OPENBLAS_LIBRARY`. cuBLAS uses the selected `CUDAToolkit_ROOT` and CMake's CUDA imported targets.

For automatic installation, use the SuperNova Python installer from the parent checkout. The parent guide is `external/onemath.md`. For the original manual combined build and two standalone CTest checks, see the parent checkout's `docs-source/Windows-11.md`, which calls `onemath-win.ps1`.

## Compatibility details

| File or mechanism | Reason |
| --- | --- |
| `CMakeLists.txt` | The pinned upstream build skips AdaptiveCpp discovery on Windows and excludes Windows cuBLAS. This entry point compiles upstream sources and generates the same BLAS configuration header. |
| `AdaptiveCppRelease.cmake` | Reads the real AdaptiveCpp release from `acpp-core.json`. An integrated build can export the LLVM version. A mismatch is accepted only when the metadata identifies integration and the selected compiler version matches that LLVM version. |
| `OpenBlasHostFlow.cmake` | Uses `omp.library-only` with the same compiler and runtime for the OpenBLAS adapter. With `generic`, the upstream `single_task` fallback can put CBLAS calls in a Windows JIT DLL whose linker lacks the OpenBLAS import library. The dispatcher and CUDA adapter keep the selected AdaptiveCpp flow. |
| `cublas_exports.def` | Exports the cuBLAS function table name used by the dispatcher. The upstream OpenBLAS table already has an export annotation. |
| Quoted SYCL launchers | Preserve Windows compiler and build paths with spaces. The installer passes the helper from the SuperNova checkout. |
| Installed `oneMathConfig.cmake` | Checks the installed AdaptiveCpp release and exact Clang version before importing targets. Supply `SUPERNOVA_ADAPTIVECPP_PREFIX` for nonstandard package layouts. |
| `probe/` | Imports the installed package and registers a GEMM test for each exported adapter. |

Use `dumpbin /DEPENDENTS` for loader errors and `dumpbin /EXPORTS` to inspect `onemath_blas_table`. For JIT diagnostics use `ACPP_DEBUG_LEVEL=3`. `ctest --test-dir <build-root>/probe -V --no-tests=error` prints the selected device and numerical results.

When updating the oneMath submodule, compare the listed translation units and generated configuration against the corresponding upstream BLAS recipes. Test CPU-only, CUDA-only and combined exports and rerun GEMM against the installed package. Commit adapter changes to the oneMath fork first, then update the submodule pointer in SuperNova. The upstream build can replace the adapter once it passes these Windows configurations and the installed-package checks.
