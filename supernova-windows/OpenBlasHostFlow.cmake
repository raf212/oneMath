# AdaptiveCpp's package constructs per-target compiler/linker launcher rules
# from ACPP_TARGETS at find_package time. Changing the cache variable after
# discovery does not change those rules. Change only the OpenBLAS target's
# rules and fail explicitly if a future package changes their format.
function(supernova_openblas_host_flow target)
    set(target_arg [[--acpp-targets=("generic"|generic)([ \t]|$)]])
    foreach(property IN ITEMS RULE_LAUNCH_COMPILE RULE_LAUNCH_LINK)
        get_target_property(rule "${target}" "${property}")
        if(NOT rule)
            message(FATAL_ERROR "${target}: missing AdaptiveCpp ${property}")
        endif()
        string(REGEX MATCHALL "${target_arg}" matches "${rule}")
        list(LENGTH matches count)
        if(NOT count EQUAL 1 OR rule MATCHES "--acpp-cpu-cxx=")
            message(FATAL_ERROR "${target}: unexpected AdaptiveCpp ${property}; review the Windows host-flow adapter. Rule: ${rule}")
        endif()
        # Explicitly select the integrated clang++ for the CPU-only flow.
        string(REGEX REPLACE "${target_arg}"
            "--acpp-targets=omp.library-only --acpp-cpu-cxx=\"${CMAKE_CXX_COMPILER}\"\\2"
            rule "${rule}")
        set_property(TARGET "${target}" PROPERTY "${property}" "${rule}")
        string(APPEND host_rules "${property}=${rule}\n")
    endforeach()
    # Track the changed launcher arguments even on incremental reconfiguration.
    set(stamp "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/${target}-host-flow.rule")
    file(CONFIGURE OUTPUT "${stamp}" CONTENT "@host_rules@" @ONLY)
    get_target_property(sources "${target}" SOURCES)
    list(FILTER sources INCLUDE REGEX "\\.cpp$")
    set_property(SOURCE ${sources} APPEND PROPERTY OBJECT_DEPENDS "${stamp}")
    message(STATUS "${target}: AdaptiveCpp omp.library-only (native OpenBLAS calls)")
endfunction()
