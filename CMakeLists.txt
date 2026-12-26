cmake_minimum_required(VERSION 3.25)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
option(GLINT_BUILD_TESTS "Build Glint tests" OFF)

project(Glint VERSION 0.1.0 LANGUAGES C CXX)

include(GNUInstallDirs)
include(CMakePackageConfigHelpers)
include(cmake/GlintCompiler.cmake)
include(cmake/GlintC3.cmake)

if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(GLFW_BUILD_WAYLAND ON CACHE BOOL "Build the bundled GLFW with Wayland support" FORCE)
    set(GLFW_BUILD_X11 ON CACHE BOOL "Build the bundled GLFW with X11 support" FORCE)
endif()

add_subdirectory(vendor/luau)
add_subdirectory(vendor/raylib)
if(CMAKE_C_COMPILER_ID STREQUAL "TinyCC")
    set_source_files_properties(
        "${CMAKE_CURRENT_SOURCE_DIR}/vendor/raylib/src/raudio.c"
        TARGET_DIRECTORY raylib
        PROPERTIES COMPILE_OPTIONS "-include;${CMAKE_CURRENT_SOURCE_DIR}/cmake/GlintTinyCCRaylibAudio.h"
    )
endif()

if(GLINT_BUILD_TESTS)
    enable_testing()
endif()

set(GLINT_C3_SOURCES
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/raw.c3"
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/luau.c3"
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/stack.c3"
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/userdata.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/core/alloc.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/ecs/ecs.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/vfs/vfs.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/script.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/behaviors.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/native.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/time/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/types/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/window/bindings.c3"
)

add_subdirectory(sources)
add_subdirectory(examples)
if(GLINT_BUILD_TESTS)
    add_subdirectory(tests)
endif()

configure_package_config_file(cmake/GlintConfig.cmake.in
    "${CMAKE_CURRENT_BINARY_DIR}/GlintConfig.cmake"
    INSTALL_DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/Glint")
write_basic_package_version_file("${CMAKE_CURRENT_BINARY_DIR}/GlintConfigVersion.cmake"
    VERSION ${PROJECT_VERSION} COMPATIBILITY SameMajorVersion)
install(EXPORT GlintTargets NAMESPACE Glint:: DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/Glint")
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/GlintConfig.cmake"
    "${CMAKE_CURRENT_BINARY_DIR}/GlintConfigVersion.cmake"
    DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/Glint")
