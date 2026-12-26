#include <lua.h>
#include <luacode.h>
#include <lualib.h>

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>

extern int gtest_luau_register(lua_State* lua);
extern bool gtest_luau_raw(size_t debug, size_t callbacks, size_t reg, size_t strbuf, size_t options);

int main(void) {
    const char source[] = "local n: number = scale(20); n += 2; return n";
    size_t size = 0;
    char* bytecode = luau_compile(source, sizeof(source) - 1, NULL, &size);
    if (bytecode == NULL) {
        fprintf(stderr, "Could not allocate Luau bytecode\n");
        return EXIT_FAILURE;
    }

    lua_State* lua = luaL_newstate();
    if (lua == NULL) {
        free(bytecode);
        fprintf(stderr, "Could not create Luau state\n");
        return EXIT_FAILURE;
    }

    if (lua_cpcall(lua, gtest_luau_register, NULL) != LUA_OK) {
        fprintf(stderr, "Could not register the C3 callback: %s\n", lua_tostring(lua, -1));
        free(bytecode);
        lua_close(lua);
        return EXIT_FAILURE;
    }

    const int status = luau_load(lua, "=luau_test", bytecode, size, 0);
    free(bytecode);
    if (status != LUA_OK || lua_pcall(lua, 0, 1, 0) != LUA_OK) {
        fprintf(stderr, "Luau execution failed: %s\n", lua_tostring(lua, -1));
        lua_close(lua);
        return EXIT_FAILURE;
    }

    if (lua_type(lua, -1) != LUA_TNUMBER || lua_tonumber(lua, -1) != 42) {
        fprintf(stderr, "Expected the Luau chunk to return 42\n");
        lua_close(lua);
        return EXIT_FAILURE;
    }

    lua_close(lua);
    if (!gtest_luau_raw(
            sizeof(lua_Debug),
            sizeof(lua_Callbacks),
            sizeof(luaL_Reg),
            sizeof(luaL_Strbuf),
            sizeof(lua_CompileOptions)
        )) {
        fprintf(stderr, "Luau raw C3 binding test failed\n");
        return EXIT_FAILURE;
    }
    return EXIT_SUCCESS;
}
