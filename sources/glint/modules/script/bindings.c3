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
fn void register_entity(Allocator* allocator, State* l) @export("gscript_bindings_register_entity")
{
    if (l.new_metatable(EntityHandle::get_tag("luau")))
    {
        l.methods({
            { "__index", &entity_index },
            { "__newindex", &entity_newindex },
            { "valid", &entity_valid },
            { "destroy", &entity_destroy },
            { "attach_module", &entity_attach },
        });
    }
    l.pop();
}

<* Install the global logging functions under VM protection. *>
fn void register_logging(State* l) @export("gscript_bindings_register_logging")
{
    logger(l, "log_trace", LOG_TRACE, false);
    logger(l, "log_debug", LOG_DEBUG, false);
    logger(l, "log_info", LOG_INFO, false);
    logger(l, "log_warn", LOG_WARN, false);
    logger(l, "log_error", LOG_ERROR, false);
    logger(l, "log_fatal", LOG_ERROR, true);
}

<* Push a generation-checked handle. The world must outlive the VM. *>
fn void push_entity(State* l, Entity entity) @export("gscript_bindings_push_entity")
{
    l.new_userdata(EntityHandle).entity = entity;
}

<* Check the userdata type. A correctly typed handle can still refer to a dead entity. *>
fn Entity check_entity(State* l, int index) @export("gscript_bindings_check_entity")
{
    return l.check_userdata(EntityHandle, index).entity;
}

<* Require a live entity from the world that owns the component binding. *>
fn Entity check_live_entity(State* l, World* world, int index = 1)
{
    Entity entity = check_entity(l, index);
    if (entity.world != world || !entity.alive()) l.raise("Entity is invalid or belongs to a different world");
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
    return @ok(rt.lua.protect(&bind_protected, &binding));
}

<* Discard only the specified entity generation's fields, including after native destruction. *>
fn void forget_entity(Runtime* rt, Entity entity) @export("gscript_bindings_forget_entity")
{
    if (!rt || !entity.world) return;
    State* l = rt.lua;
    int top  = l.top();
    if (catch l.protect(&forget_protected, &entity)) l.set_top(top);
}

<* Preserve all 64 bits of the registry key, including the slot generation. *>
fn void push_id(State* l, Id id) @local
{
    l.push((String)((char*)&id)[:Id::size]);
}

fn int forget_protected(State* l) @local
{
    Entity* entity = l.context();
    l.registry_get(entity.world);
    if (l.is_table(-1))
    {
        push_id(l, entity.id);
        l.push_nil();
        l.raw_set(-3);
    }
    return 0;
}

fn int bind_protected(State* l) @local
{
    WorldBinding* binding = l.context();
    l.push_pointer(binding.rt);
    l.registry_set(&runtime_key);
    l.new_table();
    find_method(l, binding.world, "find", true);
    find_method(l, binding.world, "try_find", false);
    l.set_global("Entity");
    l.push_pointer(binding.world);
    l.push_function("spawn", &spawn, 1);
    l.set_global("spawn");
    return 0;
}

fn void find_method(State* l, World* world, ZString name, bool required) @local
{
    l.push_pointer(world);
    l.push(required);
    l.push_function(name, &entity_find, 2);
    l.set_field(-2, name);
}

fn Runtime* runtime(State* l) @local
{
    l.registry_get(&runtime_key);
    Runtime* rt = l.pointer(-1);
    l.pop();
    return rt;
}

fn int entity_valid(State* l) @local
{
    l.push(check_entity(l, 1).alive());
    return 1;
}

fn int entity_find(State* l) @local
{
    World* world  = l.capture();
    ZString name  = l.check_zstring(1);
    Entity entity = name_find(world, name);
    if (entity.id)
    {
        push_entity(l, entity);
    }
    else if (l.boolean(luau::upvalue(2)))
    {
        l.raisef("entity with name '%s' does not exist", name);
    }
    else
    {
        l.push_nil();
    }
    return 1;
}

fn int spawn(State* l) @local
{
    World* world  = l.capture();
    ZString path  = l.opt_zstring(1);
    // Allocate the userdata first so a VM allocation failure cannot orphan a native entity.
    Entity* value = &l.new_userdata(EntityHandle).entity;
    *value = world.spawn();
    if (!value.id) l.raise("could not create entity");
    if (path && !attach(l, *value, path))
    {
        forget_entity(runtime(l), *value);
        value.destroy();
        l.rethrow();
    }
    return 1;
}

