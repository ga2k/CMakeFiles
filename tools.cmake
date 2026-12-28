include_guard(GLOBAL)
include(GenerateExportHeader)

set(SsngfnHHNJLKN) # Stop the text above appearing in the next docstring

# A helper that aggressively synchronizes a variable's value across
# - local scope
# - parent scope
# - process environment
# - CMake cache (with FORCE)
# Usage:
#   forceSet(<VAR_NAME> <ENV_NAME_OR_EMPTY> <VALUE> <TYPE>)
# Notes:
# - If ENV_NAME_OR_EMPTY is empty (""), the environment variable name defaults to VAR_NAME.
# - TYPE must be a valid cache type (e.g., BOOL, STRING, FILEPATH, PATH, INTERNAL).
# - This mirrors the behavior described in project docs/comments.
function(forceSet VAR_NAME ENV_NAME VALUE TYPE)
    if (NOT VAR_NAME)
        message(FATAL_ERROR "forceSet: VAR_NAME is required")
    endif ()
    if (NOT DEFINED TYPE OR TYPE STREQUAL "")
        set(TYPE STRING)
    endif ()

    # Derive environment variable name if not provided
    if (DEFINED ENV_NAME AND NOT ENV_NAME STREQUAL "")
        set(_ENV_NAME "${ENV_NAME}")
    else ()
        set(_ENV_NAME "${VAR_NAME}")
    endif ()

    # Set in local scope
    set(${VAR_NAME} "${VALUE}")

    # Set in parent scope
    if (CMAKE_CURRENT_FUNCTION)
        set(${VAR_NAME} "${VALUE}" PARENT_SCOPE)
    endif ()

    # Set in process environment
    set(ENV{${_ENV_NAME}} "${VALUE}")

    # Set in cache (force to override any prior value)
    # Provide an empty docstring per convention.
    set(${VAR_NAME} "${VALUE}" CACHE ${TYPE} "" FORCE)

    # Optional verbose trace for debugging
    if (DEFINED CMAKE_MESSAGE_LOG_LEVEL AND (CMAKE_MESSAGE_LOG_LEVEL STREQUAL "VERBOSE" OR CMAKE_MESSAGE_LOG_LEVEL STREQUAL "DEBUG"))
        message(VERBOSE "forceSet: ${VAR_NAME}='${VALUE}' (TYPE=${TYPE}) ENV{${_ENV_NAME}} updated and cache forced")
    endif ()
endfunction()

