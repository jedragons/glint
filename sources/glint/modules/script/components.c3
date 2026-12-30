module glint::modules::script;
import glint::ecs, glint::meta, luau, luau::raw;
import std::core::mem;

struct ComponentBinding @local
{
    World* world;
    Component id;
    TypeDesc* type;
}

struct ComponentHandle @local luau::@Type("glint.Component")
{
    ComponentRef ref;
    TypeDesc* type;
}

<* Look up metadata lazily: modules can register components after script initialization. *>
fn void bind_components(Lua* lua, int world_ctx) @private
{
    if (lua.create_metatable(ComponentHandle::get_tag("luau")))
    {
        lua.add_methods({ { "__index", &component_index }, { "__newindex", &component_newindex } });
        lua.set("__metatable", "glint.Component");
    }
    lua.pop();
    lua.set_global_table("Component", { { "find", &find_component } }, world_ctx);
}

fn int find_component(Lua* lua) @local
{
    World* world = lua.capture();
    ZString name = check_name(lua, 1);
    Component id = world.find_component(name);
    TypeDesc* type = world.component_meta(id);
    if (!type) lua.raisef("no reflected component named '%s'", name);
    // Components with destructors need ownership-aware constructors and copies.
    if (world.component_desc(id).destroy) lua.raisef("%s requires native lifetime management", name);

    ComponentBinding* binding = lua.create_userdata(ComponentBinding);
    *binding = { world, id, type };
    int context = lua.top();
    lua.create_table(4);
    lua.add_methods({
        { "set", &component_set },
        { "get", &component_get },
        { "has", &component_has },
        { "remove", &component_remove },
    }, context);
    return 1;
}

fn int component_set(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    Entity entity = check_live_entity(lua, binding.world);
    bool empty = lua.is_none_or_nil(2);
    ComponentHandle* handle = lua.create_userdata(ComponentHandle);
    int output = lua.top();
    void* data = null;
    if (!empty)
    {
        if (lua.is_userdata(2))
        {
            ComponentHandle* source = lua.borrow_userdata(ComponentHandle, 2);
            data = source.resolve(lua);
            if (source.type != binding.type) lua.raisef("expected a %s component", binding.type.name);
        }
        else
        {
            data = scratch(lua, binding.type);
            read_value(lua, 2, binding.type, data);
        }
    }
    if (!entity.set(binding.id, data)) lua.raisef("could not set %s component", binding.type.name);
    lua.set_top(output);
    *handle = { entity.ref(binding.id), binding.type };
    return 1;
}

fn int component_get(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    Entity entity = check_live_entity(lua, binding.world);
    ComponentRef ref = entity.ref(binding.id);
    if (!ref.instance) lua.raisef("entity has no %s component", binding.type.name);
    lua.pack((ComponentHandle){ ref, binding.type });
    return 1;
}

fn int component_has(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    lua.pack(check_live_entity(lua, binding.world).get(binding.id) != null);
    return 1;
}

fn int component_remove(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    check_live_entity(lua, binding.world).remove(binding.id);
    return 0;
}

fn int component_index(Lua* lua) @local
{
    ComponentHandle* handle = lua.borrow_userdata(ComponentHandle, 1);
    char* data = handle.resolve(lua);
    ZString name = check_name(lua, 2);
    TypeDesc* type = handle.type;
    Field* field = type.field(name);
    if (field)
    {
        push_value(lua, field.type, data + field.offset);
        return 1;
    }
    Method* getter = type.method(name, GETTER);
    if (getter) return invoke(lua, handle, getter, 3);
    Method* method = type.method(name, METHOD);
    if (!method) lua.raisef("unknown member %s.%s", type.name, name);
    // One unbound function per static method, shared by every live receiver.
    lua.registry_value_by_ptr(method);
    if (lua.is_nil(-1))
    {
        lua.pop();
        lua.push_light_userdata(method);
        lua.create_c_function(method.name, &call_method, 1);
        lua.duplicate();
        lua.set_registry_value_by_ptr(method);
    }
    return 1;
}

