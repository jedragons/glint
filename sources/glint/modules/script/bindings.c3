module glint::modules::script;
import glint::ecs, glint::meta, glint::modules::ecs, glint::modules::script::bridge, glint::platform::log;
import luau, luau::raw;

char runtime_key @private;
char entity_operations @local;

struct DestroyFrame @private
{
    Entity entity;
    DestroyFrame* previous;
}

<*
 Native callbacks can push entities before the VM has a bound world.
 @require lua != null
*>
fn void register_entity(Allocator* allocator, Lua* lua) @export("gscript_bindings_register_entity")
{
    register_output(lua);
    lua.create_table();
    foreach (op : Operation::values)
    {
        if (op == NONE) continue;
        lua.pack((int)op);
        lua.create_c_function(op.key, &call_entity_component, 1);
        lua.set_field(-2, op.key);
    }
    lua.set_registry_value_by_ptr(&entity_operations);
}

<* Install the global logging functions under VM protection. *>
fn void register_logging(Lua* lua) @export("gscript_bindings_register_logging")
{
    logger(lua, "log_trace", log::Level.TRACE, false);
    logger(lua, "log_debug", log::Level.DEBUG, false);
    logger(lua, "log_info", log::Level.INFO, false);
    logger(lua, "log_warn", log::Level.WARN, false);
    logger(lua, "log_error", log::Level.ERROR, false);
    logger(lua, "log_fatal", log::Level.ERROR, true);
}

<* Push a generation-checked handle. The world must outlive the VM. *>
fn void push_entity(Lua* lua, Entity entity) @export("gscript_bindings_push_entity")
{
    Host* host = script_host(lua);
    if (!host.world) host.world = entity.world;

    // Unlike native method results, a pushed token may already be stale or foreign.
    // Preserve it for check_entity and let the bridge validate each script use.
    Output* out = output(lua, host);
    Handle* handle = host.create(OWNED, meta::describe(Entity));
    if (!handle) lua.raise(bridge::error(host));
    *(Entity*)handle.storage() = entity;
    out.value.object(handle);
}

<* Check the userdata type. A correctly typed handle can still refer to a dead entity. *>
fn Entity check_entity(Lua* lua, int index) @export("gscript_bindings_check_entity")
{
    Handle* handle = lua.borrow_userdata(Output, index).value.handle;
    if (!handle || !handle.is_entity()) lua.raise("expected an Entity");
    return *(Entity*)handle.storage();
}

<* Require a live entity from the world that owns the component binding. *>
fn Entity check_live_entity(Lua* lua, World* world, int index = 1)
{
    Entity entity = check_entity(lua, index);
    if (entity.world != world || !entity.alive())
    {
        lua.raise("Entity is invalid or belongs to a different world");
    }
    return entity;
}

<* Install the ECS declarations for standalone runtimes before game modules are available. *>
fn bool bind_world(Runtime* rt, World* world) @export("gscript_bindings_bind_world")
{
    if (!rt || !world)
    {
        return false;
    }
    if (rt.host.world && rt.host.world != world)
    {
        return fail(rt.lua, "script runtime is already bound to another world");
    }
    if (catch rt.lua.exec_raw(&bind_protected, world)) return false;
    rt.host.world = world;
    if (rt.host.registry.find(meta::describe(Entity))) return true;
    if (!install_modules(rt, null, { glint::modules::ecs::descriptor() }))
    {
        // A VM allocation can fail after prepare. A retry must publish the globals again.
        if (rt.host.registry.find(meta::describe(Entity))) rt.host.registry.free();
        return false;
    }
    return true;
}

<* Discard only the specified entity generation's fields, including after native destruction. *>
fn void forget_entity(Runtime* rt, Entity entity) @export("gscript_bindings_forget_entity")
{
    if (!rt || !entity.world)
    {
        return;
    }
    if (observes_destroy(rt, entity))
    {
        rt.behaviors.backend.forget(entity.id);
    }
    Lua* lua = rt.lua;
    int top  = lua.top();
    if (catch lua.exec_raw(&forget_protected, &entity))
    {
        lua.set_top(top);
    }
}

