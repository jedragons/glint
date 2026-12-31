module glint::modules::script;
import glint::meta, luau, luau::raw;

struct ValueReceiver @local
{
    Lua* lua;
    TypeDesc* type;
}

<*
 Register the standalone metatable on top, leaving it there. Reflected results
 use this metatable. Publish constructors separately with push_statics.
 As with statics, the defining module must outlive the VM.
 @require lua != null && type != null
 @require lua.is_table(-1)
*>
fn void register_value(Lua* lua, TypeDesc* type)
{
    lua.create_table();
    install_value_methods(lua, type, true);
    lua.set_field(-2, "__index");
    lua.set("__metatable", type.name);
    lua.duplicate();
    lua.set_registry_value_by_ptr(type);
}

<*
 Register a userdata metatable on top, preserving its checked __index.
 Resolve each field against the live parent and delegate unhandled keys
 to value_method after the same liveness check. Register the standalone
 metatable too so method results retain their methods and operators.
 @require lua != null && type != null
 @require lua.is_table(-1)
*>
fn void register_value_view(Lua* lua, TypeDesc* type)
{
    if (!type.fields.len)
    {
        lua.raisef("%s views need a checked field", type.name);
    }

    install_value_methods(lua, type, false);
    lua.duplicate();
    lua.push_light_userdata(type);
    lua.raw_set(raw::LUA_REGISTRYINDEX);
}

<*
 Finish a view's __index with the unbound method or nil for an unknown key.
 @require lua != null && type != null
*>
fn int value_method(Lua* lua, TypeDesc* type)
{
    Method* method = type.method(check_name(lua, 2), METHOD);
    if (method)
    {
        lua.registry_value_by_ptr(method);
    }
    else
    {
        lua.push_nil();
    }
    return 1;
}

// Share one closure per descriptor across both metatables and both call syntaxes.
fn void install_value_methods(Lua* lua, TypeDesc* type, bool standalone) @local
{
    if (type.kind != VALUE)
    {
        lua.raisef("%s is not a value type", type.name);
    }

    int metatable = lua.absolute(standalone ? -2 : -1);
    foreach (&method : type.methods)
    {
        if (method.kind != METHOD)
        {
            continue;
        }

        lua.registry_value_by_ptr(method);
        if (lua.is_nil(-1))
        {
            lua.pop();
            lua.push_light_userdata(type);
            lua.push_light_userdata(method);
            lua.create_c_function(method.name, &call_value_method, 2);
            lua.duplicate();
            lua.set_registry_value_by_ptr(method);
        }
        if (standalone)
        {
            lua.duplicate();
            lua.set_field(-3, method.name);
        }
        switch (method.operator_kind)
        {
            case NONE:
                lua.pop();
            case ADD:
                lua.set_field(metatable, "__add");
            case SUB:
                lua.set_field(metatable, "__sub");
            case MUL:
                lua.set_field(metatable, "__mul");
            case DIV:
                lua.set_field(metatable, "__div");
        }
    }
}

fn int call_value_method(Lua* lua) @local
{
    TypeDesc* type = lua.capture();
    Method* method = lua.capture(2);
    return invoke_method{ValueReceiver}(lua, type, method, 2, { lua, type });
}

fn CallStatus ValueReceiver.invoke(self, Method* method, CallSlot* args, usz count, CallSlot* result)
{
    int top = self.lua.top();
    defer self.lua.set_top(top);
    ulong[2] storage;
    void* data = scratch(self.lua, self.type, &storage[0], $Typeof(storage)::size);
    read_operand(self.lua, 1, self.type, data);
    return method.invoke({ self.type, data, self.type.size, null }, args, count, result);
}
