include(${PROJECT_SOURCE_DIR}/cmake/GlintTests.cmake)

add_test(NAME glint_vm_boundary
    COMMAND "${CMAKE_COMMAND}" -P "${CMAKE_CURRENT_SOURCE_DIR}/modules/script/vm_boundary.cmake")
add_test(NAME glint_vm_boundary_examples
    COMMAND "${CMAKE_COMMAND}" -P "${CMAKE_CURRENT_SOURCE_DIR}/modules/script/vm_boundary_examples.cmake")

glint_register_suite(lua_raw)
add_test(NAME glint_lua_raw COMMAND glint_suites_test lua_raw)
glint_register_suite(lua_vm)
add_test(NAME glint_lua_vm COMMAND glint_suites_test lua_vm)
glint_register_suite(vm_imports)
add_test(NAME glint_vm_imports COMMAND glint_suites_test vm_imports)
glint_add_test(luau modules/script/backends/luau/luau_test.c)
glint_add_test(quickjs modules/script/backends/quickjs/quickjs_test.c)
add_test(NAME glint_luau_exports
    COMMAND "${CMAKE_COMMAND}" -P "${CMAKE_CURRENT_SOURCE_DIR}/modules/script/luau_exports.cmake"
)

glint_unit_runner_test(unit_runner unit/runner_test.c unit/fatal_test.c unit/check_runner.cmake)

glint_add_test(ecs ecs/ecs_test.c)
glint_add_test(meta meta/descriptors_test.c)
# Balance the smaller example batch with parser and asset-cache cases.
glint_add_test(json json/json_test.c GROUP examples)
glint_add_test(math math/math_test.c)
glint_add_test(vfs vfs/vfs_test.c ARGS ${PROJECT_SOURCE_DIR}/examples/basic)

glint_add_test(logging platform/logging_test.c)
glint_add_test(filesystem platform/filesystem_test.c)
glint_add_test(watcher platform/watcher_test.c)
glint_adapter_test(rendering platform/rendering_test.c)
glint_adapter_test(audio platform/audio_test.c)

glint_register_suite(declarations)
add_test(NAME glint_declarations COMMAND glint_suites_test declarations)
if(NOT CMAKE_CROSSCOMPILING)
    add_test(NAME glint_export COMMAND glint_definitions
        "${CMAKE_CURRENT_BINARY_DIR}/glint.d.luau" "${PROJECT_SOURCE_DIR}/definitions/glint.d.luau")
    add_test(NAME glint_definition_generation COMMAND "${CMAKE_COMMAND}"
        "-Dexporter=$<TARGET_FILE:glint_definitions>"
        "-Ddriver=${PROJECT_SOURCE_DIR}/cmake/GlintDefinitions.cmake"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/modules/script/generation.cmake")
    set_tests_properties(glint_declarations PROPERTIES FIXTURES_SETUP fixture_definitions)
    find_program(LUAU_LSP luau-lsp)
    if(LUAU_LSP)
        add_test(NAME glint_reflected_types COMMAND "${LUAU_LSP}" analyze --platform=standard
            --flag:LuauSolverV2=true "--definitions=@fixture=${CMAKE_CURRENT_BINARY_DIR}/fixture.d.luau"
            "${CMAKE_CURRENT_SOURCE_DIR}/runtime/fixture.luau")
        set_tests_properties(glint_reflected_types PROPERTIES FIXTURES_REQUIRED fixture_definitions)
    endif()
    find_program(TSC tsc)
    if(TSC)
        add_test(NAME glint_typescript COMMAND "${TSC}" --strict --noEmit --lib es2020
            "${PROJECT_SOURCE_DIR}/definitions/glint.d.ts" "${CMAKE_CURRENT_BINARY_DIR}/fixture.d.ts"
            "${CMAKE_CURRENT_SOURCE_DIR}/runtime/fixture.ts")
        set_tests_properties(glint_typescript PROPERTIES FIXTURES_REQUIRED fixture_definitions)
    endif()
endif()
glint_add_test(modules runtime/modules_test.c)
glint_shared_module_test(glint_shared_module runtime/shared_module.c runtime/shared_module_host.c)

glint_add_test(asset_cache modules/assets/cache_test.c GROUP examples)
glint_add_test(audio modules/audio/audio_test.c MOCK AUDIO)
glint_register_suite(atlas)
add_test(NAME glint_atlas COMMAND glint_suites_test atlas)
set(dim2_example "${PROJECT_SOURCE_DIR}/examples/2d/atlas")
glint_add_test(dim2 modules/dim2/mock.c MOCK RENDER ARGS "${dim2_example}" local)
add_test(NAME glint_dim2_shared COMMAND glint_suites_test dim2 "${dim2_example}" shared)
# Both runs rewrite their own copies of the atlas fixtures.
file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/dim2-local" "${CMAKE_CURRENT_BINARY_DIR}/dim2-shared")
set_tests_properties(glint_dim2 PROPERTIES WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/dim2-local")
set_tests_properties(glint_dim2_shared PROPERTIES WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/dim2-shared")
glint_add_test(names modules/names/names_test.c GROUP modules)
glint_add_test(render modules/render/render_test.c MOCK RENDER)
foreach(suite behaviors script_lifecycle script)
    glint_register_suite(${suite})
    add_test(NAME glint_${suite} COMMAND glint_suites_test ${suite})
endforeach()
glint_register_suite(input)
add_test(NAME glint_input COMMAND glint_suites_test input)
glint_register_suite(time_bindings)
add_test(NAME glint_time_bindings COMMAND glint_suites_test time_bindings "${PROJECT_SOURCE_DIR}/examples/basic")
glint_register_suite(time)
add_test(NAME glint_time COMMAND glint_suites_test time)
glint_add_test(math_bindings modules/math/bindings_test.c GROUP modules)
glint_add_test(window_bindings modules/window/mock.c MOCK WINDOW ARGS "${PROJECT_SOURCE_DIR}/tests/modules/window")
glint_register_suite(core_modules)
add_test(NAME glint_core_modules COMMAND glint_suites_test core_modules)

glint_add_test(game game_test.c ARGS ${PROJECT_SOURCE_DIR}/examples/basic)
glint_register_suite(script_game)
add_test(NAME glint_script_game COMMAND glint_suites_test script_game "${PROJECT_SOURCE_DIR}/tests/modules/script/assets")
glint_platform_test(platform_integration game_window_test.c ARGS
    ${PROJECT_SOURCE_DIR}/examples/basic ${PROJECT_SOURCE_DIR}/examples/2d/atlas)
glint_web_test(game_web game_window_test.c ARGS
    ${PROJECT_SOURCE_DIR}/examples/basic ${PROJECT_SOURCE_DIR}/examples/2d/atlas)

glint_example_entry_test(basic basic)
glint_example_entry_test(basic_web basic WEB)
glint_example_entry_test(atlas 2d/atlas SMOKE)

glint_package_test(glint_package "${PROJECT_SOURCE_DIR}/tests/packaging/test_install.cmake")

glint_finish_tests()
