module glint::modules::script;
import glint::ecs, glint::meta, luau, luau::raw;
import std::core::mem;

struct ComponentBinding @local
{
    World* world;
    Component id;
    TypeDesc* type;
    bool typed;
}

struct ComponentHandle @local luau::@Type("glint.Component")
{
    // Only a detached value has a zero instance. Its bytes follow this header.
    ComponentRef ref;
    TypeDesc* type;
    CallContext context;
    bool owned;
}

<* Push the component's statics and ECS operations. The world must be bound to this VM. *>
fn void push_component_type(Lua* lua, World* world, Component id, bool typed = false)
{
    Runtime* rt = runtime(lua);
    if (!world || !rt || rt.world != world)
    {
        lua.raise("component world is not bound to this VM");
    }

    TypeDesc* type = check_component_type(lua, world, id);
    ComponentBinding* binding = lua.create_userdata(ComponentBinding);
    *binding = { world, id, type, typed };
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
    if (type.alive && !type.alive(value.data))
    {
        lua.raisef("%s is no longer alive", type.name);
    }
    void* data = push_detached_storage(lua, type);
    mem::copy(data, value.data, (sz)type.size);
    if (type.retain)
    {
        type.retain(data);
    }
    finish_handle(lua);
}

<* Check native lifetime requirements before a constructor can run or bytes can be copied. *>
fn void* push_detached_storage(Lua* lua, TypeDesc* type) @private
{
    Runtime* rt = runtime(lua);
    if (!rt || !rt.world)
    {
        lua.raise("no component world bound to this VM");
    }

    if (type.kind == COMPONENT && check_component_type(lua, rt.world, rt.world.find_component(type.name)) != type)
    {
        lua.raisef("incompatible component %s", type.name);
    }
    if (type.kind == RESOURCE && !type.alive)
    {
        lua.raisef("resource %s requires @Alive", type.name);
    }

    ComponentHandle* handle = lua.create_userdata(ComponentHandle, type.size + type.alignment - 1);
    handle.type = type;
    handle.context = call_context(lua, type);
    return handle.storage();
}

<*
 Arm destruction only once a successful native call has transferred ownership.
 @require lua != null
*>
fn void finish_handle(Lua* lua) @private
{
    ComponentHandle* handle = lua.pointer(-1);
    handle.owned = true;
    handle.resolve(lua);
}

fn void read_handle(Lua* lua, int index, TypeDesc* type, void* data) @private
{
    ComponentHandle* source = lua.borrow_userdata(ComponentHandle, index);
    if (source.type != type)
    {
        lua.raisef("expected a %s handle", type.name);
    }
    mem::copy(data, source.resolve(lua), (sz)type.size);
}

fn void ComponentHandle.luau_destroy(&self)
{
    if (self.owned && self.type.destroy)
    {
        self.type.destroy(self.storage());
    }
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
    if (world.component_desc(id).destroy != type.destroy || (type.destroy && !type.retain))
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
    // Dynamic Component.find also accepts partial tables for plain data.
    if (lua.top() > 2 || ((binding.typed || binding.type.destroy || binding.type.alive) && !lua.is_userdata(2)))
    {
        lua.raisef("expected an entity and a %s component", binding.type.name);
    }
    ComponentHandle* handle = lua.create_userdata(ComponentHandle);
    int output = lua.top();
    void* data = null;
    if (!empty)
    {
        if (lua.is_userdata(2))
        {
            ComponentHandle* source = lua.borrow_userdata(ComponentHandle, 2);
            data = source.resolve(lua);
            if (source.type != binding.type)
            {
                lua.raisef("expected a %s component", binding.type.name);
            }
            if (binding.type.retain)
            {
                // Take a reference before replacement, including self-assignment.
                data = scratch(lua, binding.type);
                mem::copy(data, source.resolve(lua), (sz)binding.type.size);
                binding.type.retain(data);
            }
        }
        else
        {
            data = scratch(lua, binding.type);
            read_value(lua, 2, binding.type, data);
        }
    }
    if (!entity.set(binding.id, data))
    {
        if (binding.type.destroy)
        {
            binding.type.destroy(data);
        }
        lua.raisef("could not set %s component", binding.type.name);
    }
    lua.set_top(output);
    *handle = { entity.ref(binding.id), binding.type, call_context(lua, binding.type), false };
    return 1;
}

fn int component_get(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    Entity entity = binding.entity(lua);
    ComponentRef ref = entity.ref(binding.id);
    if (!ref.instance)
    {
        lua.raisef("entity has no %s component", binding.type.name);
    }
    ComponentHandle handle = { ref, binding.type, call_context(lua, binding.type), false };
    handle.resolve(lua);
    lua.pack(handle);
    return 1;
}

