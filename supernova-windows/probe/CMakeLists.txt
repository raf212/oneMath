cmake_minimum_required(VERSION 3.25)
project(SuperNovaWindowsOneMathProbe LANGUAGES CXX)

find_package(oneMath CONFIG REQUIRED)
include("${CMAKE_CURRENT_SOURCE_DIR}/../../../../install-files/adaptivecpp-launcher.cmake")

set(gemm_source "${CMAKE_CURRENT_SOURCE_DIR}/../../../../install-files/BuildTest/gemm.cpp")
add_executable(supernova-onemath-probe "${gemm_source}")
target_compile_features(supernova-onemath-probe PRIVATE cxx_std_20)
target_link_libraries(supernova-onemath-probe PRIVATE ONEMATH::onemath)
set_property(TARGET supernova-onemath-probe PROPERTY CXX_SCAN_FOR_MODULES OFF)
add_sycl_to_target(TARGET supernova-onemath-probe SOURCES "${gemm_source}")
supernova_quote_sycl_launcher(supernova-onemath-probe)

enable_testing()
add_test(NAME openblas_cpu_gemm COMMAND supernova-onemath-probe --cpu)
set_tests_properties(openblas_cpu_gemm PROPERTIES ENVIRONMENT "ACPP_VISIBILITY_MASK=omp" TIMEOUT 120)
add_test(NAME cublas_cuda_gemm COMMAND supernova-onemath-probe --gpu)
set_tests_properties(cublas_cuda_gemm PROPERTIES ENVIRONMENT "ACPP_VISIBILITY_MASK=cuda" TIMEOUT 120)
