module glint::modules::script::lua;
import glint::modules::script::bridge, lua::raw;

fn int globals(State* l) @private
{
    ZString[] names = { "log_trace", "log_debug", "log_info", "log_warn", "log_error", "log_fatal" };
    raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, raw::LUA_RIDX_GLOBALS);
    raw::lua_createtable(l, 0, 0);
    raw::lua_setfield(l, raw::LUA_REGISTRYINDEX, IMPORTS);
    raw::lua_pushstring(l, "require");
    raw::lua_pushcfunction(l, &require_module);
    raw::lua_rawset(l, -3);
    foreach (name : names)
    {
        raw::lua_pushstring(l, name);
        raw::lua_pushvalue(l, -1);
        raw::lua_pushcclosure(l, &log_message, 1);
        raw::lua_rawset(l, -3);
    }
    return 0;
}

// Keep the importer alive for later callbacks and tail calls. All other global
// reads and writes still go through the shared globals table.
fn void bind_require(State* l, ZString path) @private
{
    raw::lua_createtable(l, 0, 1);
    raw::lua_pushstring(l, path);
    raw::lua_pushcclosure(l, &require_module, 1);
    raw::lua_setfield(l, -2, "require");

    raw::lua_createtable(l, 0, 2);
    raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, raw::LUA_RIDX_GLOBALS);
    raw::lua_setfield(l, -2, "__index");
    raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, raw::LUA_RIDX_GLOBALS);
    raw::lua_setfield(l, -2, "__newindex");
    raw::lua_setmetatable(l, -2);
    raw::lua_setupvalue(l, -2, 1);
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

fn int require_module(State* l) @local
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
    Vm* vm = context(l);
    Host* host = vm.host;
    String specifier = path.str_view();
    ZString from = raw::lua_tolstring(l, raw::lua_upvalueindex(1), null);
    bool native = specifier.len >= 7 && specifier[:7].compare_to_ignore_case("@glint/") == 0;
    if (!native && from && host.import_script)
    {
        // Nested loads must use the active coroutine's stack.
        State* previous = vm.state;
        vm.state = l;
        int ref = host.import_script(host.loader, from.str_view(), specifier);
        vm.state = previous;
        if (ref <= 0)
        {
            return host_error(l);
        }
        raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, ref);
        return 1;
    }
    ZString name = host.import_name(specifier, true);
    if (!name)
    {
        return raw::luaL_error(l, "cannot resolve native module '%s'", path);
    }
    raw::lua_getfield(l, raw::LUA_REGISTRYINDEX, IMPORTS);
    raw::lua_getfield(l, -1, name);
    return 1;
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
