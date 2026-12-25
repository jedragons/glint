#include <lua.h>
#include <luacode.h>
#include <lualib.h>

#include <stdio.h>
#include <stdlib.h>

int main(void) {
    const char source[] = "local n: number = 40; n += 2; return n";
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
    return EXIT_SUCCESS;
}