fn int entity_attach(State* l) @local
{
    Entity entity = check_entity(l, 1);
    ZString path  = l.check_zstring(2);
    if (!entity.alive()) l.raise("cannot attach a script to an invalid entity");
    if (!attach(l, entity, path)) l.rethrow();
    return 0;
}

fn bool attach(State* l, Entity entity, ZString path) @local
{
    Runtime* rt = runtime(l);
    if (!rt || !rt.attach_callback) return fail(l, "script attachment is not configured");
    int top = l.top();
    if (!rt.attach_callback(entity, path, rt.attach_user))
    {
        if (l.top() <= top) return fail(l, "could not attach script");
        return false;
    }
    l.set_top(top);
    return true;
}

fn int entity_destroy(State* l) @local
{
    Entity entity = check_entity(l, 1);
    if (!entity.alive()) l.raise("cannot destroy an invalid entity");
    Runtime* rt = runtime(l);
    if (rt && rt.destroy_callback)
    {
        for (DestroyFrame* it = rt.destroying; it; it = it.previous)
        {
            if (it.entity.world == entity.world && it.entity.id == entity.id) return 0;
        }
        // Restore the chain even if a native callback raises a VM error.
        DestroyFrame frame = { entity, rt.destroying };
        rt.destroying = &frame;
        bool ok = @ok(l.protect(&destroy_protected, rt));
        rt.destroying = frame.previous;
        if (!ok) l.rethrow();
    }
    forget_entity(rt, entity);
    entity.destroy();
    return 0;
}

fn int destroy_protected(State* l) @local
{
    Runtime* rt = l.context();
    if (!rt.destroy_callback(rt.destroying.entity, rt.destroy_user))
    {
        if (l.top() <= 1) l.raise("entity destroy callback failed");
        l.rethrow();
    }
    return 0;
}

<* Resolve on each access so existing handles follow a replacement behavior. *>
fn void push_data(State* l, Entity entity) @local
{
    Component id       = entity.world.find_component(BEHAVIOR_TYPE);
    Behavior* behavior = id ? entity.get(id) : null;
    if (behavior)
    {
        if (behavior.lua != l.main_thread()) l.raise("behavior belongs to a different Lua runtime");
        l.push_ref(behavior.state_ref);
        return;
    }
    l.registry_get(entity.world);
    if (l.is_nil(-1))
    {
        l.pop();
        l.new_table();
        l.duplicate();
        l.registry_set(entity.world);
    }
    push_id(l, entity.id);
    l.raw_get(-2);
    if (l.is_nil(-1))
    {
        l.pop();
        l.new_table();
        push_id(l, entity.id);
        l.duplicate(-2);
        l.raw_set(-4);
    }
    l.remove(-2);
}

fn int entity_index(State* l) @local
{
    Entity entity = check_entity(l, 1);
    l.get_metatable(EntityHandle::get_tag("luau"));
    l.duplicate(2);
    l.raw_get(-2);
    if (!l.is_nil(-1)) return 1;
    l.pop(2);
    if (!entity.alive()) l.raise("cannot access fields of an invalid entity");
    if (l.matches(2, "name"))
    {
        l.push(name_get(entity));
    }
    else
    {
        push_data(l, entity);
        l.duplicate(2);
        l.raw_get(-2);
    }
    return 1;
}

fn int entity_newindex(State* l) @local
{
    Entity entity = check_entity(l, 1);
    if (!entity.alive()) l.raise("cannot modify fields of an invalid entity");
    if (l.matches(2, "name"))
    {
        ZString name;
        if (!l.is_nil(3))
        {
            String bytes = l.check_string(3);
            name = (ZString)bytes.ptr;
            if (name.len() != bytes.len) l.raise("entity name contains a zero byte");
        }
        if (!name_set(entity, name)) l.raise("could not set entity name (duplicate name or allocation failure)");
        return 0;
    }
    push_data(l, entity);
    l.duplicate(2);
    l.duplicate(3);
    l.raw_set(-3);
    return 0;
}

fn void logger(State* l, ZString name, int level, bool fatal) @local
{
    l.push(level);
    l.push(fatal);
    l.push_function(name, &write_log, 2);
    l.set_global(name);
}

fn int write_log(State* l) @local
{
    int level = l.check_int(luau::upvalue());
    l.join_args();
    log_message(level, "%s", l.check_zstring(-1));
    if (l.boolean(luau::upvalue(2))) l.raise("log_fatal called");
    return 0;
}
