module glint::modules::script;
import glint::core, glint::meta, glint::modules::script::bridge, luau, luau::raw;

char standalone_key @local;

struct Arguments @private
{
    bridge::Value[4] local;
    Operand operand;
}

<*
 Push a type table. The defining module must outlive the VM; no instance is captured.
 @require lua != null && type != null
*>
fn void push_statics(Lua* lua, TypeDesc* type, int extra_fields = 0)
{
    lua.create_table(extra_fields + (int)type.methods.len);
    Method* general = type.constructor(GENERAL);
    foreach (&method : type.methods)
    {
        if (method.kind != STATIC || (method.constructor == DEFAULT && general)) continue;
        lua.push_light_userdata(type);
        lua.push_light_userdata(method);
        lua.create_c_function(method.name, &call_static, 2);
        lua.set_field(-2, method.name);
    }
    if (type.constants.len)
    {
        lua.create_table();
        lua.push_light_userdata(type);
        lua.create_c_function("__index", &constant_index, 1);
        lua.set_field(-2, "__index");
        lua.set("__metatable", type.name);
        lua.set_metatable();
        raw::lua_setreadonly(lua, -1, 1);
    }
}

<*
 Translate Luau table arguments before entering the VM-independent dispatcher.
 @require self != null && method != null
*>
fn int dispatch(Lua* lua, Handle* self, Method* method, int first, int receiver = 1, int top = 0) @private
{
    int count = (top ? top : lua.top()) - first + 1;
    Arguments storage;
    TypeDesc* strict = self.type.kind == VALUE && method.kind == METHOD ? self.type : null;
    bridge::Value[] args = storage.read(lua, self.host, method.parameters, first, count, strict);
    Output result;
    ValueBuffer buffer;
    if (buffer.accepts(method.result) && !method.returns_self)
    {
        if (!self.invoke(method, args, &result.value, &buffer)) lua.raise(bridge::error(self.host));
        if (result.value.kind == NIL) return result.push(lua);
        push_table(lua, self.host, method.result, (char*)&buffer);
        return 1;
    }
    Output* out = method.returns_self ? &result : result_slot(lua, self.host, method.result, &result);
    if (!self.invoke(method, args, &out.value)) lua.raise(bridge::error(self.host));
    if (out.value.handle == self)
    {
        // A fluent call must return the original proxy, including for a
        // singleton borrowed only for this call.
        bridge::dispose(self.host, &out.value);
        lua.duplicate(receiver);
        return 1;
    }
    return out.push(lua);
}

// The slice and its first literal operand borrow this storage until dispatch returns.
fn bridge::Value[] Arguments.read(&self, Lua* lua, Host* host, Parameter[] params, int first, int count,
    TypeDesc* strict = null)
{
    if (params.len && params[0].type.kind == CONTEXT)
    {
        params = params[1..];
    }
    raw::luaL_checkstack(lua, count + 6, "reflected arguments");
    bridge::Value* args = count <= self.local.len ? &self.local[0] :
        raw::lua_newuserdata(lua, (usz)count * bridge::Value::size);
    for (int i = 0; i < count; i++)
    {
        TypeDesc* type = i < params.len ? params[i].type : null;
        args[i] = argument(lua, host, first + i, type, type == strict, !i ? &self.operand : null);
    }
    return args[:count];
}

fn int write_member(Lua* lua, Handle* self) @private
{
    ZString key = check_name(lua, 2);
    Field* field = self.type.field(key);
    bridge::Value value;
    if (field && field.type.kind == VALUE && !field.readonly && lua.is_table(3))
    {
        // Partial assignments preserve omitted fields. Decode into a copy
        // before asking the bridge to revalidate and commit the write.
        value = table_input(lua, self.host, 3, field.type, false, null, self, field.offset);
    }
    else
    {
        Method* setter = field ? null : self.type.method(key, SETTER);
        TypeDesc* type = field ? field.type : (setter ? setter.parameters[^1].type : null);
        value = argument(lua, self.host, 3, type);
    }
    bool dynamic;
    if (!bridge::set(self, key, &value, &dynamic)) lua.raise(bridge::error(self.host));
    return 0;
}

fn Host* script_host(Lua* lua) @private
{
    if (Runtime* rt = runtime(lua)) return &rt.host;
    // Standalone math bindings may run in a caller-created Luau state.
    lua.registry_value_by_ptr(&standalone_key);
    Host* host = lua.pointer(-1);
    lua.pop();
    if (!host)
    {
        host = lua.create_userdata(Host);
        host.allocator = core::malloc_allocator();
        lua.set_registry_value_by_ptr(&standalone_key);
    }
    return host;
}

fn int constant_index(Lua* lua) @local
{
    TypeDesc* type = lua.capture();
    ZString name = check_name(lua, 2);
    foreach (item : type.constants)
    {
        if (item.name != name) continue;
        // Constants are immutable values; Luau receives a fresh table.
        push_table(lua, script_host(lua), type, item.data);
        return 1;
    }
    lua.push_nil();
    return 1;
}

fn int call_static(Lua* lua) @local
{
    TypeDesc* type = lua.capture();
    Handle self = script_host(lua).borrow(NAMESPACE, type);
    Method* method = lua.capture(2);
    if (method.constructor == GENERAL && !lua.top()) method = self.select_method(method.name, 0);
    return dispatch(lua, &self, method, 1);
}
