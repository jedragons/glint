module glint::modules::script;
import glint::ecs, glint::meta, glint::modules::script::bridge, luau;

struct ComponentBinding @local
{
    Host* host;
    TypeDesc* type;
    Component id;
    bool typed;
}

<* Push the component's statics and ECS operations. The world must be bound to this VM. *>
fn void push_component_type(Lua* lua, World* world, Component id, bool typed = false)
{
    Host* host = script_host(lua);
    if (!world || host.world != world) lua.raise("component world is not bound to this VM");
    TypeDesc* type = world.component_meta(id);
    if (!type) lua.raise("expected a registered reflected component");
    check_result_type(lua, host, type);

    ComponentBinding* binding = lua.create_userdata(ComponentBinding);
    *binding = { host, type, id, typed };
    int context = lua.top();
    push_statics(lua, type, 4);
    foreach (op : Operation::values)
    {
        if (op == NONE) continue;
        lua.duplicate(context);
        lua.pack((int)op);
        lua.create_c_function(op.key, &component_call, 2);
        lua.set_field(-2, op.key);
    }
    lua.remove(context);
}

<* Push a VM-owned copy. The source remains borrowed. *>
fn void push_detached_component(Lua* lua, CallSlot value)
{
    TypeDesc* type = value.type;
    if (!type || type.kind != COMPONENT || !value.data || value.size < type.size)
    {
        lua.raise("expected a complete component value");
    }
    Host* host = script_host(lua);
    check_result_type(lua, host, type);
    if (type.alive && !type.alive(value.data)) lua.raisef("%s is no longer alive", type.name);
    Output* out = output(lua, host);
    if (!host.encode(type, value.data, &out.value, true)) lua.raise(bridge::error(host));
    out.push(lua);
}

<*
 Dynamic types can bypass module collection. Check ownership before calling a constructor.
 @require type != null
*>
fn void check_result_type(Lua* lua, Host* host, TypeDesc* type) @private
{
    if (type.kind != RESOURCE && type.kind != COMPONENT) return;
    World* world = host.world;
    if (!world || !runtime(lua)) lua.raise("no component world bound to this VM");
    if (type.kind == RESOURCE)
    {
        if (!type.alive) lua.raisef("resource %s requires @Alive", type.name);
        return;
    }
    Component id = world.find_component(type.name);
    if (world.component_meta(id) != type) lua.raisef("incompatible component %s", type.name);
    if (world.component_desc(id).destroy != type.destroy || (type.destroy && !type.retain))
    {
        lua.raisef("%s requires native lifetime management", type.name);
    }
}

fn void bind_components(Lua* lua, int world_ctx) @private
{
    if (lua.create_metatable(Output::get_tag("luau")))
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
    if (!world.component_meta(id)) lua.raisef("no reflected component named '%s'", name);
    push_component_type(lua, world, id);
    return 1;
}

fn int component_call(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    Host* host = binding.host;
    TypeDesc* type = binding.type;
    Operation op = (Operation)lua.check_int(luau::upvalue(2));
    bool set = op == SET;
    bool literal = set && !binding.typed && !type.destroy && !type.alive && !lua.is_userdata(2);
    if (lua.top() != (set ? 2 : 1) && !(literal && lua.top() == 1))
    {
        lua.raisef("invalid arguments for %s.%s", type.name, op.key);
    }
    Entity target = check_entity(lua, 1);
    bridge::Value value;
    if (set)
    {
        // Only Component.find accepts missing/partial initializers for plain data.
        value = literal ? table_input(lua, host, 2, type) : input(lua, 2);
    }
    Output local;
    Output* out = set || op == GET ? output(lua, host) : &local;
    if (!host.apply_component(op, type, binding.id, target, &value, &out.value)) lua.raise(bridge::error(host));
    return out.push(lua);
}

fn int component_index(Lua* lua) @local
{
    Output* object = lua.pointer(1);
    Handle* self = object.value.handle;
    ZString key = check_name(lua, 2);
    Output local;
    Member member = self.type.member(key);
    Output* out = result_slot(lua, self.host, member.result, &local);
    if (!self.read_member(member, &out.value)) lua.raise(bridge::error(self.host));
    if (out.value.kind != METHOD) return out.push(lua);

    if (self.role == VIEW) return value_method(lua, self.type);
    // Keep unbound methods identical across all instances of the same type.
    Method* method = self.type.method(key, METHOD);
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
    Output* object = lua.pointer(1);
    return write_member(lua, object.value.handle);
}

fn int call_method(Lua* lua) @local
{
    Handle* self = lua.borrow_userdata(Output, 1).value.handle;
    Method* method = lua.capture();
    if (self.type.method(method.name, METHOD) != method)
    {
        lua.raisef("invalid %s receiver for %s", self.type.name, method.name);
    }
    return dispatch(lua, self, method, 2);
}

// Bridge views retain their root. Their Luau metatable supplies the same
// operators and method identities as the corresponding standalone table.
fn void apply_view(Lua* lua, TypeDesc* type) @private
{
    lua.registry_value_by_ptr(&type.fields);
    if (lua.is_nil(-1))
    {
        lua.pop();
        lua.create_table();
        lua.add_methods({ { "__index", &component_index }, { "__newindex", &component_newindex } });
        lua.set("__metatable", type.name);
        register_value_view(lua, type);
        lua.duplicate();
        lua.set_registry_value_by_ptr(&type.fields);
    }
    lua.set_metatable();
}