fn int component_has(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    lua.pack(binding.entity(lua).get(binding.id) != null);
    return 1;
}

fn int component_remove(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    binding.entity(lua).remove(binding.id);
    return 0;
}

fn Entity ComponentBinding.entity(&self, Lua* lua)
{
    if (self.typed && lua.top() != 1)
    {
        lua.raisef("expected one entity for %s", self.type.name);
    }
    return check_live_entity(lua, self.world);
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
        if (field.view)
        {
            push_view(lua, handle, field);
        }
        else
        {
            push_value(lua, field.type, data + field.offset);
        }
        return 1;
    }
    Method* getter = type.method(name, GETTER);
    if (getter)
    {
        return invoke(lua, handle, getter, 3);
    }
    Method* method = type.method(name, METHOD);
    if (!method)
    {
        lua.raisef("unknown member %s.%s", type.name, name);
    }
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
        assign_field(lua, handle, type, field, 0);
        return 0;
    }
    Method* setter = type.method(name, SETTER);
    if (setter)
    {
        return invoke(lua, handle, setter, 3);
    }
    if (type.method(name, GETTER))
    {
        lua.raisef("%s.%s is read-only", type.name, name);
    }
    raw::luaL_error(lua, "unknown writable field %s.%s", type.name, name);
}

// Only store offsets into the root. ECS pool growth may move the actual data.
struct View @local
{
    ComponentHandle* owner;
    TypeDesc* type;
    usz offset;
}

fn void push_view(Lua* lua, ComponentHandle* owner, Field* field, usz base = 0) @local
{
    View* view = lua.create_userdata(View);
    *view = { owner, field.type, base + field.offset };
    lua.registry_value_by_ptr(&field.type.fields);
    if (lua.is_nil(-1))
    {
        lua.pop();
        lua.create_table();
        lua.add_methods({ { "__index", &view_index }, { "__newindex", &view_newindex } });
        lua.set("__metatable", field.type.name);
        register_value_view(lua, field.type);
        lua.duplicate();
        lua.set_registry_value_by_ptr(&field.type.fields);
    }
    lua.set_metatable();
    lua.retain_owner(1);
}

fn int view_index(Lua* lua) @local
{
    View* view = lua.pointer(1);
    char* data = view.owner.resolve(lua);
    Field* field = view.type.field(check_name(lua, 2));
    if (!field)
    {
        return value_method(lua, view.type);
    }
    if (field.type.kind == VALUE && !field.readonly)
    {
        push_view(lua, view.owner, field, view.offset);
    }
    else
    {
        push_value(lua, field.type, data + view.offset + field.offset);
    }
    return 1;
}

fn int view_newindex(Lua* lua) @local
{
    View* view = lua.pointer(1);
    view.owner.resolve(lua);
    ZString name = check_name(lua, 2);
    Field* field = view.type.field(name);
    if (!field)
    {
        lua.raisef("unknown field %s.%s", view.type.name, name);
    }
    assign_field(lua, view.owner, view.type, field, view.offset);
    return 0;
}

fn void assign_field(Lua* lua, ComponentHandle* handle, TypeDesc* type, Field* field, usz base) @local
{
    if (field.readonly)
    {
        lua.raisef("%s.%s is read-only", type.name, field.name);
    }
    ulong local_data;
    void* data = scratch(lua, field.type, &local_data);
    if (field.type.kind == VALUE)
    {
        // Preserve omitted, hidden and read-only subfields on assignment.
        mem::copy(data, handle.resolve(lua) + base + field.offset, (sz)field.type.size);
    }
    read_value(lua, 3, field.type, data);
    mem::copy(handle.resolve(lua) + base + field.offset, data, (sz)field.type.size);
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
        return invoke_method{CallSlot}(lua, handle.type, method, first, receiver, 1, &handle.context);
    }
    return invoke_method{ComponentRef}(lua, handle.type, method, first, handle.ref, 1, &handle.context);
}

fn char* ComponentHandle.resolve(&self, Lua* lua)
{
    char* data = self.ref.instance ? self.ref.resolve() : self.storage();
    if (!data)
    {
        lua.raisef("%s component no longer exists", self.type.name);
    }

    if (self.type.alive && !self.type.alive(data))
    {
        lua.raisef("%s is no longer alive", self.type.name);
    }
    return data;
}

fn char* ComponentHandle.storage(&self) => mem::aligned_pointer(self + 1, (sz)self.type.alignment);
