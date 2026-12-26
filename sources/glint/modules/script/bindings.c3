module glint::modules::script;
import glint::ecs, luau;

struct EntityHandle @local @tag("luau", "glint.Entity")
{
    Entity entity;
}

char runtime_key @local;

struct DestroyFrame @private
{
    Entity entity;
    DestroyFrame* previous;
}

extern fn ZString name_get(Entity entity) @local @cname("gname_get");
extern fn bool name_set(Entity entity, ZString name) @local @cname("gname_set");
extern fn Entity name_find(World* world, ZString name) @local @cname("gname_find");

// glog_Level from platform/logging.h
const int LOG_TRACE @local = 2;
const int LOG_DEBUG @local = 3;
const int LOG_INFO @private = 4;
const int LOG_WARN @local = 5;
const int LOG_ERROR @private = 6;
extern fn void log_message(int level, ZString format, ...) @private @cname("glog_log");

<* Install the entity metatable once per VM. Call from a protected Luau frame. *>
fn void register_entity(Allocator* allocator, Lua* lua) @export("gscript_bindings_register_entity")
{
    if (lua.create_metatable(EntityHandle::get_tag("luau")))
    {
        lua.add_methods({
            { "__index", &entity_index },
            { "__newindex", &entity_newindex },
            { "valid", &entity_valid },
            { "destroy", &entity_destroy },
            { "attach_module", &entity_attach },
        });
    }
    lua.pop();
}

<* Install the global logging functions under VM protection. *>
fn void register_logging(Lua* lua) @export("gscript_bindings_register_logging")
{
    logger(lua, "log_trace", LOG_TRACE, false);
    logger(lua, "log_debug", LOG_DEBUG, false);
    logger(lua, "log_info", LOG_INFO, false);
    logger(lua, "log_warn", LOG_WARN, false);
    logger(lua, "log_error", LOG_ERROR, false);
    logger(lua, "log_fatal", LOG_ERROR, true);
}

<* Push a generation-checked handle. The world must outlive the VM. *>
fn void push_entity(Lua* lua, Entity entity) @export("gscript_bindings_push_entity")
{
    lua.create_userdata(EntityHandle).entity = entity;
}

<* Check the userdata type. A correctly typed handle can still refer to a dead entity. *>
fn Entity check_entity(Lua* lua, int index) @export("gscript_bindings_check_entity")
{
    return lua.borrow_userdata(EntityHandle, index).entity;
}

<* Require a live entity from the world that owns the component binding. *>
fn Entity check_live_entity(Lua* lua, World* world, int index = 1)
{
    Entity entity = check_entity(lua, index);
    if (entity.world != world || !entity.alive()) lua.raise("Entity is invalid or belongs to a different world");
    return entity;
}

struct WorldBinding @private
{
    Runtime* rt;
    World* world;
}

<* Bind spawn and name lookup to one borrowed world. Leave any initialization error on the stack. *>
fn bool bind_world(Runtime* rt, World* world) @export("gscript_bindings_bind_world")
{
    if (!rt || !world) return false;
    WorldBinding binding = { rt, world };
    return @ok(rt.lua.exec_raw(&bind_protected, &binding));
}

<* Discard only the specified entity generation's fields, including after native destruction. *>
fn void forget_entity(Runtime* rt, Entity entity) @export("gscript_bindings_forget_entity")
{
    if (!rt || !entity.world) return;
    Lua* lua = rt.lua;
    int top  = lua.top();
    if (catch lua.exec_raw(&forget_protected, &entity)) lua.set_top(top);
}

<* Preserve all 64 bits of the registry key, including the slot generation. *>
fn void push_id(Lua* lua, Id id) @local
{
    lua.pack((String)((char*)&id)[:Id::size]);
}

fn int forget_protected(Lua* lua) @local
{
    Entity* entity = lua.context();
    lua.registry_value_by_ptr(entity.world);
    if (lua.is_table(-1))
    {
        push_id(lua, entity.id);
        lua.push_nil();
        lua.raw_set(-3);
    }
    return 0;
}

fn int bind_protected(Lua* lua) @local
{
    WorldBinding* binding = lua.context();
    lua.push_light_userdata(binding.rt);
    lua.set_registry_value_by_ptr(&runtime_key);
    lua.create_table();
    find_method(lua, binding.world, "find", true);
    find_method(lua, binding.world, "try_find", false);
    lua.set_global("Entity");
    lua.push_light_userdata(binding.world);
    lua.create_c_function("spawn", &spawn, 1);
    lua.set_global("spawn");
    return 0;
}

fn void find_method(Lua* lua, World* world, ZString name, bool required) @local
{
    lua.push_light_userdata(world);
    lua.pack(required);
    lua.create_c_function(name, &entity_find, 2);
    lua.set_field(-2, name);
}

fn Runtime* runtime(Lua* lua) @local
{
    lua.registry_value_by_ptr(&runtime_key);
    Runtime* rt = lua.pointer(-1);
    lua.pop();
    return rt;
}

fn int entity_valid(Lua* lua) @local
{
    lua.pack(check_entity(lua, 1).alive());
    return 1;
}

fn int entity_find(Lua* lua) @local
{
    World* world  = lua.capture();
    ZString name  = lua.check_zstring(1);
    Entity entity = name_find(world, name);
    if (entity.id)
    {
        push_entity(lua, entity);
    }
    else if (lua.boolean(luau::upvalue(2)))
    {
        lua.raisef("entity with name '%s' does not exist", name);
    }
    else
    {
        lua.push_nil();
    }
    return 1;
}

