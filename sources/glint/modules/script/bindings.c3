module glint::modules::script;
import glint::ecs, glint::modules::names, glint::platform::log, luau;

struct EntityHandle @local luau::@Type("glint.Entity")
{
    Entity entity;
}

char runtime_key @private;

struct DestroyFrame @private
{
    Entity entity;
    DestroyFrame* previous;
}

<* Install the entity metatable once per VM. Call from a protected Luau frame. *>
fn void register_entity(Allocator* allocator, Lua* lua) @export("gscript_bindings_register_entity")
{
    lua.register_type(EntityHandle);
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
    lua.pack((EntityHandle){ entity });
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
    if (entity.world != world || !entity.alive())
    {
        lua.raise("Entity is invalid or belongs to a different world");
    }
    return entity;
}

<* Bind spawn and name lookup to one borrowed world. Leave any initialization error on the stack. *>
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
    int world_ctx = lua.top();
    bind_components(lua, world_ctx);
    lua.set_global_table("Entity", {
        { "find", luau::wrap(&entity_find) },
        { "try_find", luau::wrap(&entity_try_find) },
    }, world_ctx);
    lua.create_c_function("spawn", &spawn, 1);
    lua.set_global("spawn");
    return 0;
}

fn Runtime* runtime(Lua* lua) @private
{
    lua.registry_value_by_ptr(&runtime_key);
    Runtime* rt = lua.pointer(-1);
    lua.pop();
    return rt;
}

fn bool EntityHandle.valid(&self) luau::@Method => self.entity.alive();

fn int EntityHandle.get(&self, Lua* lua) luau::@Raw => entity_component(lua, self.entity, GET);

fn int EntityHandle.try_get(&self, Lua* lua) luau::@Raw => entity_component(lua, self.entity, TRY_GET);

fn int EntityHandle.has(&self, Lua* lua) luau::@Raw => entity_component(lua, self.entity, HAS);

fn int EntityHandle.set(&self, Lua* lua) luau::@Raw => entity_component(lua, self.entity, SET);

fn int EntityHandle.remove(&self, Lua* lua) luau::@Raw => entity_component(lua, self.entity, REMOVE);

fn void EntityHandle.attach_module(&self, Lua* lua, ZString path) luau::@Method
{
    if (!self.entity.alive())
    {
        lua.raise("cannot attach a script to an invalid entity");
    }
    if (!attach(lua, self.entity, path))
    {
        lua.rethrow();
    }
}

fn void EntityHandle.destroy(&self, Lua* lua) luau::@Method
{
    Entity entity = self.entity;
    if (!entity.alive())
    {
        lua.raise("cannot destroy an invalid entity");
    }
    Runtime* rt = runtime(lua);
    if (rt && rt.destroy_callback)
    {
        for (DestroyFrame* it = rt.destroying; it; it = it.previous)
        {
            if (it.entity.world == entity.world && it.entity.id == entity.id)
            {
                return;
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
    entity.destroy();
    if (!observed && !entity.alive())
    {
        forget_entity(rt, entity);
    }
}

fn ZString EntityHandle.get_name(&self, Lua* lua) luau::@Get("name")
{
    if (!self.entity.alive())
    {
        lua.raise("cannot access fields of an invalid entity");
    }
    return names::get(self.entity);
}

fn void EntityHandle.set_name(&self, Lua* lua) luau::@Set("name")
{
    if (!self.entity.alive())
    {
        lua.raise("cannot modify fields of an invalid entity");
    }
    ZString name;
    if (!lua.is_nil(3))
    {
        String bytes = lua.check_string(3);
        name = (ZString)bytes.ptr;
        if (name.len() != bytes.len)
        {
            lua.raise("entity name contains a zero byte");
        }
    }
    if (!names::set(self.entity, name))
    {
        lua.raise("could not set entity name (duplicate name or allocation failure)");
    }
}

fn int EntityHandle.luau_index(&self, Lua* lua)
{
    if (!self.entity.alive())
    {
        lua.raise("cannot access fields of an invalid entity");
    }
    push_data(lua, self.entity);
    lua.duplicate(2);
    lua.raw_get(-2);
    return 1;
}

fn void EntityHandle.luau_newindex(&self, Lua* lua)
{
    if (!self.entity.alive())
    {
        lua.raise("cannot modify fields of an invalid entity");
    }
    push_data(lua, self.entity);
    lua.duplicate(2);
    lua.duplicate(3);
    lua.raw_set(-3);
}

fn EntityHandle entity_find(Lua* lua, Ctx{World} ctx, ZString name) @local
{
    Entity entity = names::find(ctx.ptr, name);
    if (!entity.id)
    {
        lua.raisef("entity with name '%s' does not exist", name);
    }
    return { entity };
}

fn Opt{EntityHandle} entity_try_find(Ctx{World} ctx, ZString name) @local
{
    Entity entity = names::find(ctx.ptr, name);
    if (!entity.id)
    {
        return {};
    }
    return { { entity }, true };
}

fn int spawn(Lua* lua) @local
{
    World* world  = lua.capture();
    ZString path  = lua.opt_zstring(1);
    // Allocate the userdata first so a VM allocation failure cannot orphan a native entity.
    Entity* value = &lua.create_userdata(EntityHandle).entity;
    *value = world.spawn();
    if (!value.id)
    {
        lua.raise("could not create entity");
    }
    if (path && !attach(lua, *value, path))
    {
        forget_entity(runtime(lua), *value);
        value.destroy();
        lua.rethrow();
    }
    return 1;
}

fn bool attach(Lua* lua, Entity entity, ZString path) @local
{
    Runtime* rt = runtime(lua);
    if (!rt || !rt.attach_callback)
    {
        return fail(lua, "script attachment is not configured");
    }
    int top = lua.top();
    if (!rt.attach_callback(entity, path, rt.attach_user))
    {
        if (lua.top() <= top)
        {
            return fail(lua, "could not attach script");
        }
        return false;
    }
    lua.set_top(top);
    return true;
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
