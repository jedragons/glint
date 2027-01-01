module glint::modules::script::lua;
import glint::ecs, glint::modules::script::bridge, lua::raw;

const ZString HANDLE @private = "glint.handle";
const ZString IMPORTS @private = "glint.imports";
const ZString FIELDS @local = "glint.entity.fields";

struct Publication @local
{
    ZString name;
    Handle* handle;
}

<* May run inside a Lua call when the host destroys or reattaches an entity. *>
fn void forget(Vm* vm, Id id)
{
    if (!vm || id == (Id)0)
    {
        return;
    }

    State* l = vm.state;
    int top = raw::lua_gettop(l);
    raw::lua_getfield(l, raw::LUA_REGISTRYINDEX, FIELDS);
    // Avoid inserting a new key during teardown.
    if (raw::lua_rawgeti(l, -1, (long)id) == raw::LUA_TTABLE)
    {
        raw::lua_pushnil(l);
        raw::lua_rawseti(l, -3, (long)id);
    }
    raw::lua_settop(l, top);
}

fn void register_handles(State* l) @private
{
    raw::lua_createtable(l, 0, 0);
    raw::lua_setfield(l, raw::LUA_REGISTRYINDEX, FIELDS);

    raw::luaL_newmetatable(l, HANDLE);
    raw::lua_pushboolean(l, 0);
    raw::lua_setfield(l, -2, "__metatable");
    raw::lua_pushcfunction(l, &finalize);
    raw::lua_setfield(l, -2, "__gc");
    raw::lua_pushcfunction(l, &read_field);
    raw::lua_setfield(l, -2, "__index");
    raw::lua_pushcfunction(l, &write_field);
    raw::lua_setfield(l, -2, "__newindex");
    foreach (i, name : (ZString[]){ "__add", "__sub", "__mul", "__div" })
    {
        raw::lua_pushinteger(l, (long)i + 1);
        raw::lua_pushcclosure(l, &arithmetic, 1);
        raw::lua_setfield(l, -2, name);
    }
    raw::lua_pop(l, 1);
}

// Keep longjmp inside this callback so the host can finish its own cleanup.
fn bool publish(void* user, ZString name, Handle* handle) @private
{
    Publication entry = { name, handle };
    bool ok = protect(user, &publish_global, &entry);
    if (entry.handle)
    {
        bridge::release(entry.handle);
    }
    return ok;
}

fn Handle* receiver(State* l, int idx) @private
{
    Handle** slot = raw::luaL_checkudata(l, idx, HANDLE);
    if (!*slot)
    {
        raw::luaL_error(l, "released Glint handle");
    }
    return *slot;
}

fn Value input(State* l, int idx) @private
{
    switch (raw::lua_type(l, idx))
    {
        case raw::LUA_TNIL:
            return { .kind = NIL };
        case raw::LUA_TBOOLEAN:
            return { .kind = BOOL, .number = (double)raw::lua_toboolean(l, idx) };
        case raw::LUA_TNUMBER:
            return { .kind = NUMBER, .number = raw::lua_tonumberx(l, idx, null) };
        case raw::LUA_TSTRING:
            usz length;
            ZString text = raw::lua_tolstring(l, idx, &length);
            return { .kind = STRING, .text = text, .length = length };
        case raw::LUA_TUSERDATA:
            Handle** slot = raw::luaL_testudata(l, idx, HANDLE);
            if (slot && *slot)
            {
                return { .kind = OBJECT, .handle = *slot };
            }
    }
    return { .kind = DYNAMIC };
}

// Copying strings and allocating userdata may throw. Keep ownership outside
// the protected region until the VM has a finalizable reference.
fn int push_result(State* l, Value* result) @private
{
    int count = result.kind == VOID ? 0 : 1;
    raw::lua_pushcfunction(l, &encode);
    raw::lua_pushlightuserdata(l, result);
    int status = raw::lua_pcall(l, 1, count, 0);
    bridge::dispose(context(l).host, result);
    if (status != raw::LUA_OK)
    {
        return raw::lua_error(l);
    }
    return count;
}

