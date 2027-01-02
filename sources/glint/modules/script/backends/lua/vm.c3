module glint::modules::script::lua;
import glint::core, glint::ecs, glint::modules::script::bridge, lua::raw, libc;

struct Vm
{
    Allocator* allocator;
    Host* host;
    State* state;
    char[1024] diagnostic;
}

struct Chunk @local
{
    String source;
    ZString path;
    bool behavior;
    bool* callable;
    int ref;
}

struct Callback @local
{
    int ref;
    ZString name;
    Entity entity;
}

<* The host and allocator are borrowed until destroy completes, including finalizers. *>
fn Vm* create(Allocator* allocator, void* host)
{
    if (!allocator)
    {
        return null;
    }

    Vm* vm = core::calloc(allocator, 1, Vm::size);
    if (!vm)
    {
        return null;
    }
    vm.allocator = allocator;
    vm.host = host;
    vm.state = raw::lua_newstate(&allocate, vm, raw::luaL_makeseed(null));
    if (!vm.state || !protect(vm, &initialize, null))
    {
        destroy(vm);
        return null;
    }
    return vm;
}

fn void destroy(Vm* vm)
{
    if (!vm)
    {
        return;
    }
    if (vm.state)
    {
        raw::lua_close(vm.state);
    }
    core::free(vm.allocator, vm);
}

fn bool install(Vm* vm)
{
    if (!vm || !vm.host || !protect(vm, &globals, null))
    {
        return false;
    }
    vm.diagnostic[0] = 0;
    if (bridge::publish(vm.host, vm, &publish))
    {
        return true;
    }
    if (vm.diagnostic[0] == 0)
    {
        record(vm, bridge::error(vm.host));
    }
    return false;
}

fn bool run(Vm* vm, String source, ZString path)
{
    Chunk chunk = { .source = source, .path = path };
    return protect(vm, &execute, &chunk);
}

fn int load(Vm* vm, String source, ZString path)
{
    bool callable;
    return load_export(vm, source, path, true, &callable);
}

<*
 The caller owns the returned registry reference. Only tables can serve as behaviors.
 @require callable != null
*>
fn int load_export(Vm* vm, String source, ZString path, bool behavior, bool* callable)
{
    *callable = false;
    Chunk chunk = { .source = source, .path = path, .behavior = behavior, .callable = callable };
    return protect(vm, &execute, &chunk) ? chunk.ref : 0;
}

fn bool call(Vm* vm, int ref, ZString callback, Entity entity)
{
    Callback event = { ref, callback, entity };
    return protect(vm, &invoke, &event);
}

fn void release(Vm* vm, int ref)
{
    if (vm && ref > 0)
    {
        raw::luaL_unref(vm.state, raw::LUA_REGISTRYINDEX, ref);
    }
}

fn ZString error(Vm* vm) => vm ? (ZString)&vm.diagnostic[0] : "invalid Lua VM";

fn Vm* context(State* l) @private
{
    void* vm;
    raw::lua_getallocf(l, &vm);
    return vm;
}

// Place even lookup and registry operations under pcall: they may run user
// metamethods or allocate. A C function without upvalues needs no allocation.
fn bool protect(Vm* vm, CFunction body, void* args) @private
{
    if (!vm)
    {
        return false;
    }
    State* l = vm.state;
    raw::lua_pushcfunction(l, body);
    raw::lua_pushlightuserdata(l, args);
    if (raw::lua_pcall(l, 1, 0, 0) == raw::LUA_OK)
    {
        return true;
    }

    // Avoid allocating or invoking __tostring after leaving the protected call.
    ZString message = raw::lua_type(l, -1) == raw::LUA_TSTRING ? raw::lua_tolstring(l, -1, null) : "Lua error";
    record(vm, message);
    raw::lua_pop(l, 1);
    return false;
}

fn void record(Vm* vm, ZString message) @local
{
    libc::snprintf(&vm.diagnostic[0], vm.diagnostic.len, "%s", message);
}

fn void* allocate(void* user, void* ptr, usz old_size, usz size) @local
{
    Vm* vm = user;
    if (size == 0)
    {
        core::free(vm.allocator, ptr);
        return null;
    }
    return ptr ? core::realloc(vm.allocator, ptr, size) : core::alloc(vm.allocator, size);
}

fn int initialize(State* l) @local
{
    open(l, "_G", &raw::luaopen_base);
    foreach (name : (ZString[]){ "dofile", "loadfile", "load" })
    {
        raw::lua_pushnil(l);
        raw::lua_setglobal(l, name);
    }
    open(l, "coroutine", &raw::luaopen_coroutine);
    open(l, "math", &raw::luaopen_math);
    open(l, "string", &raw::luaopen_string);
    open(l, "table", &raw::luaopen_table);
    open(l, "utf8", &raw::luaopen_utf8);
    register_handles(l);
    return 0;
}

fn void open(State* l, ZString name, CFunction loader) @local
{
    raw::luaL_requiref(l, name, loader, 1);
    raw::lua_pop(l, 1);
}

fn int execute(State* l) @local
{
    Chunk* chunk = raw::lua_touserdata(l, 1);
    String source = chunk.source;
    ZString path = chunk.path ? chunk.path : "=chunk";
    if (raw::luaL_loadbufferx(l, source.ptr, (usz)source.len, path, "t") != raw::LUA_OK)
    {
        return raw::lua_error(l);
    }
    Host* host = context(l).host;
    if (host && host.import_script)
    {
        bind_require(l, path);
    }
    raw::lua_call(l, 0, chunk.callable ? 1 : 0);
    if (chunk.callable)
    {
        int type = raw::lua_type(l, -1);
        if (chunk.behavior && type != raw::LUA_TTABLE)
        {
            return raw::luaL_error(l, "Lua behavior must return a table");
        }
        if (type == raw::LUA_TNIL)
        {
            return raw::luaL_error(l, "Lua module must return a non-nil value");
        }
        chunk.ref = raw::luaL_ref(l, raw::LUA_REGISTRYINDEX);
        *chunk.callable = type == raw::LUA_TTABLE;
    }
    return 0;
}

fn int invoke(State* l) @local
{
    Callback* event = raw::lua_touserdata(l, 1);
    if (!event.name || raw::lua_rawgeti(l, raw::LUA_REGISTRYINDEX, event.ref) != raw::LUA_TTABLE)
    {
        return raw::luaL_error(l, "invalid Lua behavior reference");
    }

    int type = raw::lua_getfield(l, -1, event.name);
    if (type == raw::LUA_TNIL)
    {
        return 0;
    }
    if (type != raw::LUA_TFUNCTION)
    {
        return raw::luaL_error(l, "Lua behavior callback '%s' must be a function", event.name);
    }

    Host* host = context(l).host;
    Handle* entity = bridge::entity(host, event.entity);
    if (!entity)
    {
        return host_error(l);
    }
    Value value = { .kind = OBJECT, .handle = entity };
    push_result(l, &value);
    raw::lua_call(l, 1, 0);
    return 0;
}
