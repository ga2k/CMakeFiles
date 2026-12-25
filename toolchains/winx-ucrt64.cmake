# WinX: cross-compile Windows x64 from Linux with the host's clang, lld and llvm-rc, against a copy of an MSYS2 UCRT64
# tree (the native Windows toolchain's headers, libstdc++ and libraries). scripts/fetch-windows-sysroot.sh makes the
# copy. The host's clang must be the same version as the Windows one. HS_WINDOWS_SYSROOT (variable or environment)
# names the copy's ucrt64 folder.

set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR AMD64)

if (NOT HS_WINDOWS_SYSROOT)
    if (DEFINED ENV{HS_WINDOWS_SYSROOT})
        set(HS_WINDOWS_SYSROOT "$ENV{HS_WINDOWS_SYSROOT}")
    else ()
        set(HS_WINDOWS_SYSROOT "$ENV{HOME}/dev/toolchains/ucrt64-sysroot/ucrt64")
    endif ()
endif ()
if (NOT EXISTS "${HS_WINDOWS_SYSROOT}/include/windows.h")
    message(FATAL_ERROR "No Windows sysroot at ${HS_WINDOWS_SYSROOT}: run scripts/fetch-windows-sysroot.sh")
endif ()
set(HS_WINDOWS_SYSROOT "${HS_WINDOWS_SYSROOT}" CACHE PATH "UCRT64 tree used as the Windows sysroot" FORCE)
list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES HS_WINDOWS_SYSROOT)

set(_triple x86_64-w64-windows-gnu)
set(CMAKE_SYSROOT "${HS_WINDOWS_SYSROOT}")
foreach (_lang C CXX ASM)
    set(CMAKE_${_lang}_COMPILER_TARGET ${_triple})
endforeach ()
set(CMAKE_C_COMPILER   /usr/bin/clang)
set(CMAKE_CXX_COMPILER /usr/bin/clang++)
set(CMAKE_CXX_COMPILER_CLANG_SCAN_DEPS /usr/bin/clang-scan-deps)
set(CMAKE_AR      /usr/bin/llvm-ar)
set(CMAKE_RANLIB  /usr/bin/llvm-ranlib)
set(CMAKE_NM      /usr/bin/llvm-nm)
set(CMAKE_OBJDUMP /usr/bin/llvm-objdump)
set(CMAKE_LINKER_TYPE LLD)
set(CMAKE_CXX_STDLIB_MODULES_JSON "${HS_WINDOWS_SYSROOT}/lib/libstdc++.modules.json")

set(CMAKE_RC_COMPILER /usr/bin/llvm-windres)
set(CMAKE_RC_FLAGS_INIT "--target=pe-x86-64 --preprocessor-arg=--sysroot=${HS_WINDOWS_SYSROOT} -I ${HS_WINDOWS_SYSROOT}/include")

# libstdc++'s threads are winpthreads. MSYS2's clang links it by itself; the host's has to be told.
foreach (_kind EXE SHARED MODULE)
    set(CMAKE_${_kind}_LINKER_FLAGS_INIT -pthread)
endforeach ()

# Libraries, headers and packages come from the sysroot, never from the host; build tools come from the host.
# HoffSoft's own stage tree is searched too (~/dev/stage/winx).
set(CMAKE_FIND_ROOT_PATH "${HS_WINDOWS_SYSROOT}" "$ENV{HOME}/dev/stage/winx")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(ENV{PKG_CONFIG_LIBDIR} "${HS_WINDOWS_SYSROOT}/lib/pkgconfig")
set(ENV{PKG_CONFIG_PATH} "")
set(ENV{PKG_CONFIG_SYSROOT_DIR} "")

unset(_triple)