fn int component_newindex(Lua* lua) @local
{
    ComponentHandle* handle = lua.borrow_userdata(ComponentHandle, 1);
    handle.resolve(lua);
    ZString name = check_name(lua, 2);
    TypeDesc* type = handle.type;
    Field* field = type.field(name);
    if (field)
    {
        if (field.readonly) lua.raisef("%s.%s is read-only", type.name, name);
        ulong local_data;
        void* data = scratch(lua, field.type, &local_data);
        if (field.type.kind == VALUE)
        {
            // Preserve omitted, hidden and read-only subfields on assignment.
            mem::copy(data, handle.resolve(lua) + field.offset, (sz)field.type.size);
        }
        read_value(lua, 3, field.type, data);
        mem::copy(handle.resolve(lua) + field.offset, data, (sz)field.type.size);
        return 0;
    }
    Method* setter = type.method(name, SETTER);
    if (setter) return invoke(lua, handle, setter, 3);
    if (type.method(name, GETTER)) lua.raisef("%s.%s is read-only", type.name, name);
    raw::luaL_error(lua, "unknown writable field %s.%s", type.name, name);
}

fn int call_method(Lua* lua) @local
{
    ComponentHandle* handle = lua.borrow_userdata(ComponentHandle, 1);
    handle.resolve(lua);
    Method* method = lua.capture();
    if (handle.type.method(method.name, METHOD) != method)
    {
        lua.raisef("invalid %s receiver for %s", handle.type.name, method.name);
    }
    return invoke(lua, handle, method, 2);
}

fn int invoke(Lua* lua, ComponentHandle* handle, Method* method, int first) @local
{
    return invoke_method{ComponentRef}(lua, handle.type, method, first, handle.ref);
}

fn char* ComponentHandle.resolve(&self, Lua* lua)
{
    char* data = self.ref.resolve();
    if (!data) lua.raisef("%s component no longer exists", self.type.name);
    return data;
}

<* Decode arguments before resolving the live receiver for the native call. *>
fn int invoke_method(Lua* lua, TypeDesc* type, Method* method, int first, Receiver receiver, int self_index = 1)
    <Receiver> @private
{
    int count = (int)method.parameters.len;
    if (lua.top() - first + 1 != count)
    {
        lua.raisef("%s.%s expects %d arguments", type.name, method.name, count);
    }
    // Keep ordinary scalar properties and single-argument methods allocation-free.
    raw::luaL_checkstack(lua, count + 4, "reflected method arguments");
    CallSlot single;
    ulong arg_data, result_data;
    CallSlot* args = count <= 1 ? &single : raw::lua_newuserdata(lua, (usz)count * CallSlot::size);
    foreach (i, param : method.parameters)
    {
        void* data = scratch(lua, param.type, count == 1 ? &arg_data : null);
        read_value(lua, first + (int)i, param.type, data);
        args[i] = { param.type, data, param.type.size };
    }
    CallSlot result;
    if (method.result && !method.returns_self)
    {
        result = { method.result, scratch(lua, method.result, &result_data), method.result.size };
    }
    CallStatus status = receiver.invoke(method, args, (usz)count, result.data ? &result : null);
    if (status == STALE_RECEIVER) lua.raisef("%s receiver no longer exists", type.name);
    if (status == CALL_FAILED) lua.raisef("native method %s.%s failed", type.name, method.name);
    if (status != OK) lua.raisef("invalid native call to %s.%s", type.name, method.name);
    if (method.returns_self)
    {
        lua.duplicate(self_index);
        return 1;
    }
    if (!result.data) return 0;
    push_value(lua, result.type, result.data);
    return 1;
}

// Luau errors unwind past native cleanup. Keep larger or over-aligned temporaries
// rooted in the current VM frame so both success and failure release them.
fn void* scratch(Lua* lua, TypeDesc* type, ulong* local_data = null) @local
{
    if (local_data && type.size <= ulong::size && type.alignment <= ulong::alignment)
    {
        *local_data = 0;
        return local_data;
    }
    void* bytes = raw::lua_newuserdata(lua, type.size + type.alignment - 1);
    void* data = mem::aligned_pointer(bytes, (sz)type.alignment);
    mem::clear(data, (sz)type.size);
    return data;
}
