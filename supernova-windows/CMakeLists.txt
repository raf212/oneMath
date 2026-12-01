cmake_minimum_required(VERSION 3.25)
project(SuperNovaWindowsOneMath LANGUAGES CXX)

if(NOT WIN32 OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "This entry point requires 64-bit Windows. On Linux, configure the oneMath source directory directly.")
endif()
if(NOT CMAKE_CXX_COMPILER_ID STREQUAL "Clang"
   OR NOT CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC"
   OR NOT CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "GNU")
    message(FATAL_ERROR "Use the clang++.exe from the AdaptiveCpp installation with the MSVC ABI in an x64 Visual Studio developer shell.")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)
set(ACPP_TARGETS "generic" CACHE STRING "AdaptiveCpp compilation targets")
find_package(AdaptiveCpp CONFIG REQUIRED)
include("${CMAKE_CURRENT_SOURCE_DIR}/AdaptiveCppRelease.cmake")
supernova_acpp_release(sn_acpp_release)
# Keep the manual combined build as the default. The installer passes both options.
option(ENABLE_OPENBLAS_BACKEND "Build the OpenBLAS CPU adapter" ON)
option(ENABLE_CUBLAS_BACKEND "Build the NVIDIA cuBLAS adapter" ON)
if(NOT ENABLE_OPENBLAS_BACKEND AND NOT ENABLE_CUBLAS_BACKEND)
    message(FATAL_ERROR "Select at least one BLAS adapter.")
endif()
if(ENABLE_CUBLAS_BACKEND)
    find_package(CUDAToolkit REQUIRED)
endif()
if(NOT COMMAND add_sycl_to_target OR NOT TARGET AdaptiveCpp::acpp-rt)
    message(FATAL_ERROR "The selected AdaptiveCpp package lacks its CMake integration or runtime target.")
endif()

if(ENABLE_OPENBLAS_BACKEND)
    set(OPENBLAS_INCLUDE "" CACHE PATH "Directory containing cblas.h and openblas_config.h")
    set(OPENBLAS_LIBRARY "" CACHE FILEPATH "OpenBLAS x64 MSVC import library")
    foreach(header IN ITEMS cblas.h openblas_config.h)
        if(NOT EXISTS "${OPENBLAS_INCLUDE}/${header}")
            message(FATAL_ERROR "Set OPENBLAS_INCLUDE to the OpenBLAS development headers (missing ${header}).")
        endif()
    endforeach()
    if(NOT EXISTS "${OPENBLAS_LIBRARY}")
        message(FATAL_ERROR "Set OPENBLAS_LIBRARY to the OpenBLAS x64 .lib import library.")
    endif()

    add_library(windows_openblas UNKNOWN IMPORTED)
    set_target_properties(windows_openblas PROPERTIES
        IMPORTED_LOCATION "${OPENBLAS_LIBRARY}"
        INTERFACE_INCLUDE_DIRECTORIES "${OPENBLAS_INCLUDE}"
    )
    try_compile(openblas_abi_ok
        SOURCE_FROM_CONTENT openblas_check.cpp [=[
            #include <openblas_config.h>
            #include <cblas.h>
            static_assert(sizeof(blasint) == 4, "oneMath requires LP64 OpenBLAS");
            int main() {
                float a = 1, result = 0;
                cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans,
                            1, 1, 1, 1, &a, 1, &a, 1, 0, &result, 1);
                return openblas_get_config() == nullptr;
            }
        ]=]
        LINK_LIBRARIES windows_openblas
        NO_CACHE
        OUTPUT_VARIABLE openblas_abi_log
    )
    if(NOT openblas_abi_ok)
        message(FATAL_ERROR "OpenBLAS needs matching LP64 headers and an x64 MSVC-compatible library.\n${openblas_abi_log}")
    endif()
endif()

get_filename_component(onemath_source "${CMAKE_CURRENT_SOURCE_DIR}/.." ABSOLUTE)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${onemath_source}/CMakeLists.txt")
file(STRINGS "${onemath_source}/CMakeLists.txt" project_declaration
     REGEX "^[ \t]*project\\(oneMath VERSION [0-9]+\\.[0-9]+\\.[0-9]+")
if(NOT project_declaration MATCHES "VERSION ([0-9]+\\.[0-9]+\\.[0-9]+)")
    message(FATAL_ERROR "Could not read the oneMath version. Review the adapter against this checkout.")
endif()
set(onemath_version "${CMAKE_MATCH_1}")

set(ONEMATH_BUILD_SHARED_LIBS ON)
set(ONEMATH_ENABLE_OPENBLAS_BACKEND ${ENABLE_OPENBLAS_BACKEND})
set(ONEMATH_ENABLE_CUBLAS_BACKEND ${ENABLE_CUBLAS_BACKEND})
set(generated_include "${CMAKE_CURRENT_BINARY_DIR}/generated")
configure_file("${onemath_source}/src/config.hpp.in"
               "${generated_include}/oneapi/math/detail/config.hpp" @ONLY)

set(SUPERNOVA_SYCL_LAUNCHER "${CMAKE_CURRENT_SOURCE_DIR}/../../../install-files/adaptivecpp-launcher.cmake"
    CACHE FILEPATH "SuperNova AdaptiveCpp launcher quoting helper")
include("${SUPERNOVA_SYCL_LAUNCHER}")

