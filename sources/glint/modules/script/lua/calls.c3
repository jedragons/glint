module glint::modules::script::lua;
import glint::modules::script::bridge, lua::raw;

fn int globals(State* l) @private
{
    ZString[] names = { "spawn", "log_trace", "log_debug", "log_info", "log_warn", "log_error", "log_fatal" };
    raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, raw::LUA_RIDX_GLOBALS);
    raw::lua_createtable(l, 0, 0);
    raw::lua_setfield(l, raw::LUA_REGISTRYINDEX, IMPORTS);
    raw::lua_pushstring(l, "require");
    raw::lua_pushcfunction(l, &require_native);
    raw::lua_rawset(l, -3);
    foreach (name : names)
    {
        raw::lua_pushstring(l, name);
        raw::lua_pushvalue(l, -1);
        raw::lua_pushcclosure(l, name == "spawn" ? &spawn : &log_message, 1);
        raw::lua_rawset(l, -3);
    }
    return 0;
}

fn int call_method(State* l) @private
{
    return dispatch(l, receiver(l, 1), name(l), 2);
}

fn int call_static(State* l) @private
{
    return dispatch(l, receiver(l, raw::lua_upvalueindex(2)), name(l), 1);
}

fn int arithmetic(State* l) @private
{
    Handle* self = receiver(l, 1);
    uint op = (uint)raw::lua_tointegerx(l, raw::lua_upvalueindex(1), null);
    ZString key = bridge::operator_name(self, op);
    if (!key)
    {
        return raw::luaL_error(l, "unsupported Glint arithmetic operator");
    }
    return dispatch(l, self, key, 2);
}

fn int host_error(State* l) @private
{
    return raw::luaL_error(l, "%s", bridge::error(context(l).host));
}

fn int require_native(State* l) @local
{
    if (raw::lua_type(l, 1) != raw::LUA_TSTRING)
    {
        return raw::luaL_error(l, "expected a string module name");
    }
    usz length;
    ZString path = raw::lua_tolstring(l, 1, &length);
    if ((usz)path.len() != length)
    {
        return raw::luaL_error(l, "module name contains a zero byte");
    }
    ZString name = context(l).host.registry.import_name(path.str_view(), true);
    if (!name)
    {
        return raw::luaL_error(l, "cannot resolve native module '%s'", path);
    }
    raw::lua_getfield(l, raw::LUA_REGISTRYINDEX, IMPORTS);
    raw::lua_getfield(l, -1, name);
    return 1;
}

fn int spawn(State* l) @local
{
    return dispatch(l, null, name(l), 1);
}

fn int log_message(State* l) @local
{
    int count = raw::lua_gettop(l);
    raw::luaL_checkstack(l, count * 2 + 4, "too many log arguments");
    for (int i = 1; i <= count; i++)
    {
        if (i > 1)
        {
            raw::lua_pushstring(l, " ");
        }
        raw::luaL_tolstring(l, i, null);
    }
    raw::lua_concat(l, count == 0 ? 0 : count * 2 - 1);
    Value message = input(l, -1);
    return send(l, null, name(l), &message, 1);
}

fn ZString name(State* l) @local
{
    return raw::lua_tolstring(l, raw::lua_upvalueindex(1), null);
}

fn int dispatch(State* l, Handle* self, ZString key, int first) @local
{
    int count = raw::lua_gettop(l) - first + 1;
    // Let Lua own the scratch array so conversion errors require no cleanup.
    Value* args = count > 0 ? raw::lua_newuserdatauv(l, (usz)count * Value::size, 0) : null;
    for (int i = 0; i < count; i++)
    {
        args[i] = input(l, first + i);
        if (args[i].kind == DYNAMIC)
        {
            return raw::luaL_error(l, "unsupported argument type for %s at position %d", key, i + 1);
        }
    }
    return send(l, self, key, args, (usz)count);
}

fn int send(State* l, Handle* self, ZString key, Value* args, usz count) @local
{
    Value result;
    if (!bridge::call(context(l).host, self, key, args, count, &result))
    {
        return host_error(l);
    }
    return push_result(l, &result);
}
