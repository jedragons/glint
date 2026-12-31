module glint::modules::script;
import glint::meta, glint::modules::script::bridge, luau, luau::raw;
import std::core::mem;

// Luau can unwind on any allocation. Root an empty result before transferring
// native ownership; for a component or resource it becomes the proxy itself.
struct Output @private luau::@Type("glint.Component")
{
    Host* host;
    bridge::Value value;
}

fn Output* output(Lua* lua, Host* host) @private
{
    Output* out = lua.create_userdata(Output);
    out.host = host;
    return out;
}

// Numbers, booleans and void results own nothing. They can stay on the
// native stack even when Luau unwinds. Strings, enums and handles need a root.
fn Output* result_slot(Lua* lua, Host* host, TypeDesc* type, Output* local) @private
{
    if (!type) return local;
    switch (type.kind)
    {
        case BOOL:
        case SIGNED_INT:
        case UNSIGNED_INT:
        case FLOAT:
            return local;
        case COMPONENT:
        case RESOURCE:
            check_result_type(lua, host, type);
            return output(lua, host);
        default:
            return output(lua, host);
    }
}

fn int Output.push(&self, Lua* lua)
{
    bridge::Value* value = &self.value;
    switch (value.kind)
    {
        case VOID: return 0;
        case NIL:
            lua.push_nil();
            return 1;
        case BOOL:
            lua.pack(value.number != 0);
            return 1;
        case NUMBER:
            lua.pack(value.number);
            return 1;
        case STRING: lua.pack((String)value.text[:(sz)value.length]);
        case OBJECT:
            Handle* handle = value.handle;
            if (handle.role == VIEW)
            {
                apply_view(lua, handle.type);
                return 1;
            }
            if (handle.type.kind != VALUE) return 1;
            push_table(lua, self.host, handle.type, handle.storage());
        default: lua.raise("unexpected reflected result");
    }
    bridge::dispose(self.host, value);
    lua.remove(-2);
    return 1;
}

fn void Output.luau_destroy(&self)
{
    bridge::dispose(self.host, &self.value);
}

// Receivers and the first operand cover most vector math. Larger literals
// use VM-owned scratch space so failed conversions cannot leak storage.
struct Operand @private
{
    Handle handle;
    ValueBuffer buffer;
}

fn bridge::Value argument(Lua* lua, Host* host, int index, TypeDesc* type, bool strict = false,
    Operand* local = null) @private
{
    if (type && type.kind == VALUE && (lua.is_table(index) || lua.is_userdata(index)))
    {
        return table_input(lua, host, index, type, strict, local);
    }
    return input(lua, index);
}

fn bridge::Value input(Lua* lua, int index) @private
{
    switch (raw::lua_type(lua, index))
    {
        case raw::LUA_TNIL: return { .kind = NIL };
        case raw::LUA_TBOOLEAN: return { .kind = BOOL, .number = lua.boolean(index) ? 1.0 : 0.0 };
        case raw::LUA_TNUMBER: return { .kind = NUMBER, .number = raw::lua_tonumber(lua, index) };
        case raw::LUA_TSTRING:
            String text = lua.check_string(index);
            return { .kind = STRING, .text = (ZString)text.ptr, .length = (usz)text.len };
        case raw::LUA_TUSERDATA:
            if (Output* object = lua.try_borrow_userdata(Output, index))
            {
                return { .kind = OBJECT, .handle = object.value.handle };
            }
    }
    return { .kind = DYNAMIC };
}

// The converted literal is borrowed for the duration of dispatch.
fn bridge::Value table_input(Lua* lua, Host* host, int index, TypeDesc* type, bool strict = false,
    Operand* local = null, Handle* parent = null, usz offset = 0) @private
{
    bool empty = lua.is_none_or_nil(index);
    if (!empty) index = lua.absolute(index);
    Handle* handle;
    void* data;
    if (local && local.buffer.accepts(type))
    {
        handle = &local.handle;
        data = &local.buffer;
    }
    else
    {
        handle = lua.create_userdata(Handle, type.size + type.alignment - 1);
        data = mem::aligned_pointer(handle + 1, (sz)type.alignment);
    }
    *handle = host.borrow(BORROWED, type, data);
    if (parent)
    {
        char* source = parent.resolve();
        if (!source) lua.raise(bridge::error(host));
        mem::copy(data, source + offset, (sz)type.size);
    }
    else
    {
        mem::clear(data, (sz)type.size);
    }
    if (!empty) read_fields(lua, host, index, type, data, strict);
    return { .kind = OBJECT, .handle = handle };
}

<*
 Names cross a NUL-terminated C boundary. Numeric keys and truncated aliases are invalid.
 @require lua != null
*>
fn ZString check_name(Lua* lua, int index) @private
{
    raw::luaL_checktype(lua, index, raw::LUA_TSTRING);
    String bytes = lua.check_string(index);
    ZString name = (ZString)bytes.ptr;
    if (name.len() != bytes.len) lua.raise("name contains a zero byte");
    return name;
}

fn void push_table(Lua* lua, Host* host, TypeDesc* type, char* data) @private
{
    raw::luaL_checkstack(lua, 5, "nested value");
    lua.create_table((int)type.fields.len);
    foreach (field : type.fields)
    {
        if (field.type.kind == VALUE)
        {
            push_table(lua, host, field.type, data + field.offset);
        }
        else
        {
            Output local;
            Output* out = result_slot(lua, host, field.type, &local);
            if (!host.encode(field.type, data + field.offset, &out.value)) lua.raise(bridge::error(host));
            out.push(lua);
        }
        raw::lua_rawsetfield(lua, -2, field.name);
    }
    lua.registry_value_by_ptr(type);
    lua.set_metatable();
}

fn void read_fields(Lua* lua, Host* host, int index, TypeDesc* type, char* data, bool strict) @local
{
    raw::luaL_checkstack(lua, 5, "nested value");
    bool view = lua.is_userdata(index);
    if (view || strict)
    {
        // Only registered native views may run accessors. Operators require
        // complete typed values, while ordinary arguments accept literals.
        if (!raw::lua_getmetatable(lua, index)) lua.raisef("expected a %s value", type.name);
        if (view)
        {
            lua.raw_get(raw::LUA_REGISTRYINDEX);
            if (lua.pointer(-1) != type) lua.raisef("expected a %s view", type.name);
            lua.pop();
        }
        else
        {
            lua.registry_value_by_ptr(type);
            if (!raw::lua_rawequal(lua, -1, -2)) lua.raisef("expected a %s value", type.name);
            lua.pop(2);
        }
        foreach (field : type.fields)
        {
            if (view)
            {
                lua.get_field(index, field.name);
            }
            else
            {
                raw::lua_rawgetfield(lua, index, field.name);
            }
            read_field(lua, host, field.type, data + field.offset);
            lua.pop();
        }
        return;
    }

    lua.check_table(index);
    lua.push_nil();
    while (raw::lua_next(lua, index))
    {
        ZString name = check_name(lua, -2);
        Field* field = type.field(name);
        if (!field) lua.raisef("unknown field %s.%s", type.name, name);
        if (field.readonly) lua.raisef("%s.%s is read-only", type.name, name);
        read_field(lua, host, field.type, data + field.offset);
        lua.pop();
    }
}

fn void read_field(Lua* lua, Host* host, TypeDesc* type, void* data) @local
{
    if (type.kind == VALUE)
    {
        read_fields(lua, host, lua.top(), type, data, false);
        return;
    }
    bridge::Value value = input(lua, -1);
    if (!host.decode(&value, type, data)) lua.raise(bridge::error(host));
}