function(add_onemath_blas_dll target)
    add_library(${target} SHARED ${ARGN})
    target_include_directories(${target}
        PRIVATE
            "${onemath_source}/src"
            "${onemath_source}/src/include"
        PUBLIC
            "$<BUILD_INTERFACE:${onemath_source}/include>"
            "$<BUILD_INTERFACE:${generated_include}>"
            "$<INSTALL_INTERFACE:include>"
    )
    target_compile_definitions(${target} PRIVATE onemath_EXPORTS WIN32_LEAN_AND_MEAN NOMINMAX)
    target_link_libraries(${target} PUBLIC AdaptiveCpp::acpp-rt)
    set_target_properties(${target} PROPERTIES PREFIX "" DEBUG_POSTFIX "")
    # Linker definition files are not SYCL translation units.
    set(sycl_sources ${ARGN})
    list(FILTER sycl_sources INCLUDE REGEX "\\.cpp$")
    add_sycl_to_target(TARGET ${target} SOURCES ${sycl_sources})
    supernova_quote_sycl_launcher(${target})
endfunction()

set(blas_root "${onemath_source}/src/blas")
if(ENABLE_OPENBLAS_BACKEND)
    set(openblas_root "${blas_root}/backends/openblas")
    add_onemath_blas_dll(onemath_blas_openblas
        "${openblas_root}/openblas_level1.cpp"
        "${openblas_root}/openblas_level2.cpp"
        "${openblas_root}/openblas_level3.cpp"
        "${openblas_root}/openblas_batch.cpp"
        "${openblas_root}/openblas_extensions.cpp"
        "${openblas_root}/openblas_wrappers.cpp"
    )
    target_link_libraries(onemath_blas_openblas PRIVATE windows_openblas)

    # OpenBLAS is a host library. Upstream's host_task fallback uses single_task;
    # generic SSCP would put calls to external CBLAS symbols into the Windows JIT
    # DLL, whose linker does not receive the OpenBLAS import library. Build only
    # this adapter with the native CPU flow, preserving generic for cuBLAS and
    # the dispatcher. Keep the same AdaptiveCpp runtime and host compiler/ABI.
    if(NOT ACPP_TARGETS STREQUAL "omp.library-only")
        include("${CMAKE_CURRENT_SOURCE_DIR}/OpenBlasHostFlow.cmake")
        supernova_openblas_host_flow(onemath_blas_openblas)
    endif()
    list(APPEND backend_targets onemath_blas_openblas)
endif()

if(ENABLE_CUBLAS_BACKEND)
    set(cublas_root "${blas_root}/backends/cublas")
    add_onemath_blas_dll(onemath_blas_cublas
        "${cublas_root}/cublas_level1.cpp"
        "${cublas_root}/cublas_level2.cpp"
        "${cublas_root}/cublas_level3.cpp"
        "${cublas_root}/cublas_batch.cpp"
        "${cublas_root}/cublas_extensions.cpp"
        "${cublas_root}/cublas_scope_handle_adaptivecpp.cpp"
        "${cublas_root}/cublas_wrappers.cpp"
        # The upstream table lacks dllexport. The dispatcher obtains it by name.
        "${CMAKE_CURRENT_SOURCE_DIR}/cublas_exports.def"
    )
    # Preserve upstream FindcuBLAS.cmake's CUDA/SYCL half-type workaround.
    target_compile_definitions(onemath_blas_cublas PRIVATE CUDA_NO_HALF)
    find_package(Threads REQUIRED)
    target_link_libraries(onemath_blas_cublas PRIVATE CUDA::cublas CUDA::cudart CUDA::cuda_driver Threads::Threads)
    list(APPEND backend_targets onemath_blas_cublas)
endif()

add_onemath_blas_dll(onemath "${blas_root}/blas_loader.cpp")
# Upstream passes narrow strings to the Win32 loader and error formatter.
target_compile_options(onemath PRIVATE -UUNICODE -U_UNICODE)
add_dependencies(onemath ${backend_targets})

# Provide the same BLAS target names as the upstream export.
add_library(onemath_blas INTERFACE)
target_link_libraries(onemath_blas INTERFACE onemath AdaptiveCpp::acpp-rt)

install(TARGETS onemath onemath_blas ${backend_targets}
        EXPORT oneMathTargets RUNTIME DESTINATION bin ARCHIVE DESTINATION lib)
install(DIRECTORY "${onemath_source}/include/" DESTINATION include)
install(FILES "${generated_include}/oneapi/math/detail/config.hpp"
        DESTINATION include/oneapi/math/detail)

include(CMakePackageConfigHelpers)
set(package_dir lib/cmake/oneMath)
configure_package_config_file(oneMathConfig.cmake.in
    "${CMAKE_CURRENT_BINARY_DIR}/oneMathConfig.cmake"
    INSTALL_DESTINATION "${package_dir}"
)
write_basic_package_version_file("${CMAKE_CURRENT_BINARY_DIR}/oneMathConfigVersion.cmake"
    VERSION "${onemath_version}" COMPATIBILITY SameMinorVersion)
install(EXPORT oneMathTargets NAMESPACE ONEMATH:: DESTINATION "${package_dir}")
install(FILES
    "${CMAKE_CURRENT_BINARY_DIR}/oneMathConfig.cmake"
    "${CMAKE_CURRENT_BINARY_DIR}/oneMathConfigVersion.cmake"
    "${CMAKE_CURRENT_SOURCE_DIR}/AdaptiveCppRelease.cmake"
    DESTINATION "${package_dir}"
)
