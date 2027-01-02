module glint::tests::lua_raw;
import lua::raw, libc;

fn int run(int argc, char** argv) @export("gtest_lua_raw_run")
{
    State* l = raw::luaL_newstate();
    if (!l)
    {
        return 1;
    }
    defer raw::lua_close(l);

    if (load(l, "return )") != raw::LUA_ERRSYNTAX || raw::lua_type(l, -1) != raw::LUA_TSTRING)
    {
        libc::puts("Expected a Lua syntax diagnostic");
        return 1;
    }
    raw::lua_pop(l, 1);

    if (load(l, "bad()") != raw::LUA_OK || raw::lua_pcall(l, 0, 0, 0) != raw::LUA_ERRRUN)
    {
        libc::puts("Expected a protected Lua runtime error");
        return 1;
    }
    raw::lua_pop(l, 1);

    raw::lua_pushinteger(l, 1L << 40);
    raw::lua_pushcclosure(l, &offset, 1);
    int ref = raw::luaL_ref(l, raw::LUA_REGISTRYINDEX);
    raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, ref);
    raw::luaL_unref(l, raw::LUA_REGISTRYINDEX, ref);
    raw::lua_setglobal(l, "offset");
    if (load(l, "return offset(7), 'a\\0b'") != raw::LUA_OK || raw::lua_pcall(l, 0, 2, 0) != raw::LUA_OK ||
        raw::lua_gettop(l) != 2 || raw::lua_tointegerx(l, 1, null) != (1L << 40) + 7)
    {
        libc::puts("Failed to call a Lua closure with a 64-bit upvalue after recovery");
        return 1;
    }

    usz len;
    ZString text = raw::lua_tolstring(l, 2, &len);
    if (!text || len != 3 || text[0] != 'a' || text[1] != 0 || text[2] != 'b')
    {
        libc::puts("Lua string lost its embedded NUL or length");
        return 1;
    }
    return 0;
}

fn int load(State* l, String source) @local
{
    return raw::luaL_loadbufferx(l, source.ptr, (usz)source.len, "=lua_raw", "t");
}

fn int offset(State* l) @local
{
    long base = raw::lua_tointegerx(l, raw::lua_upvalueindex(1), null);
    raw::lua_pushinteger(l, base + raw::lua_tointegerx(l, 1, null));
    return 1;
}
