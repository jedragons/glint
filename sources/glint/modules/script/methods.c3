module glint::modules::script;
import glint::meta, luau, luau::raw;
import std::core::mem;

<* Push a type table. The defining module must outlive the VM; no instance is captured. *>
fn void push_statics(Lua* lua, TypeDesc* type, int extra_fields = 0)
{
    int count = extra_fields;
    foreach (&method : type.methods)
    {
        if (method.kind == STATIC)
        {
            count += 1;
        }
    }

    lua.create_table(count);
    Method* general = type.constructor(GENERAL);
    foreach (&method : type.methods)
    {
        if (method.kind != STATIC)
        {
            continue;
        }
        if (method.constructor == DEFAULT && general)
        {
            continue;
        }

        lua.push_light_userdata(type);
        lua.push_light_userdata(method);
        lua.create_c_function(method.name, &call_static, 2);
        lua.set_field(-2, method.name);
    }
}

fn int call_static(Lua* lua) @local
{
    TypeDesc* type = lua.capture();
    Method* method = lua.capture(2);
    if (method.constructor == GENERAL && !lua.top())
    {
        if (Method* empty = type.constructor(DEFAULT))
        {
            method = empty;
        }
    }

    return invoke_method{CallSlot}(lua, type, method, 1, {});
}

<* Decode arguments before resolving the live receiver for the native call. *>
fn int invoke_method(Lua* lua, TypeDesc* type, Method* method, int first, Receiver receiver, int self_index = 1)
    <Receiver> @private
{
    int count = (int)method.parameters.len;
    int supplied = lua.top() - first + 1;
    if (supplied > count || (supplied < count && !method.zero_defaults))
    {
        if (method.zero_defaults)
        {
            lua.raisef("%s.%s expects at most %d arguments", type.name, method.name, count);
        }

        lua.raisef("%s.%s expects %d arguments", type.name, method.name, count);
    }

    // Common calls through Rect.new fit on the stack, including the result.
    raw::luaL_checkstack(lua, count + 4, "reflected method arguments");
    CallSlot[4] slots;
    ulong[4] storage;
    ulong[2] output;
    CallSlot* args = count <= slots.len ? &slots[0] : raw::lua_newuserdata(lua, (usz)count * CallSlot::size);
    foreach (i, param : method.parameters)
    {
        void* data = scratch(lua, param.type, i < storage.len ? &storage[i] : null);
        int index = first + (int)i;
        // Scratch userdata above the original stack top is never an argument.
        if (!method.zero_defaults || (i < supplied && !lua.is_nil(index)))
        {
            if (type.kind == VALUE && method.kind == METHOD && param.type == type)
            {
                read_operand(lua, index, type, data);
            }
            else
            {
                read_value(lua, index, param.type, data);
            }
        }
        args[i] = { param.type, data, param.type.size, null };
    }

    CallSlot result;
    if (method.result && !method.returns_self)
    {
        // A component constructor writes directly into the checked userdata at the stack top.
        void* data = method.result.kind == COMPONENT ? push_detached_storage(lua, method.result) :
            scratch(lua, method.result, &output[0], $Typeof(output)::size);
        result = { method.result, data, method.result.size, null };
    }
    CallSlot* out = result.data ? &result : null;
    CallStatus status;
    $if Receiver == CallSlot:
        status = method.invoke(receiver, args, (usz)count, out);
    $else
        status = receiver.invoke(method, args, (usz)count, out);
    $endif

    if (status == STALE_RECEIVER)
    {
        lua.raisef("%s receiver no longer exists", type.name);
    }
    if (status == ABSENT)
    {
        lua.push_nil();
        return 1;
    }
    if (status == CALL_FAILED)
    {
        if (result.fault_name)
        {
            lua.raisef("native method %s.%s failed: %s", type.name, method.name, result.fault_name);
        }

        lua.raisef("native method %s.%s failed", type.name, method.name);
    }
    if (status != OK)
    {
        lua.raisef("invalid native call to %s.%s", type.name, method.name);
    }

    if (method.returns_self)
    {
        lua.duplicate(self_index);
        return 1;
    }
    if (!result.data)
    {
        return 0;
    }

    if (result.type.kind != COMPONENT)
    {
        push_value(lua, result.type, result.data);
    }

    return 1;
}

// Luau errors unwind past native cleanup. Keep larger or over-aligned temporaries
// rooted in the current VM frame so both success and failure release them.
fn void* scratch(Lua* lua, TypeDesc* type, ulong* local_data = null, usz capacity = ulong::size) @private
{
    if (local_data && type.size <= capacity && type.alignment <= ulong::alignment)
    {
        mem::clear(local_data, (sz)type.size);
        return local_data;
    }
    void* bytes = raw::lua_newuserdata(lua, type.size + type.alignment - 1);
    void* data = mem::aligned_pointer(bytes, (sz)type.alignment);
    mem::clear(data, (sz)type.size);
    return data;
}