fn bool observes_destroy(Runtime* rt, Entity entity) @local
{
    return rt && rt.behaviors && rt.behaviors.world == entity.world;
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
        // Avoid inserting a key when the entity never had script fields.
        lua.duplicate();
        lua.raw_get(-3);
        if (lua.is_nil(-1))
        {
            return 0;
        }
        lua.pop();
        lua.push_nil();
        lua.raw_set(-3);
    }
    return 0;
}

fn int bind_protected(Lua* lua) @local
{
    lua.push_light_userdata(lua.context());
    bind_components(lua, lua.top());
    return 0;
}

fn Runtime* runtime(Lua* lua) @private
{
    lua.registry_value_by_ptr(&runtime_key);
    Runtime* rt = lua.pointer(-1);
    lua.pop();
    return rt;
}

// Leave reflected properties and methods to the generic dispatcher. Script
// fields keep their original keys, including non-string Luau values.
fn bool entity_field(Lua* lua, Handle* handle, bool write) @private
{
    if (raw::lua_type(lua, 2) == raw::LUA_TSTRING)
    {
        String key = lua.check_string(2);
        foreach (&method : handle.type.methods)
        {
            if (method.kind != STATIC && method.name.str_view() == key) return false;
        }
    }
    Entity* entity = handle.resolve();
    if (!entity) lua.raise(bridge::error(handle.host));
    lua.registry_value_by_ptr(&entity_operations);
    lua.duplicate(2);
    lua.raw_get(-2);
    if (!lua.is_nil(-1))
    {
        if (write) lua.raise("entity component operations are read-only");
        return true;
    }
    lua.pop(2);
    push_data(lua, *entity);
    lua.duplicate(2);
    if (write)
    {
        lua.duplicate(3);
        lua.raw_set(-3);
        return true;
    }
    lua.raw_get(-2);
    return true;
}

fn int call_entity_component(Lua* lua) @local
{
    Operation op = (Operation)lua.check_int(luau::upvalue());
    return entity_component(lua, check_entity(lua, 1), op);
}

fn int destroy_entity(Lua* lua, Handle* handle, Method* method) @private
{
    Entity entity = check_live_entity(lua, handle.host.world);
    Runtime* rt = runtime(lua);
    if (rt && rt.destroy_callback)
    {
        for (DestroyFrame* it = rt.destroying; it; it = it.previous)
        {
            if (it.entity.world == entity.world && it.entity.id == entity.id)
            {
                return 0;
            }
        }
        // Restore the chain even if a native callback raises a VM error.
        DestroyFrame frame = { entity, rt.destroying };
        rt.destroying = &frame;
        bool ok = @ok(lua.exec_raw(&destroy_protected, rt));
        rt.destroying = frame.previous;
        if (!ok)
        {
            lua.rethrow();
        }
    }
    // The manager's native observer cleans up after the destroy hook, even
    // when the hook calls destroy again while the entity is still valid.
    bool observed = observes_destroy(rt, entity);
    dispatch(lua, handle, method, 2);
    if (!observed && !entity.alive())
    {
        forget_entity(rt, entity);
    }
    return 0;
}

fn int destroy_protected(Lua* lua) @local
{
    Runtime* rt = lua.context();
    if (!rt.destroy_callback(rt.destroying.entity, rt.destroy_user))
    {
        if (lua.top() <= 1)
        {
            lua.raise("entity destroy callback failed");
        }
        lua.rethrow();
    }
    return 0;
}

<*
 All handles in this VM share fields for one world and entity generation.
 @require lua != null
*>
fn void push_data(Lua* lua, Entity entity) @local
{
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

fn void logger(Lua* lua, ZString name, log::Level level, bool fatal) @local
{
    lua.pack((int)level);
    lua.pack(fatal);
    lua.create_c_function(name, &write_log, 2);
    lua.set_global(name);
}

fn int write_log(Lua* lua) @local
{
    log::Level level = (log::Level)lua.check_int(luau::upvalue());
    lua.join_args();
    log::log(level, "%s", lua.check_zstring(-1));
    if (lua.boolean(luau::upvalue(2)))
    {
        lua.raise("log_fatal called");
    }
    return 0;
}
