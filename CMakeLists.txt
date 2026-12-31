cmake_minimum_required(VERSION 3.25)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
option(GLINT_BUILD_TESTS "Build Glint tests" OFF)

project(Glint VERSION 0.1.0 LANGUAGES C CXX)

include(GNUInstallDirs)
include(CMakePackageConfigHelpers)
include(cmake/GlintC3.cmake)

if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(GLFW_BUILD_WAYLAND ON CACHE BOOL "Build the bundled GLFW with Wayland support" FORCE)
    set(GLFW_BUILD_X11 ON CACHE BOOL "Build the bundled GLFW with X11 support" FORCE)
endif()

add_subdirectory(vendor/luau)
add_subdirectory(vendor/raylib)

if(GLINT_BUILD_TESTS)
    enable_testing()
endif()

set(GLINT_C3_SOURCES
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/raw.c3"
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/luau.c3"
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/stack.c3"
    "${PROJECT_SOURCE_DIR}/vendor/luau.c3/userdata.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/glint.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/core/alloc.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/ecs/ecs.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/ecs/singletons.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/ecs/typed.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/json/json.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/math/color.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/math/rect.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/math/vec2.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/meta/attributes.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/meta/descriptors.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/meta/invocation.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/meta/reflection.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/meta/validation.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/vfs/vfs.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/platform/audio.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/platform/filesystem.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/platform/logging.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/platform/rendering.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/platform/watcher.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/platform/windowing.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/runtime/config.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/runtime/declarations.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/catalog.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/definitions.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/runtime/modules.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/assets/cache.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/assets/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/audio/audio.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/audio/dsp.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/audio/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/core/core_modules.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/asset.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/atlas.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/dim2.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/dim2_internal.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/dim2/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/names/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/names/names.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/names/names_internal.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/render/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/render/render.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/script.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/declarations.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/values.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/value_methods.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/methods.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/components.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/singletons.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/behaviors.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/require.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/script/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/texture/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/texture/texture_asset.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/time/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/time/time.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/time/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/math/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/math/bindings.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/vfs/module.c3"
    "${PROJECT_SOURCE_DIR}/sources/glint/modules/window/module.c3"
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
