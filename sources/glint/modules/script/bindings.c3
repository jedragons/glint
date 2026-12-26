module glint::modules::script;
import glint::ecs, luau::raw, libc;

const ZString ENTITY_META @local = "glint.Entity";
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
    if (raw::luaL_newmetatable(l, ENTITY_META) != 0)
    {
        method(l, "__index", &entity_index);
        method(l, "__newindex", &entity_newindex);
        method(l, "valid", &entity_valid);
        method(l, "destroy", &entity_destroy);
        method(l, "attach_module", &entity_attach);
    }
    raw::lua_pop(l, 1);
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
    Entity* value = new_handle(l);
    *value = entity;
}

<* Check the userdata type. A correctly typed handle can still refer to a dead entity. *>
fn Entity check_entity(State* l, int index) @export("gscript_bindings_check_entity")
{
    Entity* value = raw::luaL_checkudata(l, index, ENTITY_META);
    return *value;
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
    return raw::lua_cpcall(rt.lua, &bind_protected, &binding) == raw::LUA_OK;
}

<* Discard only the specified entity generation's fields, including after native destruction. *>
fn void forget_entity(Runtime* rt, Entity entity) @export("gscript_bindings_forget_entity")
{
    if (!rt || !entity.world) return;
    State* l = rt.lua;
    int top  = raw::lua_gettop(l);
    if (raw::lua_cpcall(l, &forget_protected, &entity) != raw::LUA_OK) raw::lua_settop(l, top);
}

fn int forget_protected(State* l) @local
{
    Entity* entity = raw::lua_touserdata(l, 1);
    if (raw::lua_rawgetp(l, raw::LUA_REGISTRYINDEX, entity.world) == raw::LUA_TTABLE)
    {
        raw::lua_pushlstring(l, (char*)&entity.id, Id::size);
        raw::lua_pushnil(l);
        raw::lua_rawset(l, -3);
    }
    return 0;
}

fn void method(State* l, ZString name, CFunction func) @local
{
    raw::lua_pushcfunction(l, func, name);
    raw::lua_setfield(l, -2, name);
}

fn int bind_protected(State* l) @local
{
    WorldBinding* binding = raw::lua_touserdata(l, 1);
    raw::lua_pushlightuserdata(l, binding.rt);
    raw::lua_rawsetp(l, raw::LUA_REGISTRYINDEX, &runtime_key);
    raw::lua_newtable(l);
    find_method(l, binding.world, "find", true);
    find_method(l, binding.world, "try_find", false);
    raw::lua_setglobal(l, "Entity");
    raw::lua_pushlightuserdata(l, binding.world);
    raw::lua_pushcclosure(l, &spawn, "spawn", 1);
    raw::lua_setglobal(l, "spawn");
    return 0;
}

fn void find_method(State* l, World* world, ZString name, bool required) @local
{
    raw::lua_pushlightuserdata(l, world);
    raw::lua_pushboolean(l, (int)required);
    raw::lua_pushcclosure(l, &entity_find, name, 2);
    raw::lua_setfield(l, -2, name);
}

fn Runtime* runtime(State* l) @local
{
    raw::lua_rawgetp(l, raw::LUA_REGISTRYINDEX, &runtime_key);
    Runtime* rt = raw::lua_touserdata(l, -1);
    raw::lua_pop(l, 1);
    return rt;
}

fn Entity* new_handle(State* l) @local
{
    Entity* value = raw::lua_newuserdata(l, Entity::size);
    raw::luaL_getmetatable(l, ENTITY_META);
    raw::lua_setmetatable(l, -2);
    return value;
}

fn int entity_valid(State* l) @local
{
    raw::lua_pushboolean(l, (int)check_entity(l, 1).alive());
    return 1;
}

fn int entity_find(State* l) @local
{
    World* world  = raw::lua_touserdata(l, raw::lua_upvalueindex(1));
    ZString name  = raw::luaL_checkstring(l, 1);
    Entity entity = name_find(world, name);
    if (entity.id)
    {
        push_entity(l, entity);
    }
    else if (raw::lua_toboolean(l, raw::lua_upvalueindex(2)))
    {
        raw::luaL_error(l, "entity with name '%s' does not exist", name);
    }
    else
    {
        raw::lua_pushnil(l);
    }
    return 1;
}

fn int spawn(State* l) @local
{
    World* world  = raw::lua_touserdata(l, raw::lua_upvalueindex(1));
    ZString path  = raw::luaL_optstring(l, 1, null);
    // Allocate the userdata first so a VM allocation failure cannot orphan a native entity.
    Entity* value = new_handle(l);
    *value = world.spawn();
    if (!value.id) raw::luaL_error(l, "could not create entity");
    if (path && !attach(l, *value, path))
    {
        forget_entity(runtime(l), *value);
        value.destroy();
        raw::lua_error(l);
    }
    return 1;
}

fn int entity_attach(State* l) @local
{
    Entity entity = check_entity(l, 1);
    ZString path  = raw::luaL_checkstring(l, 2);
    if (!entity.alive()) raw::luaL_error(l, "cannot attach a script to an invalid entity");
    if (!attach(l, entity, path)) raw::lua_error(l);
    return 0;
}