# Function to copy specified file patterns from source directories to target directory
function(copy_files_to_target_dir)
    set(options)
    set(oneValueArgs TARGET_DIR)
    set(multiValueArgs SOURCE_DIRS FILE_PATTERNS)

    cmake_parse_arguments(MV "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGV})

    if (NOT MV_TARGET_DIR)
        message(FATAL_ERROR "TARGET_DIR is required!")
    endif ()

    if (NOT MV_SOURCE_DIRS)
        message(FATAL_ERROR "At least one SOURCE_DIR is required!")
    endif ()

    if (NOT MV_FILE_PATTERNS)
        message(FATAL_ERROR "At least one FILE_PATTERN is required!")
    endif ()

    foreach (SRCDIR IN LISTS MV_SOURCE_DIRS)
        foreach (PATTERN IN LISTS MV_FILE_PATTERNS)
            file(GLOB FILES "${SRCDIR}/${PATTERN}")

            foreach (FILE IN LISTS FILES)
                get_filename_component(FILE_NAME ${FILE} NAME)
                message(STATUS "Copying ${FILE_NAME} from ${SRCDIR} to ${MV_TARGET_DIR}")

                file(MAKE_DIRECTORY ${MV_TARGET_DIR})
                file(COPY ${FILE} DESTINATION ${MV_TARGET_DIR} FOLLOW_SYMLINK_CHAIN)
            endforeach ()
        endforeach ()
    endforeach ()
endfunction()

##
######################################################################################
##
function(ReplaceInFile f old new)

    if (NOT EXISTS ${f})
        set(out_text "Missing file, not patching")
        set(truncStr "${f}")
    else ()

        string(LENGTH "${CMAKE_CURRENT_SOURCE_DIR}" sourceLength)
        math(EXPR sourceLength "${sourceLength} + 1")
        string(SUBSTRING "${f}" ${sourceLength} -1 truncStr)

        file(READ ${f} contents)
        set(count 0)
        set(posn 0)
        set(progressive ${contents})
        string(LENGTH "${old}" old_length)
        string(LENGTH "${contents}" contents_length)

        while (NOT posn EQUAL -1 AND NOT posn GREATER_EQUAL ${contents_length})
            string(FIND "${progressive}" "${old}" posn)
            if (NOT posn EQUAL -1)
                math(EXPR count "${count} + 1")
                math(EXPR posn "${posn} + ${old_length}")
                string(SUBSTRING "${progressive}" ${posn} -1 progressive)
                continue()
            endif ()
        endwhile ()

        set(already_done "")
        set(es "es")
        if (count EQUAL 0)
            set(count "No")
            set(already_done "Already done? ")
        elseif (count EQUAL 1)
            set(count "One")
            set(es "")
        endif ()
        set(out_text "${already_done}${count} patch${es} applied")
        if (NOT ${count} EQUAL 0)
            string(REPLACE "${old}" "${new}" updated_contents "${contents}")
            file(WRITE ${f} "${updated_contents}")

            if (EXISTS ${f})
                file(READ ${f} contents NEWLINE_CONSUME)
                string(FIND "${contents}" "${old}" posn)
                if (NOT posn EQUAL -1)
                    string(JOIN " " out_text "${out_text}" "but lost in")
                else ()
                    string(JOIN " " out_text "${out_text}" "to")
                endif ()
            else ()
                set(out_text "FILE MISSING AFTER PATCHING (BUG?)")
            endif ()
        endif ()
    endif ()

    string(LENGTH "${out_text}" posn_len)
    math(EXPR num_dots "42 - ${posn_len}")
    string(REPEAT "." ${num_dots} dotty)

    message("${out_text} ${dotty}... ${truncStr}")
endfunction()

##
######################################################################################
##
function(FindReplaceInFile l f old new)
    foreach (d IN LISTS l)
        set(p "${d}/${f}")
        if (EXISTS "${p}")
            ReplaceInFile("${p}" "${old}" "${new}")
            break()
        endif ()
    endforeach ()
endfunction()
##
######################################################################################
##
function(ReplaceInList listname index newvalue)
    list(REMOVE_AT ${${listname}} ${index})
    list(INSERT ${${listname}} ${index} "${newvalue}")
endfunction()
##
######################################################################################
##
function(listFrom str out)
    string(REGEX REPLACE "[ \|\,;]" ";" temp ${str})
    set(${out} "${temp}" PARENT_SCOPE)
endfunction()
##
######################################################################################
##
function(SplitAt str chr left right)
    string(FIND "${str}" "${chr}" chrIndex)
    if (${chrIndex} EQUAL -1)
        set(${left} "${str}" PARENT_SCOPE)
        unset(${right} PARENT_SCOPE)
    else ()
        set(lvar "")
        set(rvar "")
        string(SUBSTRING "${str}" 0 ${chrIndex} lvar)
        math(EXPR chrIndex "${chrIndex} + 1")
        string(SUBSTRING "${str}" ${chrIndex} -1 rvar)
        set(${left} "${lvar}" PARENT_SCOPE)
        set(${right} "${rvar}" PARENT_SCOPE)
    endif ()
endfunction()
##
######################################################################################
##
###
### Find an entry in a list and return both the entry (as a list) and it's index
### @param list_name the name of the list to search
### @param key the first word of the entry
### @param split_char what separates the key from the rest of the entry
### @param result_var the name of a variable to receive the entry minus the key and split_char
### @param index_var the name of a variable to receive the index. May be omitted if unwanted
### If key is not found, entry_var and index_var are unset
function(findInList list_name key split_char result_var)
    set(index_var ${ARGN})
    set(local ${list_name})
    list(LENGTH local length)

    #    if (${length} LESS_EQUAL 1)
    #        string(REGEX REPLACE "[ |\||\,]" ";" local ${local})
    #        list(LENGTH local length)
    #    endif ()

    if (${length} GREATER 0)
        set(index -1)
        foreach (entry IN LISTS local)
            math(EXPR index "${index} + 1")
            SplitAt("${entry}" "${split_char}" L R)
            if ("${L}" STREQUAL "${key}")
                listFrom("${R}" R)
                set(${result_var} "${R}" PARENT_SCOPE)
                if (index_var)
                    set(${index_var} ${index} PARENT_SCOPE)
                endif ()
                return()
            endif ()
        endforeach ()
    endif ()
    unset(${result_var} PARENT_SCOPE)
    if (index_var)
        unset(${index_var} PARENT_SCOPE)
    endif ()
endfunction()
########################################################################
# Looks through a list, and does a find and replace on each entry in the list
#
# Required parameters :-
#
# VAR         The NAME of the list to work on
# FINDSTR     The text to find in each entry
# REPLACESTR  The text to replace FINDSTR with
#
# Optional parameters :- None
# ##################################################################################
function(replace_substring VAR FINDSTR REPLACESTR)
    # Create an empty list to srcDir the modified elements
    set(modifiedList "")

    # Iterate over the elements of the main list
    foreach (item IN LISTS ${VAR})
        # Check if the element contains the string to remove
        string(FIND "${item}" "${FINDSTR}" removeIndex)

        # If the string to remove is found, remove it
        if (removeIndex GREATER -1)
            # Replace the substring with an empty string
            string(REPLACE "${FINDSTR}" "${REPLACESTR}" newItem "${item}")
            list(APPEND modifiedList "${newItem}")
        else ()
            # If the substring is not found, keep the original element
            list(APPEND modifiedList "${item}")
        endif ()
    endforeach ()

    set(${VAR} ${modifiedList} PARENT_SCOPE)
endfunction()

function(resolve IN OUT_NAME OUT_VALUE)

    set(${OUT_NAME} "" CACHE STRING "" FORCE)
    set(${OUT_VALUE} "" CACHE STRING "" FORCE)

    set(THIS_NAME ${IN})
    set(THIS_VALUE ${${THIS_NAME}})
    set(NEXT_NAME ${${THIS_VALUE}})

    if (NOT "${NEXT_NAME}" STREQUAL "")
        resolve(${THIS_VALUE} ${OUT_NAME} ${OUT_VALUE})
        set(END_IT_RIGHT_HERE -1)

        string(FIND "${OUT_NAME}" "\r" END_IT_HERE)
        string(FIND "${OUT_NAME}" "\n" HERE)

        if (END_IT_HERE GREATER_EQUAL 0 OR HERE GREATER_EQUAL 0)
            if (END_IT_HERE GREATER_EQUAL 0)
                math(EXPR END_IT_RIGHT_HERE "${END_IT_HERE} - 1")
            else ()
                math(EXPR END_IT_RIGHT_HERE "${HERE} - 1")
            endif ()
        endif ()
        string(SUBSTRING "${OUT_NAME}" 0 ${END_IT_RIGHT_HERE} OUT_NAME)
        return()
    endif ()

    set(END_IT_RIGHT_HERE -1)

    string(FIND "${OUT_NAME}" "\r" END_IT_HERE)
    string(FIND "${OUT_NAME}" "\n" HERE)

    if (END_IT_HERE GREATER_EQUAL 0 OR HERE GREATER_EQUAL 0)
        if (END_IT_HERE GREATER_EQUAL 0)
            math(EXPR END_IT_RIGHT_HERE "${END_IT_HERE} - 1")
        else ()
            math(EXPR END_IT_RIGHT_HERE "${HERE} - 1")
        endif ()
    endif ()
    string(SUBSTRING "${OUT_NAME}" 0 ${END_IT_RIGHT_HERE} OUT_NAME)

    set(${OUT_NAME} ${THIS_NAME} CACHE STRING "" FORCE)
    set(${OUT_VALUE} ${THIS_VALUE} CACHE STRING "" FORCE)

endfunction()

function(msg)

    set(modes
            FATAL_ERROR
            SEND_ERROR
            WARNING
            AUTHOR_WARNING
            DEPRECATION
            NOTICE
            STATUS
            VERBOSE
            DEBUG
            TRACE
            CHECK_START
            CHECK_PASS
            CHECK_FAIL
    )

    set(switches
            ALWAYS
            VERBATIM
    )
    set(options
            ${modes}
            ${switches}
    )

#    set(argn ${ARGN})
#    if (argn MATCHES "^(.*)ALWAYS(.*)$")
#        set(AA_ALWAYS ON)
#        set(argn "${CMAKE_MATCH_1}${CMAKE_MATCH_2}")
#    endif ()
#    if (argn MATCHES "^(.*)VERBATIM(.*)$")
#        set(AA_VERBATIM ON)
#        set(argn "${CMAKE_MATCH_1}${CMAKE_MATCH_2}")
#    endif ()

    cmake_parse_arguments(AA "${options}" "" "" ${ARGN})

    set(alreadyHaveOne OFF)
    foreach (mode IN LISTS modes)
        if (AA_${mode})
            if (alreadyHaveOne)
                unset(AA_${mode})
                unset(node)
            else ()
                set(alreadyHaveOne ON)
                set(node "${mode}")
            endif ()
        endif ()
    endforeach ()

    set(text "${AA_UNPARSED_ARGUMENTS}")
    if (NOT text)
        set(text " ")
    endif ()
    if (NOT AA_VERBATIM)
        resolve("${text}" dc2 text)
    endif ()

    if (APP_DEBUG OR AA_ALWAYS)
        string(REGEX REPLACE ";" " " text "${text}")
        cmake_language(EVAL CODE [=[message(${node} ${text})]=])
    endif ()

endfunction()

function(brif doIt)
    if (${doIt})
        m(${ARGV})
    endif ()
endfunction()

function(doDump)

    set(modes
            FATAL_ERROR
            SEND_ERROR
            WARNING
            AUTHOR_WARNING
            DEPRECATION
            NOTICE
            STATUS
            VERBOSE
            DEBUG
            TRACE
            CHECK_START
            CHECK_PASS
            CHECK_FAIL
    )

    set(switches
            ALWAYS
            VERBATIM
    )
    set(options
            ${modes}
            ${switches}
    )

    cmake_parse_arguments(AA "${options}" "" "" ${ARGN})

    set(alreadyHaveOne OFF)
    foreach (mode IN LISTS modes)
        if (AA_${mode})
            if (alreadyHaveOne)
                unset(AA_${mode})
                unset(${mode})
            else ()
                set(alreadyHaveOne ON)
                set(${mode} ${mode})
            endif ()
        endif ()
    endforeach ()

    list(POP_FRONT AA_UNPARSED_ARGUMENTS doDump_ITEMS doDump_TITLE)

    set(dunno)
    if (NOT DEFINED ${doDump_ITEMS})
        set(dunno "${doDump_TITLE} (not defined)")
    elseif ("${${doDump_ITEMS}}" STREQUAL "")
        set(dunno "${doDump_TITLE} (empty)")
    endif ()

    macro(mmmChocolate words)
        msg(${mode} ${words} VERBATIM)
    endmacro()

    macro(mmmmChocolate words)
        if (AA_FATAL_ERROR)
            m(FATAL_ERROR "${words}" VERBATIM)
        elseif (AA_SEND_ERROR)
            m(SEND_ERROR "${words}" VERBATIM)
        elseif (AA_WARNING)
            m(WARNING "${words}" VERBATIM)
        elseif (AA_AUTHOR_WARNING)
            m(AUTHOR_WARNING "${words}" VERBATIM)
        elseif (AA_DEPRECATION)
            m(DEPRECATION "${words}" VERBATIM)
        elseif (AA_STATUS)
            m(STATUS "${words}" VERBATIM)
        elseif (AA_VERBOSE)
            m(VERBOSE "${words}" VERBATIM)
        elseif (AA_DEBUG)
            m(DEBUG "${words}" VERBATIM)
        elseif (AA_TRACE)
            m(TRACE "${words}" VERBATIM)
        elseif (AA_CHECK_START)
            m(AA_CHECK_START "${words}" VERBATIM)
        elseif (AA_CHECK_PASS)
            m(CHECK_PASS "${words}" VERBATIM)
        elseif (AA_CHECK_FAIL)
            m(CHECK_FAIL "${words}" VERBATIM)
        else ()
            m(NOTICE "${words}" VERBATIM)
        endif ()
    endmacro()

    if (dunno)
        mmmChocolate("${dunno}")
        return()
    endif ()

    resolve(doDump_ITEMS VR VL)

    list(LENGTH ${doDump_ITEMS} length)
    if (${length} EQUAL 1)
        mmmChocolate("${doDump_TITLE} ${VL}")
        return()
    endif ()

    mmmChocolate("${doDump_TITLE}")
    list(APPEND CMAKE_MESSAGE_INDENT "  ")

    foreach (l ${VL})
        mmmChocolate("${l}")
    endforeach ()

    list(POP_BACK CMAKE_MESSAGE_INDENT)
endfunction()

# #############################################################
# Dumps a list's contents formatted nicely
#
# Required args:-
#
# LIST_NAME     The text literal to print
#
# Optional args
#
# ALWAYS        Always present the list. If set, the
# message list will ALWAYS be printed,
# as STATUS.
#
# If not present, the list may or may not
# print, accoring to CMAKE_MESSAGE_LOG_LEVEL
#
# NOTICE        Print if CMAKE_MESSAGE_LOG_LEVEL <= NOTICE
# STATUS        Print if CMAKE_MESSAGE_LOG_LEVEL <= STATUS
#         Print if CMAKE_MESSAGE_LOG_LEVEL <= DEBUG
#
# LEVEL <level> One of NOTICE, STATUS etc.
#
# LF            Print a blank line before outputting
#
# LIST          TEXT is the name of a list variable
# LISTS lists   A number of lists to dump
#
# TITLE <str>   Print this instead of "Contents of <list>"
#
# #############################################################
function(log)

    set(modes
            FATAL_ERROR
            SEND_ERROR
            WARNING
            AUTHOR_WARNING
            DEPRECATION
            NOTICE
            STATUS
            VERBOSE
            DEBUG
            TRACE
            CHECK_START
            CHECK_PASS
            CHECK_FAIL
    )

    set(switches
            ALWAYS
            LF
            LF_
            _LF
            INDENT
            OUTDENT
    )
    set(options
            ${modes}
            ${switches}
    )
    set(oneValueArgs TITLE LIST)
    set(multiValueArgs LISTS)

    set(index 0)
    list(TRANSFORM ARGN REPLACE "VARS" "LISTS")
    list(TRANSFORM ARGN REPLACE "VAR" "LIST")

    cmake_parse_arguments("AA" "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if (AA_UNPARSED_ARGUMENTS AND NOT "${AA_UNPARSED_ARGUMENTS}" STREQUAL "")
        list(APPEND AA_LISTS ${AA_UNPARSED_ARGUMENTS})
    endif ()

    if (AA_LIST AND NOT "${AA_LIST}" STREQUAL "")
        list(APPEND AA_LISTS ${AA_LIST})
        unset(AA_LIST)
    endif ()

    set(alreadyHaveOne OFF)
    foreach (mode IN LISTS modes)
        if (AA_${mode})
            if (alreadyHaveOne)
                unset(${mode})
                unset(AA_${mode})
            else ()
                set(${mode} ${mode})
                set(alreadyHaveOne ON)
            endif ()
        endif ()
    endforeach ()

    unset(LF_)
    unset(_LF)

    if (AA_LF OR AA_LF_)
        set(LF_ ON)
        unset(AA_LF_)
    endif ()

    if (AA_LF OR AA__LF)
        set(_LF ON)
        unset(AA__LF)
    endif ()

    if (AA_OUTDENT)
        list(POP_BACK CMAKE_MESSAGE_INDENT)
    endif ()

    brif(LF_)

    unset(AA_TEMP_TITLE)

    if (AA_TITLE)
        set(AA_TEMP_TITLE "${AA_TITLE}")
        set(AA_TITLE_USED "${AA_TEMP_TITLE}")
        set(AA_TITLE_USED "${AA_TEMP_TITLE} - Begin")

        msg(${mode} "${AA_TITLE_USED}")

        list(APPEND CMAKE_MESSAGE_INDENT "  ")
    endif ()

    foreach (AA_ ${AA_LISTS})
        resolve(${AA_} VVAR VVAL)
        set(AA_TITLE "Contents of $CACHE{VVAR}: ")
        doDump(${mode} ${VVAR} "${AA_TITLE}")
    endforeach ()

    if (AA_TEMP_TITLE)
        list(POP_BACK CMAKE_MESSAGE_INDENT)
        set(AA_TITLE_USED "${AA_TEMP_TITLE}")
        set(AA_TITLE_USED "${AA_TEMP_TITLE} - End")
        msg(${mode} ${AA_TITLE_USED})
    endif ()

    if (AA_INDENT)
        list(APPEND CMAKE_MESSAGE_INDENT "  ")
    endif ()

    brif(_LF)

endfunction()

function(longest)
    set(switches LEFT RIGHT CENTRE GAP QUIET)
    set(args CURRENT MIN_LENGTH PAD_CHAR TEXT LONGEST PADDED JUSTIFY)
    set(lists)

    cmake_parse_arguments("LONG" "${switches}" "${args}" "${lists}" ${ARGN})

    if (LONG_JUSTIFY)
        string(TOUPPER "${LONG_JUSTIFY}" LONG_JUSTIFY)
        if (NOT LONG_JUSTIFY STREQUAL "LEFT" AND NOT LONG_JUSTIFY STREQUAL "RIGHT" AND NOT LONG_JUSTIFY STREQUAL "CENTRE")
            if (NOT LONG_QUIET)
                msg(WARNING "longest(): JUSTIFY must be LEFT, CENTRE, or RIGHT, got '${LONG_JUSTIFY}'. Defaulted to LEFT")
            endif ()
            set(LONG_LEFT ON)
            set(LONG_CENTRE OFF)
            set(LONG_RIGHT OFF)
            set(LONG_JUSTIFY "LEFT")
        else ()
            if (LONG_JUSTIFY STREQUAL "LEFT")
                set(LONG_LEFT ON)
                set(LONG_CENTRE OFF)
                set(LONG_RIGHT OFF)
            elseif (LONG_JUSTIFY STREQUAL "CENTRE")
                set(LONG_LEFT OFF)
                set(LONG_CENTRE ON)
                set(LONG_RIGHT OFF)
            else ()
                set(LONG_LEFT OFF)
                set(LONG_CENTRE OFF)
                set(LONG_RIGHT ON)
            endif ()
        endif ()
    endif ()
    if ((LONG_LEFT AND LONG_CENTRE) OR
    (LONG_LEFT AND LONG_RIGHT) OR
    (LONG_CENTRE AND LONG_RIGHT))
        if (NOT LONG_QUIET)
            msg(WARNING "longest(): Can't have more than one of LEFT, CENTRE, or RIGHT padding. Pick one. Defaulted to LEFT")
        endif ()
        set(LONG_LEFT ON)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "LEFT")
    elseif (LONG_LEFT AND LONG_JUSTIFY AND (LONG_JUSTIFY STREQUAL "CENTRE" OR LONG_JUSTIFY STREQUAL "RIGHT"))
        if (NOT LONG_QUIET)
            msg(WARNING "longest(): Can't have both LEFT and JUSTIFY CENTRE or JUSTIFY RIGHT padding. Pick one. Defaulted to LEFT")
        endif ()
        set(LONG_LEFT ON)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "LEFT")
    elseif (LONG_CENTRE AND LONG_JUSTIFY AND (LONG_JUSTIFY STREQUAL "LEFT" OR LONG_JUSTIFY STREQUAL "RIGHT"))
        if (NOT LONG_QUIET)
            msg(WARNING "longest(): Can't have both CENTRE and JUSTIFY LEFT or JUSTIFY RIGHT padding. Pick one. Defaulted to LEFT")
        endif ()
        set(LONG_LEFT ON)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "LEFT")
    elseif (LONG_RIGHT AND LONG_JUSTIFY AND (LONG_JUSTIFY STREQUAL "LEFT" OR LONG_JUSTIFY STREQUAL "CENTRE"))
        if (NOT LONG_QUIET)
            msg(WARNING "longest(): Can't have both RIGHT and JUSTIFY LEFT or JUSTIFY CENTRE padding. Pick one. Defaulted to LEFT")
        endif ()
        set(LONG_LEFT ON)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "LEFT")
    elseif (LONG_LEFT)
        set(LONG_LEFT ON)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "LEFT")
    elseif (LONG_CENTRE)
        set(LONG_LEFT OFF)
        set(LONG_CENTRE ON)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "CENTRE")
    elseif (LONG_RIGHT)
        set(LONG_LEFT OFF)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT ON)
        set(LONG_JUSTIFY "RIGHT")
    else ()
        set(LONG_LEFT ON)
        set(LONG_CENTRE OFF)
        set(LONG_RIGHT OFF)
        set(LONG_JUSTIFY "LEFT")
    endif ()
    if (NOT DEFINED LONG_CURRENT OR LONG_CURRENT STREQUAL "")
        set(LONG_CURRENT 0)
    else ()
        if (NOT LONG_CURRENT MATCHES "^[0-9]+$")
            if (NOT LONG_QUIET)
                msg(WARNING "longest(): CURRENT must be a non-negative integer, got '${LONG_CURRENT}'")
            endif ()
            set(LONG_CURRENT 0)
        endif ()
    endif ()
    if (NOT LONG_MIN_LENGTH OR LONG_MIN_LENGTH STREQUAL "")
        set(LONG_MIN_LENGTH 0)
    else ()
        if (NOT LONG_MIN_LENGTH MATCHES "^[0-9]+$")
            if (NOT LONG_QUIET)
                msg(WARNING "longest(): MIN_LENGTH must be a non-negative integer, got '${LONG_MIN_LENGTH}'")
            endif ()
            set(LONG_MIN_LENGTH 0)
        endif ()
    endif ()
    if (NOT LONG_PAD_CHAR OR LONG_PAD_CHAR STREQUAL "")
        set(LONG_PAD_CHAR " ")
    endif ()
    if (LONG_GAP)
        if (NOT LONG_TEXT)
            set(gap ${LONG_PAD_CHAR})
        else ()
            set(gap " ")
        endif ()
    else ()
        set(gap "")
    endif ()

    string(REPEAT "${LONG_PAD_CHAR}" ${LONG_MIN_LENGTH} fixed_padding)
    if (LONG_LEFT)
        set(fixed_l_padding "")
        set(fixed_r_padding "${gap}${fixed_padding}")
    elseif (LONG_RIGHT)
        set(fixed_l_padding "${fixed_padding}${gap}")
        set(fixed_r_padding "")
    else ()
        set(fixed_l_padding "${fixed_padding}${gap}")
        set(fixed_r_padding "${gap}${fixed_padding}")
    endif ()

    if (NOT LONG_TEXT)
        set(LONG_TEXT "")
    endif ()

    string(LENGTH "${LONG_TEXT}" this_length)

    if (this_length GREATER LONG_CURRENT)
        set(new_longest ${this_length})
    else ()
        set(new_longest ${LONG_CURRENT})
    endif ()
    set(${LONG_LONGEST} ${new_longest} PARENT_SCOPE)

    math(EXPR DIFFERENCE "${new_longest} - ${this_length}")
    if (DIFFERENCE GREATER_EQUAL 0)
        if (LONG_CENTRE)
            math(EXPR lDIFF "${DIFFERENCE} / 2")
            math(EXPR rDIFF "${DIFFERENCE} - ${lDIFF}")
            string(REPEAT "${LONG_PAD_CHAR}" ${lDIFF} needed_l_padding)
            string(REPEAT "${LONG_PAD_CHAR}" ${rDIFF} needed_r_padding)
        elseif (LONG_LEFT)
            set(needed_l_padding)
            string(REPEAT "${LONG_PAD_CHAR}" ${DIFFERENCE} needed_r_padding)
        else ()
            string(REPEAT "${LONG_PAD_CHAR}" ${DIFFERENCE} needed_l_padding)
            set(needed_r_padding)
        endif ()
    else ()
        set(needed_l_padding)
        set(needed_r_padding)
    endif ()

    if (LONG_PADDED)
        #        set(needed_l_padding " NL ")
        #        set(fixed_l_padding  " FL ")
        #        set(fixed_r_padding  " FR ")
        #        set(needed_r_padding " NR ")
        set("${LONG_PADDED}" "${needed_l_padding}${fixed_l_padding}${LONG_TEXT}${fixed_r_padding}${needed_r_padding}" PARENT_SCOPE)
        #
        #        if (LONG_LEFT)
        #            set("${LONG_PADDED}" "${LONG_TEXT}${fixed_padding}${needed_padding}" PARENT_SCOPE)
        #        else ()
        #            set("${LONG_PADDED}" "${needed_padding}${fixed_padding}${LONG_TEXT}" PARENT_SCOPE)
        #        endif ()
    endif ()
