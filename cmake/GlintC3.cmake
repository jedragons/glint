include_guard(GLOBAL)

# C3 resolves imports across all sources in a target in one compiler invocation.
# Call after the target's last target_sources() in its defining directory.
function(glint_compile_c3 target)
    find_program(C3_COMPILER NAMES c3c REQUIRED NO_CMAKE_FIND_ROOT_PATH)
    get_target_property(sources ${target} SOURCES)
    list(FILTER sources INCLUDE REGEX "\\.c3$")
    if(NOT sources)
        message(FATAL_ERROR "${target} has no C3 sources")
    endif()
    set(inputs)
    foreach(source IN LISTS sources)
        cmake_path(ABSOLUTE_PATH source NORMALIZE OUTPUT_VARIABLE input)
        list(APPEND inputs "${input}")
    endforeach()

    set(processor "${CMAKE_SYSTEM_PROCESSOR}")
    if(CMAKE_VS_PLATFORM_NAME)
        set(processor "${CMAKE_VS_PLATFORM_NAME}")
    elseif(CMAKE_OSX_ARCHITECTURES)
        set(processor "${CMAKE_OSX_ARCHITECTURES}")
    endif()
    string(TOLOWER "${processor}" processor)
    if(processor MATCHES "^(arm64|aarch64)$")
        set(arch aarch64)
    elseif(processor MATCHES "^(x86_64|amd64|x64)$")
        set(arch x64)
    elseif(NOT EMSCRIPTEN)
        message(FATAL_ERROR "Unsupported C3 processor: ${processor}")
    endif()
    if(EMSCRIPTEN)
        set(triple emscripten)
    elseif(MINGW AND arch STREQUAL "x64")
        set(triple mingw-x64)
    elseif(WIN32)
        set(triple windows-${arch})
    elseif(APPLE)
        set(triple macos-${arch})
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        set(triple linux-${arch})
    else()
        message(FATAL_ERROR "Unsupported C3 system: ${CMAKE_SYSTEM_NAME}")
    endif()

    if(WIN32)
        # The C3 standard library uses DbgHelp to resolve debug backtraces.
        target_link_libraries(${target} PRIVATE dbghelp)
    elseif(CMAKE_DL_LIBS)
        target_link_libraries(${target} PRIVATE ${CMAKE_DL_LIBS})
    endif()
    set(dir "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/${target}-c3/$<CONFIG>")
    set(object "${dir}/${target}-c3${CMAKE_C_OUTPUT_EXTENSION}")
    set(driver "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/GlintCompileC3.cmake")
    add_custom_command(OUTPUT "${object}"
        COMMAND "${CMAKE_COMMAND}"
            "-Dcompiler=${C3_COMPILER}" "-Dtriple=${triple}" "-Dobject=${object}"
            "-Dinputs=${inputs}" "-Dconfig=$<CONFIG>" -P "${driver}"
        DEPENDS ${inputs} "${driver}" "${C3_COMPILER}"
        COMMENT "Compiling ${target} C3 sources for ${triple}"
        VERBATIM)
    target_sources(${target} PRIVATE "${object}")
endfunction()
