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
    // Only a detached value has a zero instance. Its bytes follow this header.
    ComponentRef ref;
    TypeDesc* type;
}

<* Push the component's statics and ECS operations. The world must be bound to this VM. *>
fn void push_component_type(Lua* lua, World* world, Component id)
{
    Runtime* rt = runtime(lua);
    if (!world || !rt || rt.world != world)
    {
        lua.raise("component world is not bound to this VM");
    }

    TypeDesc* type = check_component_type(lua, world, id);
    ComponentBinding* binding = lua.create_userdata(ComponentBinding);
    *binding = { world, id, type };
    int context = lua.top();
    push_statics(lua, type, 4);
    lua.add_methods({
        { "set", &component_set },
        { "get", &component_get },
        { "has", &component_has },
        { "remove", &component_remove },
    }, context);
    lua.remove(context);
}

<* Push a VM-owned copy of a registered component. The source is borrowed only for this call. *>
fn void push_detached_component(Lua* lua, CallSlot value)
{
    TypeDesc* type = value.type;
    if (!type || type.kind != COMPONENT || !value.data || value.size < type.size)
    {
        lua.raise("expected a complete component value");
    }
    mem::copy(push_detached_storage(lua, type), value.data, (sz)type.size);
}

<* Check native lifetime requirements before a constructor can run or bytes can be copied. *>
fn void* push_detached_storage(Lua* lua, TypeDesc* type) @private
{
    Runtime* rt = runtime(lua);
    if (!rt || !rt.world)
    {
        lua.raise("no component world bound to this VM");
    }

    Component id = rt.world.find_component(type.name);
    if (check_component_type(lua, rt.world, id) != type)
    {
        lua.raisef("incompatible component %s", type.name);
    }

    ComponentHandle* handle = lua.create_userdata(ComponentHandle, type.size + type.alignment - 1);
    handle.type = type;
    return handle.resolve(lua);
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
    if (!world.component_meta(id))
    {
        lua.raisef("no reflected component named '%s'", name);
    }

    push_component_type(lua, world, id);
    return 1;
}

fn TypeDesc* check_component_type(Lua* lua, World* world, Component id) @local
{
    TypeDesc* type = world.component_meta(id);
    if (!type)
    {
        lua.raise("expected a registered reflected component");
    }

    // Components with destructors need ownership-aware constructors and copies.
    if (world.component_desc(id).destroy)
    {
        lua.raisef("%s requires native lifetime management", type.name);
    }

    return type;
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
    // One unbound function per instance method, shared by every live receiver.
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
    if (!handle.ref.instance)
    {
        CallSlot receiver = { handle.type, handle.resolve(lua), handle.type.size, null };
        return invoke_method{CallSlot}(lua, handle.type, method, first, receiver);
    }
    return invoke_method{ComponentRef}(lua, handle.type, method, first, handle.ref);
}

fn char* ComponentHandle.resolve(&self, Lua* lua)
{
    if (!self.ref.instance)
    {
        return mem::aligned_pointer(self + 1, (sz)self.type.alignment);
    }

    char* data = self.ref.resolve();
    if (!data)
    {
        lua.raisef("%s component no longer exists", self.type.name);
    }

    return data;
}
