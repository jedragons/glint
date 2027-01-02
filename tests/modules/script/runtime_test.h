#pragma once

#include <glint/modules/script/script.h>
#include <glint/runtime/modules.h>

#include <stdbool.h>

bool gtest_luau_install_module(gscript_Runtime* script, gmod_Module module);

/// Record whether a userdata finalizer can spawn an entity during shutdown.
/// The result storage must outlive the runtime.
bool gtest_luau_install_finalizer(gscript_Runtime* script, gecs_World* world, int* result);
