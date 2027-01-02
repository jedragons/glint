module glint::modules::script;
import glint::ecs, glint::meta, glint::modules::script::bridge, luau, luau::raw;

char component_types @local;
char component_namespace @private;

struct ComponentBinding @local
{
    ComponentType component;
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
    *binding = { { host, type, id }, typed };
    int context = lua.top();
    push_statics(lua, type, 4);
    register_component_table(lua, context);
    foreach (op : Operation::values)
    {
        if (op == NONE || op == TRY_GET)
        {
            continue;
        }
        lua.duplicate(context);
        lua.pack((int)op);
        lua.create_c_function(op.key, &component_call, 2);
        lua.set_field(-2, op.key);
    }
    lua.remove(context);
}

<* The entity receiver is at slot 1 and the component namespace at slot 2. *>
fn int entity_component(Lua* lua, Entity target, Operation op) @private
{
    lua.check_table(2);
    lua.registry_value_by_ptr(&component_types);
    if (lua.is_nil(-1))
    {
        lua.raise("expected a registered reflected component type");
    }
    lua.duplicate(2);
    lua.raw_get(-2);
    ComponentBinding* binding = lua.pointer(-1);
    if (!binding)
    {
        lua.raise("expected a registered reflected component type");
    }
    ComponentType component = binding.component;
    lua.pop(2);
    return apply_component(lua, target, op, component, 3);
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

fn void register_output(Lua* lua) @private
{
    if (lua.create_metatable(Output::get_tag("luau")))
    {
        lua.add_methods({ { "__index", &component_index }, { "__newindex", &component_newindex } });
        lua.set("__metatable", "glint.Component");
    }
    lua.pop();
}

fn void bind_components(Lua* lua, int world_ctx) @private
{
    lua.set_global_table("Component", { { "find", &find_component } }, world_ctx);
    raw::lua_getglobal(lua, "Component");
    lua.set_registry_value_by_ptr(&component_namespace);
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

// Only the original table is a type reference. Weak keys let temporary
// Component.find results and namespaces replaced on reload be collected.
fn void register_component_table(Lua* lua, int context) @local
{
    lua.registry_value_by_ptr(&component_types);
    if (lua.is_nil(-1))
    {
        lua.pop();
        lua.create_table();
        lua.create_table();
        lua.set("__mode", "k");
        lua.set_metatable();
        lua.duplicate();
        lua.set_registry_value_by_ptr(&component_types);
    }
    lua.duplicate(-2);
    lua.duplicate(context);
    lua.raw_set(-3);
    lua.pop();
}

fn int component_call(Lua* lua) @local
{
    ComponentBinding* binding = lua.capture();
    Operation op = (Operation)lua.check_int(luau::upvalue(2));
    return apply_component(lua, check_entity(lua, 1), op, binding.component, 2, !binding.typed);
}

fn int apply_component(Lua* lua, Entity target, Operation op, ComponentType component, int first,
    bool literals = false) @local
{
    Host* host = script_host(lua);
    TypeDesc* type = component.type;
    int count = lua.top() - first + 1;
    if (op != SET && count)
    {
        lua.raisef("invalid arguments for %s.%s", type.name, op.key);
    }

    Arguments storage;
    bridge::Value[] args;
    if (op == SET)
    {
        args = storage.initializer(lua, host, type, first, count, literals);
    }
    Output local;
    Output* out = op == SET || op == GET || op == TRY_GET ? output(lua, host) : &local;
    if (!host.apply_component(op, component, target, args, &out.value))
    {
        lua.raise(bridge::error(host));
    }
    return out.push(lua);
}

fn bridge::Value[] Arguments.initializer(&self, Lua* lua, Host* host, TypeDesc* type, int first,
    int count, bool literals) @local
{
    if (literals && !type.destroy && !type.alive && legacy_initializer(lua, type, first, count))
    {
        self.local[0] = table_input(lua, host, first, type);
        return self.local[:1];
    }
    if (!count)
    {
        return {};
    }
    if (count == 1 && lua.is_userdata(first))
    {
        self.local[0] = input(lua, first);
        if (self.local[0].is_instance(type))
        {
            return self.local[:1];
        }
    }
    Method* constructor = type.constructor(GENERAL);
    if (!constructor)
    {
        lua.raisef("no matching constructor for %s", type.name);
    }
    return self.read(lua, host, constructor.parameters, first, count);
}

// Component.find accepts partial field tables as well as constructor arguments.
// Typed values select the constructor. For untyped tables, preserve the
// existing meaning of a field name shared by the value and the component.
fn bool legacy_initializer(Lua* lua, TypeDesc* type, int first, int count) @local
{
    if (!count)
    {
        return !type.constructor(DEFAULT);
    }
    if (count != 1 || !lua.is_table(first))
    {
        return count == 1 && lua.is_nil(first);
    }
    Method* constructor = type.constructor(GENERAL);
    if (!constructor || constructor.parameters.len != 1 || constructor.parameters[0].type.kind != VALUE)
    {
        return true;
    }
    if (raw::lua_getmetatable(lua, first))
    {
        lua.registry_value_by_ptr(constructor.parameters[0].type);
        bool typed = raw::lua_rawequal(lua, -1, -2) != 0;
        lua.pop(2);
        if (typed)
        {
            return false;
        }
    }
    foreach (field : type.fields)
    {
        raw::lua_rawgetfield(lua, first, field.name);
        bool present = !lua.is_nil(-1);
        lua.pop();
        if (present)
        {
            return true;
        }
    }
    return false;
}

fn int component_index(Lua* lua) @local
{
    Output* object = lua.pointer(1);
    Handle* self = object.value.handle;
    if (self.is_entity() && entity_field(lua, self, false)) return 1;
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
    Handle* self = object.value.handle;
    if (self.is_entity() && entity_field(lua, self, true)) return 0;
    return write_member(lua, self);
}

fn int call_method(Lua* lua) @local
{
    Handle* self = lua.borrow_userdata(Output, 1).value.handle;
    Method* method = lua.capture();
    if (self.type.method(method.name, METHOD) != method)
    {
        lua.raisef("invalid %s receiver for %s", self.type.name, method.name);
    }
    if (self.is_entity() && method.name == "destroy" && lua.top() == 1)
    {
        return destroy_entity(lua, self, method);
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
