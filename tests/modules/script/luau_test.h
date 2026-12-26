#pragma once

#include <lua.h>

#include <stdbool.h>

/// Run a test chunk on a standalone VM, leaving any error on the stack.
bool gtest_luau_run_chunk(lua_State* lua, const char* source);
