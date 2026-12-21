# Run after fixup_bundle on a macOS bundle:  cmake -DBUNDLE=<MyCare.app> -P macos_rpath_names.cmake
#
# fixup_bundle names every library by its @executable_path file. dyld treats two such names as the same library only
# when the files are the same, so an update overlay's Core (loaded from the overlay) and the installed Gfx (which asks
# for the installed Core) would load Core twice. Our own libraries (libhoffsoft_*, libmycare) are therefore named by
# @rpath/<soname> again, which dyld matches by name: whatever the launcher loaded first is the one everyone gets.
# The launcher carries the one run-path, @executable_path/../Frameworks, that finds the installed copies.
if (NOT BUNDLE)
    message(FATAL_ERROR "macos_rpath_names.cmake: -DBUNDLE=<app bundle> is required")
endif ()
set(_fw "${BUNDLE}/Contents/Frameworks")
set(_exe_glob "${BUNDLE}/Contents/MacOS/*")

# libhoffsoft_core.1.0.0.dylib -> libhoffsoft_core.1.dylib; libmycare.dylib stays as it is.
function(_soname file out)
    get_filename_component(_n "${file}" NAME)
    string(REGEX REPLACE "^(libhoffsoft_[a-z]+\\.[0-9]+)\\.[0-9.]+\\.dylib$" "\\1.dylib" _s "${_n}")
    set(${out} "${_s}" PARENT_SCOPE)
endfunction()

file(GLOB _ours "${_fw}/libhoffsoft_*.dylib" "${_fw}/libmycare.dylib")
file(GLOB _all "${_fw}/*.dylib" ${_exe_glob})
set(_binaries)
foreach (_b IN LISTS _all)
    if (NOT IS_SYMLINK "${_b}" AND NOT IS_DIRECTORY "${_b}")
        list(APPEND _binaries "${_b}")
    endif ()
endforeach ()

foreach (_lib IN LISTS _ours)
    if (IS_SYMLINK "${_lib}")
        continue()
    endif ()
    _soname("${_lib}" _s)
    get_filename_component(_n "${_lib}" NAME)
    execute_process(COMMAND install_name_tool -id "@rpath/${_s}" "${_lib}" ERROR_QUIET OUTPUT_QUIET)
    foreach (_b IN LISTS _binaries)
        # Every spelling fixup_bundle may have left: the file name, or the soname.
        foreach (_old "${_n}" "${_s}")
            execute_process(COMMAND install_name_tool -change "@executable_path/../Frameworks/${_old}"
                    "@rpath/${_s}" "${_b}" ERROR_QUIET OUTPUT_QUIET)
        endforeach ()
    endforeach ()
endforeach ()

# The launcher's run-path (fixup_bundle removed the build tree's).
file(GLOB _launchers ${_exe_glob})
foreach (_l IN LISTS _launchers)
    if (NOT IS_DIRECTORY "${_l}" AND NOT IS_SYMLINK "${_l}")
        execute_process(COMMAND install_name_tool -add_rpath "@executable_path/../Frameworks" "${_l}"
                ERROR_QUIET OUTPUT_QUIET)
    endif ()
endforeach ()
