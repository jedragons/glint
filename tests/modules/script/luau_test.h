#pragma once

#include <glint/modules/script/script.h>
#include <glint/runtime/modules.h>

#include <lua.h>

#include <stdbool.h>

/// Run a test chunk on a standalone VM, leaving any error on the stack.
bool gtest_luau_run_chunk(lua_State* lua, const char* source);

/// Install one module's reflected declarations in a standalone test runtime.
bool gtest_luau_install_module(gscript_lua_Runtime* script, gmod_Module module);
