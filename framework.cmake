include_guard(GLOBAL)

## Shared feature/platform setup and environment checks
#include(${cmake_root}/tools.cmake)
#include(${cmake_root}/fetchContents.cmake)
#include(${cmake_root}/addLibrary.cmake)
#include(${cmake_root}/check_environment.cmake)
#include(${cmake_root}/sqlish.cmake)
#
## The environment check validates OUTPUT_DIR etc.; call once globally
#check_environment("${CMAKE_SOURCE_DIR}")

# Generate the ABI version from the major version, unless already set from APP_SOVERSION
if(APP_SOVERSION)
    set(SO_VERSION "${APP_SOVERSION}")
else ()
    SplitAt("${APP_VERSION}" "." SO_VERSION dc1)
endif ()

# Capture compiler version information (used for flags below)
execute_process(
        COMMAND ${CMAKE_CXX_COMPILER} -v
        ERROR_VARIABLE compiler_version
        OUTPUT_QUIET
)

# Global policy/verbosity/tooling
set(CMAKE_WARN_UNINITIALIZED ON)
set(CMAKE_MESSAGE_LOG_LEVEL VERBOSE CACHE STRING "Log Level")

# Disable automatic RPATH to avoid circular dependencies
set(CMAKE_SKIP_BUILD_RPATH FALSE)
set(CMAKE_BUILD_WITH_INSTALL_RPATH FALSE)
set(CMAKE_INSTALL_RPATH_USE_LINK_PATH FALSE)

# Set explicit RPATH for build and install
set(CMAKE_BUILD_RPATH "${OUTPUT_DIR}/bin;${OUTPUT_DIR}/lib;${OUTPUT_DIR}/dll")
if (LINUX)
    # Use $ORIGIN so staged libs find their siblings regardless of install prefix.
    # Executables override this per-target (e.g. $ORIGIN/../lib64).
    set(CMAKE_INSTALL_RPATH "$ORIGIN")
else()
    set(CMAKE_INSTALL_RPATH "${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_LIBDIR}")
endif()

set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_CXX_FLAGS_RELEASE "${CMAKE_CXX_FLAGS_RELEASE} -g")
#set(CMAKE_CXX_SCAN_FOR_MODULES ON)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if (APPLE)
    set(CMAKE_CXX_VISIBILITY_PRESET default)
    set(CMAKE_VISIBILITY_INLINES_HIDDEN OFF)
else()
    set(CMAKE_CXX_VISIBILITY_PRESET hidden)
    set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
endif()
set(CMAKE_VERBOSE_MAKEFILE ON)

# Global accumulators provided by framework users
set(extra_CompileOptions)
set(extra_Definitions)
set(extra_IncludePaths)
set(extra_LibrariesList)
set(extra_LibraryPaths)
set(extra_LinkOptions)

