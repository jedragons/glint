#include <lua.h>
#include <luacode.h>

#include <cstdlib>

extern "C" int gtest_load_chunk(lua_State* lua) {
    const char source[] = "return 42";
    size_t size = 0;
    char* bytecode = luau_compile(source, sizeof(source) - 1, nullptr, &size);
    if (!bytecode) {
        return 1;
    }
    const int status = luau_load(lua, "=consumer", bytecode, size, 0);
    std::free(bytecode);
    return status;
}