endfunction()

#
# Find a library locally or installed
#
# Required args
#
# LIBNAME   Library name
#
# Optional args
#
# One of (LOCALFIRST;LOCAL;INSTALLED)
# Defaults to LOCALFIRST if omitted
#
function(find_lib LIBNAME)
    set(options LOCALFIRST LOCAL INSTALLED)
    set(oneValueArgs "")
    set(multiValueArgs "")

    cmake_parse_arguments("FIND_LIB" "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if (FIND_LIB_UNPARSED_ARGUMENTS)
        log(VAR FIND_LIB_UNPARSED_ARGUMENTS TITLE "Unrecognised arguments passed to find_lib()" LF)
        return()
    endif ()

    if (FIND_LIB_LOCALFIRST)
        log("${LIBNAME}: LOCALFIRST was defined")
    elseif (FIND_LIB_LOCAL)
        log("${LIBNAME}: LOCAL was defined")
    elseif (FIND_LIB_INSTALLED)
        log("${LIBNAME}: INSTALLED was defined")
    else ()
        log("${LIBNAME}: None of LOCALFIRST, LOCAL, INSTALLED were defined, defaulting to LOCALFIRST")
        set(FIND_LIB_LOCALFIRST TRUE)
    endif ()

    unset(${LIBNAME}_FOUND)

    if (FIND_LIB_LOCAL)
        log("Looking for ${LIBNAME} locally only...")
        find_package(${LIBNAME} PATHS "${STAGED_DIR}/${CMAKE_INSTALL_LIBDIR}/cmake" NO_DEFAULT_PATH REQUIRED)
        return()
    elseif (FIND_LIB_LOCALFIRST)
        log("Looking for ${LIBNAME} locally first...")
        find_package(${LIBNAME} PATHS "${STAGED_DIR}/${CMAKE_INSTALL_LIBDIR}/cmake" NO_DEFAULT_PATH)

        if (${LIBNAME}_FOUND)
            log(TITLE "Found OK")
            return()
        else ()
            log("Looking for ${LIBNAME} installed...")
            find_package(${LIBNAME} REQUIRED)
        endif ()
    else ()
        log("Looking for ${LIBNAME} installed...")
        find_package(${LIBNAME} REQUIRED)
    endif ()
endfunction()

# ##########################################################
# getVariant()      find library extended name for the
# current combination of
# CMAKE_BUILD_TYPE and BUILD_SHARED_LIBS
#
# Required parameters - (none)
# Optional parameters -
#
# [OUT] <var> receives the value (empty, -s, -d or -sd)
# The OUT keyword may be omitted if you want.
#
# SHARE <var> receives the share value (s or empty)
# <var> receives the debug value (d or empty)
#
# QUIET       Don't halt on parameter parsing error,
# just return with getVariant_value_ERROR
# true
#
# ##########################################################
function(getVariant)
    set(options QUIET)
    set(oneValueArgs "OUT;SHARE;DEBUG")
    set(multiValueArgs "")

    cmake_parse_arguments("GV" "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if (GV_UNPARSED_ARGUMENTS)
        if (NOT DEFINED GV_OUT)
            set(GV_OUT ${GV_UNPARSED_ARGUMENTS})
        else ()
            if (GV_QUIET EQUAL FALSE)
                dump(GV_UNPARSED_ARGUMENTS TITLE "Unrecognised arguments passed to GV_value()" LF ALWAYS FATAL_ERROR)
            endif ()

            set(getVariant_ERROR TRUE PARENT_SCOPE)
            return()
        endif ()
    endif ()

    if (NOT DEFINED GV_OUT)
        if (GV_QUIET EQUAL FALSE)
            dump(GV_UNPARSED_ARGUMENTS TITLE "Missing OUT variable in call to GV_value()" LF ALWAYS FATAL_ERROR)
        endif ()

        set(getVariant_ERROR TRUE PARENT_SCOPE)
        return()
    endif ()

    unset(getVariant_ERROR PARENT_SCOPE)

    unset(_buildTail)
    unset(_shareTail)
    unset(_debugTail)

    if (BUILD_SHARED_LIBS)
        set(_shareTail "s")
    else ()
        set(_shareTail "")
    endif ()

    if (GV_SHARE)
        set(${GV_SHARE} ${_shareTail} PARENT_SCOPE)
    endif ()

    if (${CMAKE_BUILD_TYPE} STREQUAL Debug)
        set(_debugTail "d")
    else ()
        set(_debugTail "")
    endif ()

    if (GV_DEBUG)
        set(${GV_DEBUG} ${_debugTail} PARENT_SCOPE)
    endif ()

    string(APPEND _buildTail ${_shareTail} ${_debugTail})

    if (NOT ${_buildTail} STREQUAL "")
        string(PREPEND _buildTail "-")
    endif ()

    if (GV_OUT)
        set(${GV_OUT} ${_buildTail} PARENT_SCOPE)
    endif ()
endfunction()

# Get the on-disk name for a given library
#
# Works on Mac/Linux/Windows
#
# Required args
#
# NAME                      The name of a library
# RECEIVING_VARIABLE_NAME   The name of a variable
# to hold the output.
# Optional args
#
# NOEXT                     Do not add the extension
# to the output. Good for
# rm ${VAR}*
function(library_name NAME RECEIVING_VARIABLE_NAME)
    set(options NOEXT)
    set(oneValueArgs TITLE)
    set(multiValueArgs LISTS)

    cmake_parse_arguments(LN "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if (LN_UNPARSED_ARGUMENTS)
        dump(LN_UNPARSED_ARGUMENTS TITLE "Unrecognised arguments passed to library_name()" LF ALWAYS FATAL_ERROR)
        return()
    endif ()

    getVariant(OUT variantType)

    # Determine library extension based on platform and library type
    if (LN_NOEXT)
        set(library_extension "")
    else ()
        if (WIN32)
            if (${LINK_TYPE_UC} STREQUAL "SHARED")
                set(library_extension ".dll")
            else ()
                set(library_extension ".lib")
            endif ()
        elseif (APPLE)
            if (${LINK_TYPE_UC} STREQUAL "SHARED")
                set(library_extension ".dynlib")
            else ()
                set(library_extension ".a")
            endif ()
        elseif (UNIX)
            if (${LINK_TYPE_UC} STREQUAL "SHARED")
                set(library_extension ".so")
            else ()
                set(library_extension ".a")
            endif ()
        else ()
            message(FATAL_ERROR "Unsupported platform")
        endif ()
    endif ()

    # Construct library name
    set(${RECEIVING_VARIABLE_NAME} "${CMAKE_${LINK_TYPE_UC}_LIBRARY_PREFIX}${NAME}${variantType}${library_extension}" PARENT_SCOPE)
endfunction()

# ##################################################################
# stringify_list(IN OUT SEP)
#
# Generate a list of quoted strings, separated by the SEP character
#
# Required args
#
# IN        The NAME of the list to work on
# OUT       The NAME of the list to receive the output
# SEP       The value to terminate each string with, like a comma
#           or a semi-colon.
# CR        TRUE if each element separated by CR
#           FALSE if not
# Q         TRUE if each element is surrounded by quotes
#           FALSE if not
# ##################################################################
function(stringify_list IN OUT SEP CR Q)
    if (Q)
        set(Q "\"")
    else ()
        set(Q "")
    endif ()

    resolve(${IN} vName vVal)

    if (CR)
        string(REPLACE ";" "${Q}${SEP}\n${Q}" TEMP "${vVal}")
    else ()
        string(REPLACE ";" "${Q}${SEP}${Q} " TEMP "${vVal}")
    endif ()

    set(${OUT} "${Q}${TEMP}${Q}" PARENT_SCOPE)
endfunction()

# ##################################################################
# configure_stringify(IN OUT [LIST [LIST [... [LIST]]]])
#
# Generate a vscode c_cpp_properties.json file
#
# Required args
#
# IN        The name of the template file with @placeholders@
# OUT       The name of the destination file to hold the output.
#
# Optional args
#
# LIST      Zero or more lists that need to be stringified before
#           the output can be generated. The list will be
#           stringified to a text string called <LIST>_VALUES,
#           so make sure you use THAT name in the template.
# ##################################################################
function(configure_stringify)
    set(FLAGS CR NOCR QUOTES NOQUOTES)
    set(SINGLE_ARGS IN SOURCE OUT DESTINATION SEP LIST)
    set(MULTI_ARGS LISTS)

    cmake_parse_arguments(A_CS "${FLAGS}" "${SINGLE_ARGS}" "${MULTI_ARGS}" ${ARGN})

    if (A_CS_UNPARSED_ARGUMENTS AND NOT A_CS_IN AND NOT A_CS_SOURCE)
        list(POP_FRONT A_CS_UNPARSED_ARGUMENTS A_CS_IN)
    endif ()

    if (A_CS_UNPARSED_ARGUMENTS AND NOT A_CS_OUT AND NOT A_CS_DESTINATION)
        list(POP_FRONT A_CS_UNPARSED_ARGUMENTS A_CS_OUT)
    endif ()

    if (A_CS_LIST)
        list(PREPEND A_CS_LISTS ${A_CS_LIST})
        unset(A_CS_LIST)
    endif ()

    if (A_CS_UNPARSED_ARGUMENTS)
        list(APPEND A_CS_LISTS ${A_CS_UNPARSED_ARGUMENTS})
        unset(A_CS_UNPARSED_ARGUMENTS)
    endif ()

    if (A_CS_SEP)
        set(A_CS_SEP "${A_CS_SEP}")
    else ()
        set(A_CS_SEP ",")
    endif ()

    if (A_CS_CR)
        set(A_CS_CR true)
        set(A_CS_NOCR false)
    elseif (A_CS_NOCR)
        set(A_CS_CR false)
        set(A_CS_NOCR true)
    else ()
        set(A_CS_CR true)
        set(A_CS_NOCR false)
    endif ()

    if (A_CS_QUOTES)
        set(A_CS_QUOTES true)
        set(A_CS_NOQUOTES false)
    elseif (A_CS_NOQUOTES)
        set(A_CS_QUOTES false)
        set(A_CS_NOQUOTES true)
    else ()
        set(A_CS_QUOTES true)
        set(A_CS_NOQUOTES false)
    endif ()

    if (NOT A_CS_IN)
        if (A_CS_SOURCE)
            set(A_CS_IN ${A_CS_SOURCE})
            unset(A_CS_SOURCE)
        else ()
            log(FATAL_ERROR TITLE "Missing parameter" "IN or SOURCE missing")
        endif ()
    endif ()

    if (NOT A_CS_OUT)
        if (A_CS_DESTINATION)
            set(A_CS_OUT ${A_CS_DESTINATION})
            unset(A_CS_DESTINATION)
        else ()
            log(FATAL_ERROR TITLE "Missing parameter" "OUT or DESTINATION missing")
        endif ()
    endif ()

    foreach (aList ${A_CS_LISTS})
        list(LENGTH ${${aList}} PriorLen)
        list(REMOVE_DUPLICATES ${${aList}})
        list(LENGTH ${${aList}} AfterLen)
        log(LISTS PriorLen AfterLen TITLE "${aList} size before and after duplicates removed")
        set(REPLACEMENT ${aList}_VALUES)
        stringify_list(${${aList}} REPLACEMENT "${A_CS_SEP}" ${A_CS_CR} ${A_CS_QUOTES})
        set(${aList}_VALUES ${REPLACEMENT})
    endforeach ()

    string(REPLACE "%%" "\n" COPYRIGHT_NOTICE_RAW "$CACHE{COPYRIGHT}")
    string(REPLACE "@TPL_COPYRIGHT_YEAR@" "${COPYRIGHT_YEAR}" COPYRIGHT_NOTICE ${COPYRIGHT_NOTICE_RAW})

    string(TIMESTAMP TPL_CURRENT_YEAR "%Y")

    if (${TPL_CURRENT_YEAR} STREQUAL "${COPYRIGHT_YEAR}")
        set(TPL_CURRENT_YEAR "")
    else ()
        set(TPL_CURRENT_YEAR "-${TPL_CURRENT_YEAR}")
    endif ()

    string(REPLACE "@TPL_CURRENT_YEAR@" "${TPL_CURRENT_YEAR}" COPYRIGHT_NOTICE ${COPYRIGHT_NOTICE})

    string(TIMESTAMP TPL_CURRENT_DATE "%Y-%m-%d")
    string(REPLACE "@TPL_CURRENT_DATE@" ${TPL_CURRENT_DATE} COPYRIGHT_NOTICE ${COPYRIGHT_NOTICE})

    configure_file(${A_CS_IN} ${A_CS_OUT} @ONLY)
endfunction()

## @brief
##
##  Clear all local and parent variables named in PARAM_TARGET and force the
##  CACHE variable of the same name to exist and contain the value of the
##  variable named in PARAM_VAR. If the variable named in PARAM_VAR doesn't
##  exist, or we were passed the empty value "", the value of the CACHE
##  variable named in PARAM_TARGET is set to the value PARAM_VALUE.
##
##   The CACHE variable will have the type supplied in TYPE
##
## @param PARAM_TARGET holds the NAME of the variable to action
## @param PARAM_VAR holds the NAME of the variable which might hold our value.
##           It may be the empty string "" to tell us to just set the default.
## @param PARAM_VALUE holds the value to use if VAR doesn't exist or is ""
## @param PARAM_TYPE is the type of CACHE variable to create (STRING, BOOL, FILEPATH, etc)
macro(forceUnset PARAM_TARGET)
    unset(${PARAM_TARGET})
    if (CMAKE_CURRENT_FUNCTION)
        unset(${PARAM_TARGET} PARENT_SCOPE)
    endif ()
    unset(${PARAM_TARGET} CACHE)
endmacro()
macro(forceSet PARAM_TARGET PARAM_VAR PARAM_VALUE PARAM_TYPE)

    forceUnset(${PARAM_TARGET})

    if (NOT "${PARAM_VAR}" STREQUAL "" AND DEFINED ${PARAM_VAR})
        set(${PARAM_TARGET} "${${PARAM_VAR}}" CACHE ${PARAM_TYPE} "Please don't change" FORCE)
        set(${PARAM_TARGET} "${${PARAM_VAR}}")
        if (CMAKE_CURRENT_FUNCTION)
            set(${PARAM_TARGET} "${${PARAM_VAR}}" PARENT_SCOPE)
        endif ()
    else ()
        set(${PARAM_TARGET} "${PARAM_VALUE}" CACHE ${PARAM_TYPE} "Please don't change" FORCE)
        set(${PARAM_TARGET} "${PARAM_VALUE}")
        if (CMAKE_CURRENT_FUNCTION)
            set(${PARAM_TARGET} "${PARAM_VALUE}" PARENT_SCOPE)
        endif ()
    endif ()

    unset(PARAM_TARGET)
    unset(PARAM_VAR)
    unset(PARAM_VALUE)
    unset(PARAM_TYPE)
endmacro()

macro(generateExportHeader)
    set(FLAGS "")
    set(SINGLE_ARGS "TARGET;FILE_SET;DESTDIR;BASE_DIR")
    set(MULTI_ARGS "")

    cmake_parse_arguments(A_GEH "${FLAGS}" "${SINGLE_ARGS}" "${MULTI_ARGS}" ${ARGN})

    if (NOT A_GEH_TARGET)
        message(FATAL_ERROR "TARGET missing for generateExportHeader")
    else ()
        set(_target ${A_GEH_TARGET})
        string(TOLOWER "${_target}" _targetlc)
    endif ()

    if (NOT A_GEH_FILE_SET)
        set(A_GEH_FILE_SET HEADERS)
    endif ()

    if (NOT A_GEH_DESTDIR)
        set(A_GEH_DESTDIR "${CMAKE_SOURCE_DIR}/${_target}/include/${_target}")
        message(AUTHOR_WARNING "Setting A_GEH_DESTDIR to '${A_GEH_DESTDIR}'")
    endif ()

    get_filename_component(A_GEH_DESTDIR "${A_GEH_DESTDIR}" ABSOLUTE)

    set(_generated_export_header "${A_GEH_DESTDIR}/${_targetlc}_export.h")

    file(MAKE_DIRECTORY "${A_GEH_DESTDIR}")

    # Before generate_export_header
    set(_saved_scan_for_modules ${CMAKE_CXX_SCAN_FOR_MODULES})
    set(CMAKE_CXX_SCAN_FOR_MODULES OFF)
    generate_export_header(${_target} EXPORT_FILE_NAME "${_generated_export_header}")
    set(CMAKE_CXX_SCAN_FOR_MODULES ${_saved_scan_for_modules})

    # Included as "<target>/<target>_export.h": the folder above DESTDIR is the include (and install) root.
    get_filename_component(_export_base_dir "${A_GEH_DESTDIR}" DIRECTORY)
    target_sources(${_target}
            PUBLIC
            FILE_SET ${A_GEH_FILE_SET}
            TYPE HEADERS
            BASE_DIRS $<BUILD_INTERFACE:${_export_base_dir}>
            FILES ${_generated_export_header})
    target_include_directories(${_target} BEFORE PUBLIC $<BUILD_INTERFACE:${_export_base_dir}>)

endmacro()

function(newestFile IN_LIST IGNORE_EXISTENCE OUT_LIST)
    set(working_list "")
    set(sorted_list "")

    log(TITLE "Provided list" LISTS IN_LIST)

    # 1. Filter only existing files
    foreach (file IN LISTS IN_LIST)
        if (EXISTS "${file}" OR IGNORE_EXISTENCE)
            list(APPEND working_list "${file}")
        endif ()
    endforeach ()
    log(TITLE "Working list" LISTS working_list)

    # 2. Selection sort by timestamp
    while (working_list)
        list(GET working_list 0 newest)

        foreach (current_file IN LISTS working_list)

            # If current_file is newer than our current 'newest', update 'newest'
            if ("${current_file}" IS_NEWER_THAN "${newest}" AND
                    "${newest}" IS_NEWER_THAN "${current_file}")
                set(newest "${newest}")
            elseif ("${newest}" IS_NEWER_THAN "${current_file}")
                set(newest "${newest}")
            elseif ("${current_file}" IS_NEWER_THAN "${newest}")
                set(newest "${current_file}")
            endif ()
        endforeach ()

        list(APPEND sorted_list "${newest}")
        list(REMOVE_ITEM working_list "${newest}")
    endwhile ()

    log(TITLE "Sorted by date order" LISTS sorted_list)
    set(${OUT_LIST} "${sorted_list}" PARENT_SCOPE)
endfunction()
##
########
##
function(replaceFile target patchList)

    if(NOT DEFINED BOLD)
        string(ASCII 27 ESC)
        set(BOLD "${ESC}[1m")
        set(RED "${ESC}[31m${BOLD}")
        set(GREEN "${ESC}[32m${BOLD}")
        set(ORANGE "${ESC}[33m")
        set(YELLOW "${ESC}[33m${BOLD}")
        set(NC "${ESC}[0m")
    endif ()

    unset(visited)

    msg(" ")
    set(any_errored OFF)
    set(errored OFF)
    set(error_msg)

    msg(CHECK_START "Replacing files for target ${YELLOW}${target}${NC}")
    list(APPEND CMAKE_MESSAGE_INDENT "\t")

    if (${target}_ALREADY_FOUND)
        list(POP_BACK CMAKE_MESSAGE_INDENT)
        msg(CHECK_PASS "Not required for ${BOLD}imported libraries${NC}")
        return()
    endif ()

    foreach (patch IN LISTS patchList)

        set(errored OFF)
        set(error_msg)

        SplitAt("${patch}" "|" patchBranch externalTrunk)

        msg(CHECK_START "Replacement pattern is ${YELLOW}${patchBranch}${NC}")
        list(APPEND CMAKE_MESSAGE_INDENT "\t")

        string(LENGTH "${externalTrunk}" etLength)
        math(EXPR etLastCharOffset "${etLength} - 1")
        string(SUBSTRING "${externalTrunk}" ${etLastCharOffset} -1 etLastChar)
        set(etIsAbsolute OFF)
        if ("${etLastChar}" STREQUAL "/")
            set(etIsAbsolute ON)
        endif ()

        set(from_path "${cmake_root}/patches/${patchBranch}")
        if (EXISTS "${from_path}" AND NOT IS_DIRECTORY "${from_path}")
            get_filename_component(actual_from_path "${from_path}" DIRECTORY)
            get_filename_component(file_pattern "${from_path}" NAME)

            set(final_part "${file_pattern}")
            set(from_path "${actual_from_path}")

            string(LENGTH "${file_pattern}" fn_len)
            string(LENGTH "${patchBranch}" path_len)
            math(EXPR path_len "${path_len} - ${fn_len} - 1")

            string(SUBSTRING "${patchBranch}" 0 ${path_len} patchBranch)
        elseif (EXISTS "${from_path}")
            get_filename_component(final_part "${from_path}" NAME)
            set(file_pattern "*")
        endif ()

        if (EXISTS ${from_path})
            file(GLOB_RECURSE override_files RELATIVE "${from_path}" "${from_path}/${file_pattern}")
            if (etIsAbsolute)
                get_filename_component(to_path "${externalTrunk}" ABSOLUTE)
            else ()
                get_filename_component(to_path "${externalTrunk}/../${patchBranch}" ABSOLUTE)
            endif ()

            foreach (file_rel_path IN LISTS override_files)

                set(errored OFF)
                set(error_msg)

                # Skip this file if it is a check file
                get_filename_component(extn "${file_rel_path}" LAST_EXT)
                if ("${extn}" STREQUAL ".check")
                    # We obviously won't patch this ?? ...
                    continue()
                endif ()

                if (etIsAbsolute)
                    get_filename_component(true_file_rel_path "${file_rel_path}" NAME)
                else ()
                    set(true_file_rel_path "${file_rel_path}")
                endif ()
                msg(CHECK_START "${BOLD}Replacing${NC} ${file_rel_path}")
                list(APPEND CMAKE_MESSAGE_INDENT "\t")

                set(override_file_path "${from_path}/${file_rel_path}")
                set(system_file_path "${to_path}/${true_file_rel_path}")

                msg(" overwriting ${system_file_path}")
                msg("        with ${override_file_path}")

                if (EXISTS "${system_file_path}")

                    # See if we are attempting to patch again.
                    # visited[Override_1,System_1,Override_2,System_2,...,Override_n,System_n]

                    list(FIND visited "${override_file_path}" patchIndex)
                    list(FIND visited "${system_file_path}" sourceIndex)

                    if (visited)
                        if (${patchIndex} GREATER_EQUAL 0)
                            math(EXPR six "${patchIndex} + 1")
                            list(GET visited ${six} destination)
                        endif ()

                        if (${sourceIndex} GREATER 0)
                            math(EXPR pix "${sourceIndex} - 1")
                            list(GET visited ${pix} source)
                        endif ()

                        if ("${source}" STREQUAL "${override_file_path}" AND "${destination}" STREQUAL "${system_file_path}")
                            set(error_msg "Replaced in previous iteration of loop")
                        elseif ("${source}" STREQUAL "${override_file_path}" AND NOT "${destination}" STREQUAL "${system_file_path}")
                            set(errored ON)
                            set(error_msg "source file has been used to replace ${destination}")
                        elseif (NOT "${source}" STREQUAL "${override_file_path}" AND "${destination}" STREQUAL "${system_file_path}")
                            set(errored ON)
                            set(error_msg "destination has already been replaced by ${source}")
                        endif ()
                    endif ()

                    if (NOT error_msg)

                        # save the details of this visit.

                        list(APPEND visited "${override_file_path}" "${system_file_path}")

                        # is there a check file?
                        set(check_file_path "${override_file_path}.check")
                        if (EXISTS "${check_file_path}")
                            file(READ "${check_file_path}" check_contents)
                            file(READ "${override_file_path}" override_contents)
                            file(READ "${system_file_path}" source_contents)

                            # ensure they are the same
                            if (NOT "${check_contents}" STREQUAL "${source_contents}")

                                #  see if it has already been patched
                                if ("${source_contents}" STREQUAL "${override_contents}")
                                    set(error_msg "Replacement has already been made.")
                                    set(errored OFF)
                                elseif (NOT "${check_contents}" STREQUAL "${source_contents}")
                                    set(error_msg "Original destination file differs from expected. Replacement aborted.")
                                    set(errored ON)
                                endif ()
                            endif ()
                        endif ()
                    endif ()

                    if (NOT error_msg)
                        file(COPY_FILE "${override_file_path}" "${system_file_path}")
                    endif ()

                else ()
                    set(errored ON)
                    set(error_msg "destination file doesn't exist.")
                endif ()

                list(POP_BACK CMAKE_MESSAGE_INDENT)

                if (errored)
                    msg(CHECK_FAIL "${RED}[FAILED]${NC} ${BOLD}${error_msg}${NC}")
                    set(any_errored ON)
                    set(errored OFF)
                    set(error_msg)
                else ()
                    msg(CHECK_PASS "${GREEN}${error_msg}${NC}")
                endif ()

            endforeach ()
        else ()
            msg("${RED}[FAILED]${NC} ${from_path} doesn't exist.")
            set(any_errored ON)
        endif ()

        list(POP_BACK CMAKE_MESSAGE_INDENT)
        if(any_errored)
            msg(CHECK_FAIL "${RED}[FAILED]${NC}")
        else ()
            msg(CHECK_PASS "${GREEN}OK.${NC}")
        endif ()

    endforeach ()

    list(POP_BACK CMAKE_MESSAGE_INDENT)
    if (any_errored)
        msg(CHECK_FAIL "${ORANGE}[FAILED] Some patches failed.${NC}")
    else ()
        msg(CHECK_PASS "${GREEN}OK.${NC}")
    endif ()

endfunction()

function(replaceFiles target patchList)

    if(NOT DEFINED BOLD)
        string(ASCII 27 ESC)
        set(BOLD "${ESC}[1m")
        set(RED "${ESC}[31m${BOLD}")
        set(GREEN "${ESC}[32m${BOLD}")
        set(ORANGE "${ESC}[33m")
        set(YELLOW "${ESC}[33m${BOLD}")
        set(NC "${ESC}[0m")
    endif ()

    # Format of each entry in patchList
    # patch_descriptor | source_descriptor
    #
    # patch_descriptor:
    #
    #       Note: "${cmake_root}/patches/" is prepended to every patch_descriptor before further processing
    #
    #   ${target}/folder            The patch source dir will be - each leaf file in
    #                               "${cmake_root}/patches/${target}/folder/*"
    #                               Each variable "LEAF" will be set to the path to the leaf AFTER the specified path.
    #                               ie the resolved value of the assumed "*" in ${target}/folder/*
    #
    #   ${target}/folder/file.h     The variable LEAF will be set to "file.h"
    #
    # source_descriptor:
    #
    #       Note: "${sourceDir}" is the true source dir for this target (usually "${EXTERNALS_DIR}/${target}-build")
    #
    #   ${source_dir}/some/path     The value ${LEAF} will appended to the supplied path
    #
    # If the literal token "LEAF" appears in source_descriptor, it is replaced in-place.
    # Otherwise, LEAF is appended to source_descriptor.
    #
    # =================================================================================================================
    # Examples  Let ${sourceDir}  be ~/dev/MyProject/external/${target}-build)
    #
    #   ~/dev/MyProject/cmake/patches
    #   ├── magic-enum
    #   │   └── include
    #   │       └── magic_enum
    #   │           └── algorithms.hpp
    #   └── wxWidgets
    #       ├── include
    #       │   └── wx
    #       │        └── deps.h
    #       ├── lib
    #       │   └── wx
    #       │       └── include
    #       │           └── wxqt-unicode-3.3
    #       └── src
    #           └── qt
    #               └── utils.cpp
    #
    # Let target be "magic-enum"
    #
    # ${target} | ${sourceDir}
    #
    # patch_descriptor will effectively be ${target}/*
    # LEAF will be set to "include/magic_enum/algorithms.hpp" by file system inspection
    # source_descriptor will effectively be ${sourceDir}/${LEAF}
    #
    # Let target be "wxWidgets"
    #
    # ${target}/include | ${sourceDir}/include
    #
    # patch_descriptor will effectively be ${target}/include/*
    # LEAF will be "wx/deps.h" by file system inspection
    # source_descriptor will effectively be ${sourceDir}/include/${LEAF}
    #
    # ${target}/lib/wx/include/wxqt-unicode-3.3/include/wx/setup.h | ${sourceDir}/include/wx-3.3/wx
    #
    # patch_descriptor will effectively be ${target}/lib/wx/include/wxqt-unicode-3.3/include/wx/setup.h
    # LEAF will be "setup.h" by path extraction
    # source_descriptor will effectively be ${sourceDir}/include/wx-3.3/wx/setup.h

    unset(visited)

    msg(" ")
    set(any_errored OFF)
    set(errored OFF)
    set(error_msg)

    msg(CHECK_START "Replacing files for target ${YELLOW}${target}${NC}")
    list(APPEND CMAKE_MESSAGE_INDENT "\t")

    if (${target}_ALREADY_FOUND)
        list(POP_BACK CMAKE_MESSAGE_INDENT)
        msg(CHECK_PASS "Not required for ${BOLD}imported libraries${NC}")
        return()
    endif ()

    foreach (patch IN LISTS patchList)

        set(errored OFF)
        set(error_msg)

        SplitAt("${patch}" "|" patchBranch externalTrunk)

        if (NOT patchBranch OR NOT externalTrunk)
            msg(CHECK_FAIL "${RED}[FAILED]${NC} Invalid patch descriptor '${patch}'")
            set(any_errored ON)
            continue()
        endif ()

        msg(CHECK_START "Replacement pattern is ${YELLOW}${patchBranch}${NC}")
        list(APPEND CMAKE_MESSAGE_INDENT "\t")

        set(patch_path "${cmake_root}/patches/${patchBranch}")
        unset(from_path)
        unset(file_pattern)
        set(single_file_mode OFF)

        if (EXISTS "${patch_path}" AND NOT IS_DIRECTORY "${patch_path}")
            get_filename_component(from_path "${patch_path}" DIRECTORY)
            get_filename_component(file_pattern "${patch_path}" NAME)
            set(single_file_mode ON)
        elseif (EXISTS "${patch_path}" AND IS_DIRECTORY "${patch_path}")
            set(from_path "${patch_path}")
            set(file_pattern "*")
        else ()
            msg("${RED}[FAILED]${NC} ${patch_path} doesn't exist.")
            set(any_errored ON)
            list(POP_BACK CMAKE_MESSAGE_INDENT)
            if(any_errored)
                msg(CHECK_FAIL "${RED}[FAILED]${NC}")
            else ()
                msg(CHECK_PASS "${GREEN}OK.${NC}")
            endif ()
            continue()
        endif ()

        unset(override_files)
        if (single_file_mode)
            list(APPEND override_files "${file_pattern}")
        else ()
            file(GLOB_RECURSE override_files RELATIVE "${from_path}" "${from_path}/${file_pattern}")
        endif ()

        unset(any_errored_this_patch)

        foreach (file_rel_path IN LISTS override_files)

            set(errored OFF)
            set(error_msg)
            unset(source)
            unset(destination)


            get_filename_component(extn "${file_rel_path}" LAST_EXT)
            if ("${extn}" STREQUAL ".check")
                continue()
            endif ()

            if (single_file_mode)
                get_filename_component(leaf "${file_rel_path}" NAME)
            else ()
                set(leaf "${file_rel_path}")
            endif ()

            if ("${externalTrunk}" MATCHES "(^|/)LEAF($|/)")
                string(REPLACE "LEAF" "${leaf}" system_file_path "${externalTrunk}")
            else ()
                string(REGEX REPLACE "/$" "" destination_base "${externalTrunk}")
                set(system_file_path "${destination_base}/${leaf}")
            endif ()

            get_filename_component(system_file_path "${system_file_path}" ABSOLUTE)
            set(override_file_path "${from_path}/${file_rel_path}")

            msg(CHECK_START "${BOLD}Replacing${NC} ${file_rel_path}")
            list(APPEND CMAKE_MESSAGE_INDENT "\t")

            msg(" overwriting ${system_file_path}")
            msg("        with ${override_file_path}")

            if (EXISTS "${system_file_path}")

                # See if we are attempting to patch again.
                # visited[Override_1,System_1,Override_2,System_2,...,Override_n,System_n]

                list(FIND visited "${override_file_path}" patchIndex)
                list(FIND visited "${system_file_path}" sourceIndex)

                if (visited)
                    if (${patchIndex} GREATER_EQUAL 0)
                        math(EXPR six "${patchIndex} + 1")
                        list(GET visited ${six} destination)
                    endif ()

                    if (${sourceIndex} GREATER 0)
                        math(EXPR pix "${sourceIndex} - 1")
                        list(GET visited ${pix} source)
                    endif ()

                    if ("${source}" STREQUAL "${override_file_path}" AND "${destination}" STREQUAL "${system_file_path}")
                        set(errored OFF)
                        set(error_msg "Replaced in previous iteration of loop")
                    elseif ("${source}" STREQUAL "${override_file_path}" AND NOT "${destination}" STREQUAL "${system_file_path}")
                        set(errored ON)
                        set(any_errored_this_patch ON)
                        set(error_msg "source file has been used to replace ${destination}")
                    elseif (NOT "${source}" STREQUAL "${override_file_path}" AND "${destination}" STREQUAL "${system_file_path}")
                        set(errored ON)
                        set(any_errored_this_patch ON)
                        set(error_msg "destination has already been replaced by ${source}")
                    endif ()
                endif ()

                if (NOT error_msg)

                    list(APPEND visited "${override_file_path}" "${system_file_path}")

                    set(check_file_path "${override_file_path}.check")
                    if (EXISTS "${check_file_path}")
                        file(READ "${check_file_path}" check_contents)
                        file(READ "${override_file_path}" override_contents)
                        file(READ "${system_file_path}" source_contents)

                        if (NOT "${check_contents}" STREQUAL "${source_contents}")
                            if ("${source_contents}" STREQUAL "${override_contents}")
                                set(error_msg "Replacement has already been made.")
                                set(errored OFF)
                            else ()
                                set(error_msg "Original destination file differs from expected. Replacement aborted.")
                                set(errored ON)
                            endif ()
                        endif ()
                    endif ()
                endif ()

                if (NOT error_msg)
                    file(COPY_FILE "${override_file_path}" "${system_file_path}")
                endif ()

            else ()
                set(errored ON)
                set(error_msg "destination file doesn't exist.")
            endif ()

            list(POP_BACK CMAKE_MESSAGE_INDENT)

            if (errored)
                set(any_errored_this_patch ON)

                msg(CHECK_FAIL "${RED}[FAILED]${NC} ${BOLD}${error_msg}${NC}")
                set(any_errored ON)
                set(errored OFF)
                set(error_msg)
            else ()
                if (NOT error_msg)
                    set(temp_error_msg "OK.")
                else ()
                    set(temp_error_msg "${error_msg}")
                endif ()
                msg(CHECK_PASS "${GREEN}${temp_error_msg}${NC}")
            endif ()

        endforeach ()

        list(POP_BACK CMAKE_MESSAGE_INDENT)
        if(any_errored_this_patch)
            msg(CHECK_FAIL "${RED}[FAILED]${NC}")
        else ()
            msg(CHECK_PASS "${GREEN}OK.${NC}")
        endif ()

    endforeach ()

    list(POP_BACK CMAKE_MESSAGE_INDENT)
    if (any_errored)
        msg(CHECK_FAIL "${BOLD}${MAGENTA}[FAILED] Some patches failed.${NC}")
    else ()
        msg(CHECK_PASS "${GREEN}OK.${NC}")
    endif ()

endfunction()

function(inc var)
    set(_ ${${var}})
    math(EXPR _ "${_} + 1")
    set(${var} ${_} PARENT_SCOPE)
endfunction()
function(dec var)
    set(_ ${${var}})
    math(EXPR _ "${_} - 1")
    set(${var} ${_} PARENT_SCOPE)
endfunction()

function(fittest)

    set(flags ADD_ALWAYS)
    set(options PACKAGE FILENAME OUTPUT SOURCE_DIR STAGED_DIR SYSTEM_DIR)
    set(lists "")

    cmake_parse_arguments("AA" "${flags}" "${options}" "${lists}" ${ARGN})

    set(candidates)
    set(conditionals)

    get_filename_component(actualSourceFile "${AA_SOURCE_DIR}/${AA_FILENAME}" ABSOLUTE)
    get_filename_component(actualStagedFile "${AA_STAGED_DIR}/${AA_FILENAME}" ABSOLUTE)
    get_filename_component(actualSystemFile "${AA_SYSTEM_DIR}/${AA_FILENAME}" ABSOLUTE)

    foreach (f IN ITEMS "actualStagedFile" "actualSourceFile" "actualSystemFile")
        set(file "${${f}}")
        if (EXISTS "${file}" OR AA_ADD_ALWAYS)
            if (EXISTS "${file}")
                msg("  Found ${file}")
                set(${f}Found ON)
                list(APPEND candidates "${file}")
            else ()
                msg("Missing ${file} but still added it to list")
                set(${f}Found OFF)
                list(APPEND conditionals "${file}")
            endif ()
        else ()
            msg("Missing ${file}")
            set(${f}Found OFF)
        endif ()
    endforeach ()

    if(NOT candidates)
        msg(ALWAYS FATAL_ERROR "No Config file found")
    endif ()

    # Staged and Source files are the same?
    if (actualSourceFileFound AND actualStagedFileFound)

        file(TIMESTAMP "${actualSourceFile}" sourceTimestamp)
        file(TIMESTAMP "${actualStagedFile}" stagedTimestamp)

        if(sourceTimestamp STREQUAL stagedTimestamp)
            msg("Source and Staged are the same. We'll use Staged.")
            list(REMOVE_ITEM candidates "${actualStagedFile}")
            list(INSERT candidates 0 "${actualStagedFile}")
            list(REMOVE_ITEM candidates "${actualSourceFile}")
        elseif ("${actualSourceFile}" IS_NEWER_THAN "${actualStagedFile}")
            msg("Source is newer than Staged. We'll use Source.")
            list(REMOVE_ITEM candidates "${actualSourceFile}")
            list(INSERT candidates 0 "${actualSourceFile}")
            list(REMOVE_ITEM candidates "${actualStagedFile}")
        else ()
            msg("Source is older than Staged. We'll use Staged.")
            list(REMOVE_ITEM candidates "${actualStagedFile}")
            list(INSERT candidates 0 "${actualStagedFile}")
            list(REMOVE_ITEM candidates "${actualSourceFile}")
        endif ()

    elseif (actualStagedFileFound)

        msg("Stage exists but Source does not. We'll use Stage.")
        list(REMOVE_ITEM candidates "${actualStagedFile}")
        list(INSERT candidates 0 "${actualStagedFile}")
        list(REMOVE_ITEM candidates "${actualSourceFile}")

    elseif (actualSourceFileFound)

        msg("Source exists but Staged does not. We'll use Source.")
        list(REMOVE_ITEM candidates "${actualSourceFile}")
        list(INSERT candidates 0 "${actualSourceFile}")
        list(REMOVE_ITEM candidates "${actualStagedFile}")

    elseif (actualSystemFile)

        msg("Neither Stage nor Source exists but System does. We'll use System.")
        list(REMOVE_ITEM candidates "${actualSystemFile}")
        list(INSERT candidates 0 "${actualSystemFile}")
        list(REMOVE_ITEM candidates "${actualSourceFile}")
        list(REMOVE_ITEM candidates "${actualStagedFile}")

    endif ()

    list(APPEND candidates ${conditionals})

    set(listOfFolders)
    foreach (candidate IN LISTS candidates)
        get_filename_component(candidate "${candidate}" PATH)
        list(APPEND listOfFolders "${candidate}")
    endforeach ()

    set(${AA_OUTPUT} ${listOfFolders} PARENT_SCOPE)

endfunction()


function(columnarTextOutEx ID FIELDS TEMPLATE DRY_RUN)
    list(LENGTH FIELDS nFields)
    if(nFields EQUAL 6)
        columnarTextOut(${FIELDS} "${TEMPLATE}" ${DRY_RUN})
        return()
    endif ()

endfunction()
function(columnarTextOut ID FIELD0 FIELD1 FIELD2 FIELD3 FIELD4 FIELD5 TEMPLATE DRY_RUN)

    set(outstr "${TEMPLATE}")

    string(REGEX MATCHALL "\\[[_A-Z0-9]+:[^]]+\\]" placeholders "${TEMPLATE}")

    foreach (item ${placeholders})
        if (item MATCHES "\\[([_A-Z0-9]+):([LCR])\\]")
            set(current_tag ${CMAKE_MATCH_1}) # e.g. FIELD0
            set(current_align ${CMAKE_MATCH_2}) # e.g. R

            if (current_align STREQUAL "L")
                set(JUSTIFY "LEFT")
            elseif (current_align STREQUAL "C")
                set(JUSTIFY "CENTRE")
            elseif (current_align STREQUAL "R")
                set(JUSTIFY "RIGHT")
            else ()
                unset(JUSTIFY)
            endif ()

            set(rowName "${ID}_${current_tag}")
            set(unpadded "${${current_tag}}")
            set(SELECT_OK OFF)
            SELECT(longest AS _longest FROM tbl_LongestStrings WHERE ROW = "${rowName}")
            longest(${JUSTIFY} CURRENT ${_longest} TEXT "${unpadded}" PADDED padded LONGEST __longest)
            set("${current_tag}" "${padded}")

            if(SELECT_OK)
                UPDATE(tbl_LongestStrings SET longest = "${__longest}" WHERE ROW = "${rowName}")
            else ()
                INSERT(INTO tbl_LongestStrings ROW = "${rowName}" VALUES (${__longest}))
            endif ()

            if (current_tag STREQUAL "FIELD0")
                if("${${current_tag}}" MATCHES "^([ \t]*)([^ \t]+)([ \t]+)([^ \t]+)([ \t]*)$")
                    set(leading_ws   "${CMAKE_MATCH_1}")
                    set(word1        "${CMAKE_MATCH_2}")
                    set(inter_ws     "${CMAKE_MATCH_3}")
                    set(word2        "${CMAKE_MATCH_4}")
                    set(trailing_ws  "${CMAKE_MATCH_5}")
                    if (word1 MATCHES "created")
                        set(word1 "${YELLOW}${word1}${NC}")
                    elseif (word1 MATCHES "added")
                        set(word1 "${WHITE}${word1}${NC}")
                    elseif (word1 MATCHES "replaced")
                        set(word1 "${RED}${word1}${NC}")
                    elseif (word1 MATCHES "extended")
                        set(word1 "${CYAN}${word1}${NC}")
                    elseif (word1 MATCHES "skipped")
                        set(word1 "${BLUE}${word1}${NC}")
                    elseif (word1 MATCHES "calling")
                        set(word1 "${GREEN}${word1}${NC}")
                    endif ()

                    if (word2 MATCHES "package")
                        set(word2 "${CYAN}${word2}${NC}")
                    elseif (word2 MATCHES "feature")
                        set(word2 "${BLUE}${word2}${NC}")
                    endif ()
                    set(${current_tag} "${leading_ws}${word1}${inter_ws}${word2}${trailing_ws}")
                endif ()
            elseif (current_tag STREQUAL "FIELD1")
                #                _doLine(FIELD1)
                set(FIELD1 "${BOLD}${FIELD1}${NC}")
            elseif (current_tag STREQUAL "FIELD2")
                if("${${current_tag}}" MATCHES "^([ \t]*)([^ \t]+)([ \t]+)([^ \t]+)([ \t]*)$")
                    set(leading_ws   "${CMAKE_MATCH_1}")
                    set(word1        "${CMAKE_MATCH_2}")
                    set(inter_ws     "${CMAKE_MATCH_3}")
                    set(word2        "${CMAKE_MATCH_4}")
                    set(trailing_ws  "${CMAKE_MATCH_5}")
                    if (word2 MATCHES "package")
                        set(word2 "${CYAN}${word2}${NC}")
                    elseif (word2 MATCHES "feature")
                        set(word2 "${BLUE}${word2}${NC}")
                    endif ()
                    set(${current_tag} "${leading_ws}${MAGENTA}${word1}${NC}${inter_ws}${word2}${trailing_ws}")
                endif ()
            elseif (current_tag STREQUAL "FIELD3")
                set(FIELD3 "${BOLD}${YELLOW}${FIELD3}${NC}")
            elseif (current_tag STREQUAL "FIELD4")
            elseif (current_tag STREQUAL "FIELD5")
                set(FIELD5 "${BLUE}${FIELD5}${NC}")
            endif ()
        endif ()
    endforeach ()
    # @formatter:off
    string(REGEX REPLACE "\\[FIELD0:[^]]*\\]" "${FIELD0} " outstr "${outstr}")
    string(REGEX REPLACE "\\[FIELD1:[^]]*\\]" "${FIELD1} " outstr "${outstr}")
    string(REGEX REPLACE "\\[FIELD2:[^]]*\\]" "${FIELD2} " outstr "${outstr}")
    string(REGEX REPLACE "\\[FIELD3:[^]]*\\]" "${FIELD3} " outstr "${outstr}")
    string(REGEX REPLACE "\\[FIELD4:[^]]*\\]" "${FIELD4} " outstr "${outstr}")
    string(REGEX REPLACE "\\[FIELD5:[^]]*\\]" "${FIELD5} " outstr "${outstr}")
    # @formatter:on

    if (NOT DRY_RUN)
        msg("\t\t${outstr}")
    endif ()

endfunction()