# std::stacktrace (C++23) needs a runtime backend, not just the header.
# On Linux and Windows (MSYS2/MinGW) we build against libstdc++'s implementation
# (even under Clang), whose symbols (std::__stacktrace_impl::...) live in
# libstdc++exp, a static archive shipped next to libstdc++ itself and already on
# the compiler's library search path -- it bundles its own copy of libbacktrace,
# so nothing else is needed.
# HS_STACKTRACE_AVAILABLE gates the <stacktrace> usage in Core/include/Core/Core.h;
# without it PRINT_STACKTRACE()/VERIFY_MSG()/ASSERT_MSG() fall back to a stub.
if (LINUX OR WIN32)
    execute_process(
            COMMAND ${CMAKE_CXX_COMPILER} -print-file-name=libstdc++exp.a
            OUTPUT_VARIABLE STDCXXEXP_LIB
            OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    if (EXISTS "${STDCXXEXP_LIB}")
        list(APPEND extra_LibrariesList "${STDCXXEXP_LIB}")
        list(APPEND extra_Definitions HS_STACKTRACE_AVAILABLE)
    else ()
        message(WARNING "libstdc++exp.a not found; std::stacktrace will be unavailable (PRINT_STACKTRACE will print a stub message)")
    endif ()
endif ()

# Extra compile flags for clang module handling
if (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    list(APPEND extra_CompileOptions
            -fno-implicit-modules
            -fno-implicit-module-maps
    )
endif ()

# HS_SLOC_STATS: report how much of Clang's 2 GiB source-location address space each translation unit uses (the
# limit the shared PCH exists to stay under). One line per TU goes to ${CMAKE_BINARY_DIR}/sloc.log, see sloc-stats.sh:
#   cmake -DHS_SLOC_STATS=ON ... ; sort -rn build/.../sloc.log | head
option(HS_SLOC_STATS "Log Clang source-location address-space use per translation unit" OFF)
if (HS_SLOC_STATS AND CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(CMAKE_CXX_COMPILER_LAUNCHER "${CMAKE_CURRENT_LIST_DIR}/sloc-stats.sh" "${CMAKE_BINARY_DIR}/sloc.log")
    add_compile_options("SHELL:$<$<COMPILE_LANGUAGE:CXX>:-Xclang -print-stats>")
endif ()

add_compile_options($<$<CXX_COMPILER_ID:Clang>:-Wno-unused-command-line-argument>)
add_compile_options($<$<CXX_COMPILER_ID:Clang>:-Wno-enum-compare-switch>)
add_compile_options($<$<CXX_COMPILER_ID:Clang>:-Wno-deprecated-declarations>)
add_compile_options($<$<CXX_COMPILER_ID:Clang>:-Wno-unused-lambda-capture>)
add_compile_options($<$<CXX_COMPILER_ID:Clang>:-Wno-deprecated-enum-enum-conversion>)
add_compile_options($<$<CXX_COMPILER_ID:Clang>:-Wno-ignored-attributes>)
# Every target must agree on _FILE_OFFSET_BITS: glibc's <stdio.h> typedefs fpos_t to __fpos64_t with it and __fpos_t
# without, and two modules that disagree (Gfx defined it, Core did not) cannot be imported together under GCC
# ("conflicting imported declaration 'typedef __fpos_t fpos_t'"). On 64-bit Linux it changes nothing else.
if (LINUX)
    # In CMAKE_CXX_FLAGS (not add_compile_definitions): CMake builds the `std` module from the flags alone, and its
    # BMI must see the same define as the units that import it.
    string(APPEND CMAKE_CXX_FLAGS " -D_FILE_OFFSET_BITS=64")
endif ()

# GCC 16 (default -fabi-version=0) fails module units that include <iterator>-heavy headers with
# "mangling of __gnu_cxx::operator<=> ... changed"; a pinned, earlier ABI version avoids it.
if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    add_compile_options($<$<COMPILE_LANGUAGE:CXX>:-fabi-version=20>)
    # GCC 16 fails to load pendings of big module BMIs lazily ("recursive lazy load", "failed to read compiled module
    # cluster ... Bad file data") when wx and std are both imported; loading eagerly avoids it.
    add_compile_options($<$<COMPILE_LANGUAGE:CXX>:-fno-module-lazy>)
endif ()
add_compile_options(-Werror=return-type)
#
#include(${cmake_root}/platform.cmake)

# Make CMake find_package prefer our install libdir
list(PREPEND CMAKE_MODULE_PATH
        ${CMAKE_INSTALL_LIBDIR})

# Testing helpers available globally
include(GoogleTest)
#
#function(commonInit pkg discovery_phase)
#
#    string(TOUPPER "${pkg}" _PKG)
#    set(findex -1)
#    set(foundFind -1)
#    set(foundUse -1)
#
#    globalObjGet(GLOBAL_FEATURES _FEATURES)
#    if(discovery_phase)
#
#        foreach (feet IN LISTS _FEATURES)
#            math(EXPR findex "${findex} + 1")
#
#            separate_arguments(_feet NATIVE_COMMAND "${feet}")
#            cmake_parse_arguments("AAZ" "REQUIRED;OPTIONAL" "PACKAGE;NAMESPACE" "PATHS;HINTS" ${_feet})
#            if (AAZ_UNPARSED_ARGUMENTS)
#                list(GET AAZ_UNPARSED_ARGUMENTS 0 AAZ_FEATURE)
#                if (AAZ_FEATURE STREQUAL _PKG AND AAZ_PACKAGE STREQUAL Find${pkg})
#                    set(foundFind ${findex})
#                elseif (AAZ_FEATURE STREQUAL _PKG AND AAZ_PACKAGE STREQUAL ${pkg})
#                    set(foundUse ${findex})
#                endif ()
#            endif ()
#        endforeach ()
#
#        if(foundFind GREATER_EQUAL 0 AND foundFind GREATER foundUse)
#            list(REMOVE_AT _FEATURES ${foundFind})
#            if (foundUse GREATER_EQUAL 0)
#                list(REMOVE_AT _FEATURES ${foundUse})
#            endif ()
#        elseif(foundUse GREATER_EQUAL 0 AND foundUse GREATER foundFind)
#            list(REMOVE_AT _FEATURES ${foundUse})
#            if(foundFind GREATER_EQUAL 0)
#                list(REMOVE_AT _FEATURES ${foundFind})
#            endif ()
#        else ()
#            # They can only be the same if they are both -1, and in that case we do nothing
#        endif ()
#
#        if (foundFind GREATER_EQUAL 0 AND foundUse LESS 0)
#            list(INSERT _FEATURES ${foundFind} "${_PKG} PACKAGE ${pkg} ARGS PATHS {${pkg}}")
##            list(PREPEND _FEATURES "${_PKG} PACKAGE ${pkg} ARGS PATHS {${pkg}}")
#        endif ()
#
#        globalObjSet(GLOBAL_FEATURES "${_FEATURES}")
#
#        set(fn "add${pkg}Features")
#        cmake_language(CALL registerPackageCallback "${fn}" ${discovery_phase})
#    endif ()
#    set(HANDLED ON)
#
#endfunction()
