#include <glint/unit/unit.h>

#include <lua.h>
#include <luacode.h>
#include <lualib.h>

#include <stdlib.h>

extern int gtest_luau_register(lua_State* lua);
extern bool gtest_luau_bindings(void);
extern bool gtest_luau_raw(size_t debug, size_t callbacks, size_t reg, size_t strbuf, size_t options);

static void gluau_test__close(void* lua);

GUNIT_TEST(call_c3_from_luau,
    lua_State* lua = luaL_newstate();
    gunit_assert("create Luau state", lua != NULL);
    gunit_defer(gluau_test__close, lua);
    gunit_assert("register C3 callback", lua_cpcall(lua, gtest_luau_register, NULL) == LUA_OK);

    const char source[] = "local n: number = scale(20); n += 2; return n";
    size_t size = 0;
    char* bytecode = luau_compile(source, sizeof(source) - 1, NULL, &size);
    gunit_assert("compile typed chunk", bytecode != NULL);
    gunit_defer(free, bytecode);
    gunit_assert("load chunk", luau_load(lua, "=luau_test", bytecode, size, 0) == LUA_OK);
    gunit_assert("call chunk", lua_pcall(lua, 0, 1, 0) == LUA_OK);
    gunit_assert("callback result", lua_type(lua, -1) == LUA_TNUMBER && lua_tonumber(lua, -1) == 42);
)

GUNIT_TEST(call_luau_from_c3,
    gunit_assert(
        "raw bindings match the C ABI and call the compiler and VM",
        gtest_luau_raw(
            sizeof(lua_Debug),
            sizeof(lua_Callbacks),
            sizeof(luaL_Reg),
            sizeof(luaL_Strbuf),
            sizeof(lua_CompileOptions)
        )
    );
)

GUNIT_TEST(c3_bindings,
    gunit_assert("typed callbacks, protected errors and stack balance", gtest_luau_bindings());
)

gunit_main();

static void gluau_test__close(void* lua) {
    lua_close(lua);
}