fn int spawn(Lua* lua) @local
{
    World* world  = lua.capture();
    ZString path  = lua.opt_zstring(1);
    // Allocate the userdata first so a VM allocation failure cannot orphan a native entity.
    Entity* value = &lua.create_userdata(EntityHandle).entity;
    *value = world.spawn();
    if (!value.id) lua.raise("could not create entity");
    if (path && !attach(lua, *value, path))
    {
        forget_entity(runtime(lua), *value);
        value.destroy();
        lua.rethrow();
    }
    return 1;
}

fn int entity_attach(Lua* lua) @local
{
    Entity entity = check_entity(lua, 1);
    ZString path  = lua.check_zstring(2);
    if (!entity.alive()) lua.raise("cannot attach a script to an invalid entity");
    if (!attach(lua, entity, path)) lua.rethrow();
    return 0;
}

fn bool attach(Lua* lua, Entity entity, ZString path) @local
{
    Runtime* rt = runtime(lua);
    if (!rt || !rt.attach_callback) return fail(lua, "script attachment is not configured");
    int top = lua.top();
    if (!rt.attach_callback(entity, path, rt.attach_user))
    {
        if (lua.top() <= top) return fail(lua, "could not attach script");
        return false;
    }
    lua.set_top(top);
    return true;
}

fn int entity_destroy(Lua* lua) @local
{
    Entity entity = check_entity(lua, 1);
    if (!entity.alive()) lua.raise("cannot destroy an invalid entity");
    Runtime* rt = runtime(lua);
    if (rt && rt.destroy_callback)
    {
        for (DestroyFrame* it = rt.destroying; it; it = it.previous)
        {
            if (it.entity.world == entity.world && it.entity.id == entity.id) return 0;
        }
        // Restore the chain even if a native callback raises a VM error.
        DestroyFrame frame = { entity, rt.destroying };
        rt.destroying = &frame;
        bool ok = @ok(lua.exec_raw(&destroy_protected, rt));
        rt.destroying = frame.previous;
        if (!ok) lua.rethrow();
    }
    forget_entity(rt, entity);
    entity.destroy();
    return 0;
}

fn int destroy_protected(Lua* lua) @local
{
    Runtime* rt = lua.context();
    if (!rt.destroy_callback(rt.destroying.entity, rt.destroy_user))
    {
        if (lua.top() <= 1) lua.raise("entity destroy callback failed");
        lua.rethrow();
    }
    return 0;
}

<* Resolve on each access so existing handles follow a replacement behavior. *>
fn void push_data(Lua* lua, Entity entity) @local
{
    Component id       = entity.world.find_component(BEHAVIOR_TYPE);
    Behavior* behavior = id ? entity.get(id) : null;
    if (behavior)
    {
        if (behavior.lua != lua.main_thread()) lua.raise("behavior belongs to a different Lua runtime");
        lua.registry_value(behavior.state_ref);
        return;
    }
    lua.registry_value_by_ptr(entity.world);
    if (lua.is_nil(-1))
    {
        lua.pop();
        lua.create_table();
        lua.duplicate();
        lua.set_registry_value_by_ptr(entity.world);
    }
    push_id(lua, entity.id);
    lua.raw_get(-2);
    if (lua.is_nil(-1))
    {
        lua.pop();
        lua.create_table();
        push_id(lua, entity.id);
        lua.duplicate(-2);
        lua.raw_set(-4);
    }
    lua.remove(-2);
}

fn int entity_index(Lua* lua) @local
{
    Entity entity = check_entity(lua, 1);
    lua.get_metatable(EntityHandle::get_tag("luau"));
    lua.duplicate(2);
    lua.raw_get(-2);
    if (!lua.is_nil(-1)) return 1;
    lua.pop(2);
    if (!entity.alive()) lua.raise("cannot access fields of an invalid entity");
    if (lua.matches(2, "name"))
    {
        lua.pack(name_get(entity));
    }
    else
    {
        push_data(lua, entity);
        lua.duplicate(2);
        lua.raw_get(-2);
    }
    return 1;
}

fn int entity_newindex(Lua* lua) @local
{
    Entity entity = check_entity(lua, 1);
    if (!entity.alive()) lua.raise("cannot modify fields of an invalid entity");
    if (lua.matches(2, "name"))
    {
        ZString name;
        if (!lua.is_nil(3))
        {
            String bytes = lua.check_string(3);
            name = (ZString)bytes.ptr;
            if (name.len() != bytes.len) lua.raise("entity name contains a zero byte");
        }
        if (!name_set(entity, name)) lua.raise("could not set entity name (duplicate name or allocation failure)");
        return 0;
    }
    push_data(lua, entity);
    lua.duplicate(2);
    lua.duplicate(3);
    lua.raw_set(-3);
    return 0;
}

fn void logger(Lua* lua, ZString name, int level, bool fatal) @local
{
    lua.pack(level);
    lua.pack(fatal);
    lua.create_c_function(name, &write_log, 2);
    lua.set_global(name);
}

fn int write_log(Lua* lua) @local
{
    int level = lua.check_int(luau::upvalue());
    lua.join_args();
    log_message(level, "%s", lua.check_zstring(-1));
    if (lua.boolean(luau::upvalue(2))) lua.raise("log_fatal called");
    return 0;
}
