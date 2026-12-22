
find_package(Python3 REQUIRED COMPONENTS Interpreter)


function(generateClasses OUT_DIR SRCDIR TRRGET EXPORT_VAR)

    set (generator "yaml2code.py")

    # Optional 5th arg: where hand-editable _impl.cpp stubs get written.
    # Defaults to alongside the generated .ixx output if the caller doesn't opt in
    # to a committed location (see APP_UI_IMPL_DIR in AppSpecific.cmake).
    set(IMPL_DIR "${OUT_DIR}/impl")
    if (ARGN)
        list(GET ARGN 0 IMPL_DIR)
    endif ()

    # 1) Configure-time generation so CMake can glob and add sources
    file(MAKE_DIRECTORY "${OUT_DIR}")
    file(MAKE_DIRECTORY "${IMPL_DIR}")
    execute_process(
            COMMAND "${Python3_EXECUTABLE}"
            "${cmake_root}/${generator}"
            ${SHOW_QUIET_FLAG}
            ${SHOW_SIZER_INFO_FLAG}
            --scan "${SRCDIR}"
            --output "${OUT_DIR}"
            --impl-dir "${IMPL_DIR}"
            --app-target "${APP_NAME}"
            --export-var "${EXPORT_VAR}"
            WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
            RESULT_VARIABLE CONFIGURE_RESULT
            ERROR_VARIABLE OOPSIE
    )
    if (NOT CONFIGURE_RESULT EQUAL 0)
        message(FATAL_ERROR "${generator} batch generation failed at configure time : ${OOPSIE}")
    endif ()

    # 2) Build-time regeneration whenever YAML specs or the generator change
    #    We use a 'stamp' file as the known OUTPUT so Ninja/Make can track the rule.
    file(GLOB_RECURSE CLASS_DEPENDENCIES
            CONFIGURE_DEPENDS
            "${SRCDIR}/*.yaml"
            "${cmake_root}/${generator}"
    )

    set(CLASSES_STAMP "${OUT_DIR}/.generated.stamp")
    add_custom_command(
            OUTPUT "${CLASSES_STAMP}"
            BYPRODUCTS ${CLASS_FILES}
            COMMAND "${CMAKE_COMMAND}" -E make_directory "${OUT_DIR}"
            COMMAND "${CMAKE_COMMAND}" -E make_directory "${IMPL_DIR}"
            COMMAND "${Python3_EXECUTABLE}"
            "${cmake_root}/${generator}"
            --quiet ${SHOW_SIZER_INFO_FLAG}
            --scan "${SRCDIR}"
            --output "${OUT_DIR}"
            --impl-dir "${IMPL_DIR}"
            --app-target "${APP_NAME}"
            --export-var "${EXPORT_VAR}"
            COMMAND "${CMAKE_COMMAND}" -E touch "${CLASSES_STAMP}"
            DEPENDS ${CLASS_DEPENDENCIES} "${cmake_root}/${generator}"
            COMMENT "Generating ixx files from YAML specs (batch mode)"
            VERBATIM
    )

    # 3) Add generated RS.ixx to your target
    #    Do an initial glob after the configure-time generation. yaml2code.py nests output
    #    under record_sets/{rs,ui}/ and user_interface/ui/, so this must recurse.
    file(GLOB_RECURSE CLASS_FILES
            LIST_DIRECTORIES false
            "${OUT_DIR}/*Group.ixx"
            "${OUT_DIR}/*Page.ixx"
            "${OUT_DIR}/*RS.ixx"
            "${OUT_DIR}/*Wizard.ixx"
            "${OUT_DIR}/*Book.ixx"
    )

    add_custom_target(generate_classes ALL DEPENDS "${CLASSES_STAMP}")

    # Ensure your target waits for the generation step
    add_dependencies(${TRRGET} generate_classes)

    target_sources(${TRRGET}
            PUBLIC FILE_SET CXX_MODULES
            BASE_DIRS "${OUT_DIR}"
            FILES ${CLASS_FILES}
    )
    set_source_files_properties(${CLASS_FILES} PROPERTIES
            SKIP_PRECOMPILE_HEADERS ON
            CXX_SCAN_FOR_MODULES ON
    )

    # Apply the shared wx PCH to all generated files (both .ixx and _impl.cpp),
    # matching what addLibrary.cmake does for explicitly-listed modules via COMPILE_FLAGS.
    # Without this, generated files parse Core/Core.h (and other GMF headers) fresh —
    # producing a second copy of each declaration relative to imported modules compiled
    # with the PCH — causing "reference to X is ambiguous" in Clang 22.
    #
    # DIRECTORY is required: generateClasses() runs from the top-level
    # CMAKE_CURRENT_SOURCE_DIR, but source-file properties must be set in the
    # directory scope where the target was defined for the Ninja generator to pick
    # them up in the per-build-statement FLAGS (CMake 3.18+ scoped properties).
    set(_gen_pch_flags "")
    set(_gen_tgt_src_dir "")
    if ((WIN32 OR LINUX OR APPLE) AND APP_VENDOR AND CMAKE_CXX_COMPILER_ID MATCHES "Clang")
        set(_gen_pch_bin "${CMAKE_INSTALL_PREFIX}/lib/cmake/pch/${APP_VENDOR}/wx_pch.gch")
        if (EXISTS "${_gen_pch_bin}")
            set(_gen_pch_flags "-include-pch ${_gen_pch_bin}")
            if (LINUX)
                string(APPEND _gen_pch_flags " -fPIC")
            endif()
            get_target_property(_gen_tgt_src_dir ${TRRGET} SOURCE_DIR)
            if (CLASS_FILES)
                set_source_files_properties(${CLASS_FILES}
                    DIRECTORY "${_gen_tgt_src_dir}"
                    PROPERTIES COMPILE_FLAGS "${_gen_pch_flags}")
            endif()
        endif()
        unset(_gen_pch_bin)
    endif()

    target_include_directories(${TRRGET} PRIVATE "${OUT_DIR}")

    # Hand-written module implementation stubs (created by generator; existing
    # function bodies are never overwritten, only missing functions get appended)
    file(GLOB_RECURSE CLASS_IMPL_FILES
            CONFIGURE_DEPENDS
            LIST_DIRECTORIES false
            "${IMPL_DIR}/*_impl.cpp"
    )
    if (CLASS_IMPL_FILES)
        target_sources(${TRRGET} PRIVATE ${CLASS_IMPL_FILES})
        set_source_files_properties(${CLASS_IMPL_FILES} PROPERTIES
                CXX_SCAN_FOR_MODULES ON
                SKIP_PRECOMPILE_HEADERS ON
        )
        if (_gen_pch_flags)
            set_source_files_properties(${CLASS_IMPL_FILES}
                DIRECTORY "${_gen_tgt_src_dir}"
                PROPERTIES COMPILE_FLAGS "${_gen_pch_flags}")
        endif()
    endif()
    unset(_gen_pch_flags)
    unset(_gen_tgt_src_dir)

endfunction()
