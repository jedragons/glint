module glint::tests::luau_raw;
import luau::raw, libc;

<* Register a C3 function on a borrowed VM. The caller protects registration with lua_cpcall. *>
fn int register_scale(State* l) @export("gtest_luau_register")
{
    raw::lua_pushcfunction(l, &scale, "scale");
    raw::lua_setglobal(l, "scale");
    return 0;
}

<*
 Exercise C3 calls into the compiler and VM, including callbacks across the C ABI.
 The destruction counter must remain live through lua_close even on an early failure.
*>
fn bool test_raw(
    usz debug_size, usz callbacks_size, usz reg_size, usz strbuf_size, usz options_size
) @export("gtest_luau_raw")
{
    if (debug_size != Debug::size || callbacks_size != Callbacks::size || reg_size != Reg::size ||
        strbuf_size != Strbuf::size || options_size != CompileOptions::size)
    {
        libc::puts("Luau C and C3 struct sizes differ");
        return false;
    }

    int destroyed = 0;
    State* l = raw::luaL_newstate();
    if (!l)
    {
        return false;
    }
    defer raw::lua_close(l);

    if (!test_calls(l))
    {
        libc::puts("Luau raw API failed to recover from a failed load or protected call");
        return false;
    }

    if (!test_strings(l))
    {
        libc::puts("Luau raw API failed to round-trip a string buffer");
        return false;
    }

    if (!test_references(l, &destroyed))
    {
        libc::puts("Luau raw API failed to pin and release userdata");
        return false;
    }

    return raw::lua_gettop(l) == 0;
}

<*
 Luau encodes syntax errors in the compiler output. Both successful and failed
 loads must release the bytecode using the C runtime that allocated it.
*>
fn bool load_chunk(State* l, String source, bool expect_success) @private
{
    usz size;
    char* bytes = raw::luau_compile(source.ptr, (usz)source.len, null, &size);
    if (!bytes)
    {
        return false;
    }

    int status = raw::luau_load(l, "=raw_test", bytes, size, 0);
    libc::free(bytes);

    if (raw::lua_gettop(l) != 1)
    {
        return false;
    }

    if (expect_success)
    {
        return status == raw::LUA_OK && raw::lua_type(l, -1) == raw::LUA_TFUNCTION;
    }

    return status != raw::LUA_OK && raw::lua_type(l, -1) == raw::LUA_TSTRING;
}

<*
 A bad argument raises a VM error. Keep this callback free of pending cleanup.
*>
fn int scale(State* l) @private
{
    int value = raw::luaL_checkinteger(l, 1);
    int factor = raw::luaL_opt(l, raw::luaL_checkinteger, 2, 2);
    raw::lua_pushinteger(l, value * factor);
    return 1;
}

<* Exercise variadic formatting and the non-returning error path under lua_cpcall. *>
fn int raise_error(State* l) @private
{
    int* code = raw::lua_touserdata(l, 1);
    raw::luaL_error(l, "error %d", *code);
}

<* Recover from native, syntax and argument errors before calling the same VM again. *>
fn bool test_calls(State* l) @private
{
    int code = 42;
    if (raw::lua_cpcall(l, &raise_error, &code) != raw::LUA_ERRRUN)
    {
        return false;
    }
    if (raw::lua_gettop(l) != 1 || raw::lua_type(l, -1) != raw::LUA_TSTRING)
    {
        return false;
    }
    if (libc::strcmp(raw::lua_tostring(l, -1), "error 42") != 0)
    {
        return false;
    }
    raw::lua_pop(l, 1);

    if (raw::lua_cpcall(l, &register_scale, null) != raw::LUA_OK)
    {
        return false;
    }

    if (!load_chunk(l, "local =", false))
    {
        return false;
    }
    raw::lua_pop(l, 1);

    if (!load_chunk(l, "return scale(false)", true))
    {
        return false;
    }
    if (raw::lua_pcall(l, 0, 1, 0) != raw::LUA_ERRRUN)
    {
        return false;
    }
    if (raw::lua_gettop(l) != 1 || raw::lua_type(l, -1) != raw::LUA_TSTRING)
    {
        return false;
    }
    raw::lua_pop(l, 1);

    if (!load_chunk(l, "local n: number = scale(7, 3); return scale(n)", true))
    {
        return false;
    }
    if (raw::lua_pcall(l, 0, 1, 0) != raw::LUA_OK)
    {
        return false;
    }
    if (raw::lua_type(l, -1) != raw::LUA_TNUMBER || raw::lua_tointeger(l, -1) != 42)
    {
        return false;
    }
    raw::lua_pop(l, 1);

    return raw::lua_gettop(l) == 0;
}

<*
 Force luaL_addchar to grow a full buffer and round-trip an embedded zero byte.
*>
fn bool test_strings(State* l) @private
{
    Strbuf buffer;
    raw::luaL_buffinit(l, &buffer);

    for (int i = 0; i < raw::LUA_BUFFERSIZE; i++)
    {
        raw::luaL_addchar(&buffer, 'a');
    }
    if (raw::luaL_addchar(&buffer, 0) != 0)
    {
        return false;
    }
    raw::luaL_addstring(&buffer, "b");
    raw::luaL_pushresult(&buffer);

    usz length;
    ZString data = raw::lua_tolstring(l, -1, &length);
    if (!data || length != raw::LUA_BUFFERSIZE + 2)
    {
        return false;
    }
    if (data[length - 3] != 'a' || data[length - 2] != 0 || data[length - 1] != 'b')
    {
        return false;
    }
    raw::lua_pop(l, 1);

    return raw::lua_gettop(l) == 0;
}

<*
 Increment a caller-owned counter without reentering the VM during collection.
*>
fn void count_destruction(State* l, void* userdata) @private
{
    int** counter = userdata;
    **counter += 1;
}

<*
 A registry reference keeps userdata alive without consuming its stack slot.
*>
fn bool test_references(State* l, int* destroyed) @private
{
    int** payload = raw::lua_newuserdatadtor(l, int*::size, &count_destruction);
    *payload = destroyed;

    int reference = raw::lua_ref(l, -1);
    if (reference <= raw::LUA_REFNIL || raw::lua_gettop(l) != 1)
    {
        return false;
    }
    raw::lua_pop(l, 1);

    raw::lua_gc(l, raw::LUA_GCCOLLECT, 0);
    if (*destroyed != 0)
    {
        return false;
    }

    raw::lua_getref(l, reference);
    if (raw::lua_touserdata(l, -1) != payload)
    {
        return false;
    }
    raw::lua_pop(l, 1);

    if (raw::lua_unref(l, reference) != raw::LUA_NOREF)
    {
        return false;
    }
    raw::lua_gc(l, raw::LUA_GCCOLLECT, 0);

    return *destroyed == 1;
}
