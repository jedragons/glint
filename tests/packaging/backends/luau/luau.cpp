#include <lua.h>
#include <luacode.h>
#include <lualib.h>

#include <cstdlib>

extern "C" int gtest_load_chunk() {
    const char source[] = "return 42";
    size_t size = 0;
    char* bytecode = luau_compile(source, sizeof(source) - 1, nullptr, &size);
    if (!bytecode) {
        return 1;
    }
    lua_State* lua = luaL_newstate();
    const int status = lua ? luau_load(lua, "=consumer", bytecode, size, 0) : 1;
    std::free(bytecode);
    if (lua) {
        lua_close(lua);
    }
    return status;
}