fn int publish_global(State* l) @local
{
    Publication* entry = raw::lua_touserdata(l, 1);
    raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, raw::LUA_RIDX_GLOBALS);
    raw::lua_pushstring(l, entry.name);
    push_handle(l, &entry.handle);
    raw::lua_getfield(l, raw::LUA_REGISTRYINDEX, IMPORTS);
    raw::lua_pushvalue(l, -2);
    raw::lua_setfield(l, -2, entry.name);
    raw::lua_pop(l, 1);
    raw::lua_rawset(l, -3);
    return 0;
}

fn int encode(State* l) @local
{
    Value* value = raw::lua_touserdata(l, 1);
    switch (value.kind)
    {
        case VOID:
            return 0;
        case NIL:
            raw::lua_pushnil(l);
        case BOOL:
            raw::lua_pushboolean(l, value.number != 0.0 ? 1 : 0);
        case NUMBER:
            raw::lua_pushnumber(l, value.number);
        case STRING:
            raw::lua_pushlstring(l, (char*)value.text, value.length);
        case OBJECT:
            push_handle(l, &value.handle);
        default:
            return raw::luaL_error(l, "invalid Glint result");
    }
    return 1;
}

fn void push_handle(State* l, Handle** owned) @local
{
    Handle** slot = raw::lua_newuserdatauv(l, Handle*::size, 0);
    *slot = null;
    raw::luaL_setmetatable(l, HANDLE);
    *slot = *owned;
    *owned = null;
}

fn int finalize(State* l) @local
{
    Handle** slot = raw::lua_touserdata(l, 1);
    if (*slot)
    {
        bridge::release(*slot);
        *slot = null;
    }
    return 0;
}

fn int read_field(State* l) @local
{
    Handle* self = receiver(l, 1);
    ZString key = field_name(l);
    Value result;
    if (!bridge::get(self, key, &result))
    {
        return host_error(l);
    }

    Tag kind = result.kind;
    if (kind != METHOD && kind != STATIC && kind != DYNAMIC)
    {
        return push_result(l, &result);
    }
    bridge::dispose(context(l).host, &result);
    if (kind == DYNAMIC)
    {
        if (fields(l, self, false))
        {
            raw::lua_getfield(l, -1, key);
        }
        return 1;
    }

    raw::lua_pushvalue(l, 2);
    if (kind == STATIC)
    {
        raw::lua_pushvalue(l, 1);
        raw::lua_pushcclosure(l, &call_static, 2);
    }
    else
    {
        raw::lua_pushcclosure(l, &call_method, 1);
    }
    return 1;
}

fn int write_field(State* l) @local
{
    Handle* self = receiver(l, 1);
    ZString key = field_name(l);
    Value value = input(l, 3);
    bool dynamic;
    if (!bridge::set(self, key, &value, &dynamic))
    {
        return host_error(l);
    }
    if (dynamic && fields(l, self, value.kind != NIL))
    {
        raw::lua_pushvalue(l, 3);
        raw::lua_setfield(l, -2, key);
    }
    return 0;
}

fn ZString field_name(State* l) @local
{
    if (raw::lua_type(l, 2) != raw::LUA_TSTRING)
    {
        raw::luaL_error(l, "expected a string member name");
    }
    usz length;
    ZString key = raw::lua_tolstring(l, 2, &length);
    if ((usz)key.len() != length)
    {
        raw::luaL_error(l, "member name contains a zero byte");
    }
    return key;
}

// Different userdata can refer to the same entity. Keep the generation in
// the registry key so a reused world slot starts with no script fields.
fn bool fields(State* l, Handle* self, bool create) @local
{
    long id = (long)bridge::id(self);
    raw::lua_getfield(l, raw::LUA_REGISTRYINDEX, FIELDS);
    if (raw::lua_rawgeti(l, -1, id) == raw::LUA_TTABLE)
    {
        return true;
    }
    if (!create)
    {
        return false;
    }
    raw::lua_pop(l, 1);
    raw::lua_createtable(l, 0, 1);
    raw::lua_pushvalue(l, -1);
    raw::lua_rawseti(l, -3, id);
    return true;
}
