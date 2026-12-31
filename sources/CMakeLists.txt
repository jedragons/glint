add_library(glint STATIC
    glint/lib.c
    glint/platform/lib.c
    glint/platform/native.c
)
glint_compile_c3(glint)
add_library(Glint::glint ALIAS glint)

if(NOT CMAKE_CROSSCOMPILING)
    add_executable(glint_definitions)
    set_target_properties(glint_definitions PROPERTIES LINKER_LANGUAGE CXX)
    glint_compile_c3(glint_definitions)
    target_link_libraries(glint_definitions PRIVATE glint)

    set(definition_inputs
        "${PROJECT_SOURCE_DIR}/definitions/glint.d.luau"
        "${PROJECT_SOURCE_DIR}/definitions/glint.d.ts"
        "${PROJECT_SOURCE_DIR}/definitions/glint.lua")
    set(driver "${PROJECT_SOURCE_DIR}/cmake/GlintDefinitions.cmake")
    set(exporter "-Dexporter=$<TARGET_FILE:glint_definitions>")

    # Only the stamp belongs to the build. Cleaning must never delete handwritten input.
    if(PROJECT_IS_TOP_LEVEL)
        set(stamp "${CMAKE_CURRENT_BINARY_DIR}/definitions-$<CONFIG>.stamp")
        add_custom_command(OUTPUT "${stamp}"
            COMMAND "${CMAKE_COMMAND}" "${exporter}" "-Dinputs=${definition_inputs}" -Dmode=refresh -P "${driver}"
            COMMAND "${CMAKE_COMMAND}" -E touch "${stamp}"
            DEPENDS glint_definitions ${definition_inputs} "${driver}" "${CMAKE_CURRENT_LIST_FILE}"
            COMMENT "Refreshing editor definitions"
            VERBATIM)
        add_custom_target(glint_definitions_auto ALL DEPENDS "${stamp}")
    endif()

    # Check before building ALL so a stale checkout is still observable in CI.
    foreach(mode IN ITEMS preview check refresh)
        add_custom_target(glint_definitions_${mode}
            COMMAND "${CMAKE_COMMAND}" "${exporter}" "-Dinputs=${definition_inputs}" "-Dmode=${mode}" -P "${driver}"
            WORKING_DIRECTORY "${PROJECT_BINARY_DIR}"
            DEPENDS glint_definitions
            VERBATIM)
    endforeach()
endif()

target_compile_features(glint PUBLIC c_std_11)

target_include_directories(glint PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
)

target_link_libraries(glint PUBLIC Glint::luau Glint::quickjs PRIVATE Glint::lua)

target_link_libraries(glint PRIVATE
    $<BUILD_INTERFACE:raylib>
    $<INSTALL_INTERFACE:raylib>
)

if(NOT WIN32)
    target_link_libraries(glint PUBLIC m)
endif()

install(TARGETS glint
  EXPORT GlintTargets ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}"
)

install(DIRECTORY glint/ DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/glint"
    FILES_MATCHING PATTERN "*.h"
    PATTERN "dim2_internal.h" EXCLUDE
    PATTERN "names_internal.h" EXCLUDE
    PATTERN "raylib_internal.h" EXCLUDE
    PATTERN "asset.h" EXCLUDE
    PATTERN "win32.h" EXCLUDE
)

add_library(glint_main STATIC glint/main.c)
add_library(Glint::main ALIAS glint_main)

set_target_properties(glint_main PROPERTIES
    EXPORT_NAME main
)

target_link_libraries(glint_main PUBLIC
    glint
)

install(TARGETS glint_main
    EXPORT GlintTargets ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}"
)
