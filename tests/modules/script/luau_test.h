#pragma once

#include <lua.h>
#include <luacode.h>

#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

/// Run a test chunk on a standalone VM, leaving any error on the stack.
static inline bool gtest_luau_run_chunk(lua_State* lua, const char* source) {
    size_t size = 0;
    char* bytecode = luau_compile(source, strlen(source), NULL, &size);
    if (bytecode == NULL) {
        lua_pushliteral(lua, "Could not allocate Luau bytecode");
        return false;
    }

    const int status = luau_load(lua, "=bindings_test", bytecode, size, 0);
    free(bytecode);
    return status == LUA_OK && lua_pcall(lua, 0, 0, 0) == LUA_OK;
}