fn bool attach(State* l, Entity entity, ZString path) @local
{
    Runtime* rt = runtime(l);
    if (!rt || !rt.attach_callback) return fail(l, "script attachment is not configured");
    int top = raw::lua_gettop(l);
    if (!rt.attach_callback(entity, path, rt.attach_user))
    {
        if (raw::lua_gettop(l) <= top) return fail(l, "could not attach script");
        return false;
    }
    raw::lua_settop(l, top);
    return true;
}

fn int entity_destroy(State* l) @local
{
    Entity entity = check_entity(l, 1);
    if (!entity.alive()) raw::luaL_error(l, "cannot destroy an invalid entity");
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
        int status = raw::lua_cpcall(l, &destroy_protected, rt);
        rt.destroying = frame.previous;
        if (status != raw::LUA_OK) raw::lua_error(l);
    }
    forget_entity(rt, entity);
    entity.destroy();
    return 0;
}

fn int destroy_protected(State* l) @local
{
    Runtime* rt = raw::lua_touserdata(l, 1);
    if (!rt.destroy_callback(rt.destroying.entity, rt.destroy_user))
    {
        if (raw::lua_gettop(l) <= 1) raw::luaL_error(l, "entity destroy callback failed");
        raw::lua_error(l);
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
        if (behavior.lua != raw::lua_mainthread(l)) raw::luaL_error(l, "behavior belongs to a different Lua runtime");
        raw::lua_getref(l, behavior.state_ref);
        return;
    }
    if (raw::lua_rawgetp(l, raw::LUA_REGISTRYINDEX, entity.world) == raw::LUA_TNIL)
    {
        raw::lua_pop(l, 1);
        raw::lua_newtable(l);
        raw::lua_pushvalue(l, -1);
        raw::lua_rawsetp(l, raw::LUA_REGISTRYINDEX, entity.world);
    }
    // Preserve all 64 bits, including the slot generation.
    raw::lua_pushlstring(l, (char*)&entity.id, Id::size);
    if (raw::lua_rawget(l, -2) == raw::LUA_TNIL)
    {
        raw::lua_pop(l, 1);
        raw::lua_newtable(l);
        raw::lua_pushlstring(l, (char*)&entity.id, Id::size);
        raw::lua_pushvalue(l, -2);
        raw::lua_rawset(l, -4);
    }
    raw::lua_remove(l, -2);
}

fn bool is_name(State* l) @local
{
    return raw::lua_type(l, 2) == raw::LUA_TSTRING && raw::lua_strlen(l, 2) == 4 && libc::strcmp(raw::lua_tostring(l, 2), "name") == 0;
}

fn int entity_index(State* l) @local
{
    Entity entity = check_entity(l, 1);
    raw::luaL_getmetatable(l, ENTITY_META);
    raw::lua_pushvalue(l, 2);
    if (raw::lua_rawget(l, -2) != raw::LUA_TNIL) return 1;
    raw::lua_pop(l, 2);
    if (!entity.alive()) raw::luaL_error(l, "cannot access fields of an invalid entity");
    if (is_name(l))
    {
        raw::lua_pushstring(l, name_get(entity));
    }
    else
    {
        push_data(l, entity);
        raw::lua_pushvalue(l, 2);
        raw::lua_rawget(l, -2);
    }
    return 1;
}

fn int entity_newindex(State* l) @local
{
    Entity entity = check_entity(l, 1);
    if (!entity.alive()) raw::luaL_error(l, "cannot modify fields of an invalid entity");
    if (is_name(l))
    {
        ZString name;
        if (!raw::lua_isnil(l, 3))
        {
            usz length;
            name = raw::luaL_checklstring(l, 3, &length);
            if ((usz)name.len() != length) raw::luaL_error(l, "entity name contains a zero byte");
        }
        if (!name_set(entity, name)) raw::luaL_error(l, "could not set entity name (duplicate name or allocation failure)");
        return 0;
    }
    push_data(l, entity);
    raw::lua_pushvalue(l, 2);
    raw::lua_pushvalue(l, 3);
    raw::lua_rawset(l, -3);
    return 0;
}

fn void logger(State* l, ZString name, int level, bool fatal) @local
{
    raw::lua_pushinteger(l, level);
    raw::lua_pushboolean(l, (int)fatal);
    raw::lua_pushcclosure(l, &write_log, name, 2);
    raw::lua_setglobal(l, name);
}

fn int write_log(State* l) @local
{
    int level = raw::lua_tointeger(l, raw::lua_upvalueindex(1));
    int count = raw::lua_gettop(l);
    Strbuf buffer;
    raw::luaL_buffinit(l, &buffer);
    for (int i = 1; i <= count; i++)
    {
        if (i > 1) raw::luaL_addchar(&buffer, ' ');
        raw::luaL_addvalueany(&buffer, i);
    }
    raw::luaL_pushresult(&buffer);
    log_message(level, "%s", raw::lua_tostring(l, -1));
    if (raw::lua_toboolean(l, raw::lua_upvalueindex(2))) raw::luaL_error(l, "log_fatal called");
    return 0;
}
