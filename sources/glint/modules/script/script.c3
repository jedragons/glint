module glint::modules::script;
import glint::core, glint::ecs, luau::raw, libc;

alias AttachFn = fn bool(Entity entity, ZString path, void* user);
alias DestroyCallback = fn bool(Entity entity, void* user);

<* Owns the VM behind the opaque gscript_lua_Runtime handle. The allocator handle must outlive the VM. *>
struct Runtime
{
    Allocator* allocator;
    State* lua;
    AttachFn attach_callback;
    void* attach_user;
    DestroyCallback destroy_callback;
    void* destroy_user;
    DestroyFrame* destroying;
}

<*
 Create a Luau VM using the caller's allocator. Initialize libraries under VM protection.
 @return "An owned runtime, or null if allocation or initialization failed."
*>
fn Runtime* new_runtime(Allocator* allocator) @export("gscript_lua_new")
{
    if (!allocator) return null;
    Runtime* rt = core::calloc(allocator, 1, Runtime::size);
    if (!rt) return null;
    rt.allocator = allocator;
    rt.lua = raw::lua_newstate(&vm_allocate, allocator);
    if (!rt.lua || raw::lua_cpcall(rt.lua, &open_libraries, allocator) != raw::LUA_OK)
    {
        destroy_runtime(allocator, rt);
        return null;
    }
    return rt;
}

<* Release behavior references and stop using borrowed states before closing the VM. *>
fn void destroy_runtime(Allocator* allocator, Runtime* rt) @export("gscript_lua_destroy")
{
    if (!rt) return;
    if (rt.lua) raw::lua_close(rt.lua);
    core::free(allocator, rt);
}

<* Borrow the main thread until the runtime closes. *>
fn State* state(Runtime* rt) @export("gscript_lua_state") => rt ? rt.lua : null;

<* Execute a chunk, discarding results. A failed compilation or call leaves one error on the stack. *>
fn bool run(Allocator* allocator, Runtime* rt, char* source, usz length, ZString name) @export("gscript_lua_run")
{
    if (!rt || !source) return false;
    return execute(rt.lua, source, length, name, null);
}

<*
 Load a chunk returning a behavior table. Release a successful reference with release_module.
 @return "A registry reference or LUA_NOREF on failure."
*>
fn int load_module(Allocator* allocator, Runtime* rt, char* source, usz length, ZString name) @export("gscript_lua_load_module")
{
    int ref = raw::LUA_NOREF;
    if (!rt || !source || !execute(rt.lua, source, length, name, &ref)) return raw::LUA_NOREF;
    return ref;
}

<* Missing callbacks are optional. A failed callback leaves its error on the stack. *>
fn bool call_module(Runtime* rt, int ref, ZString callback, Entity entity) @export("gscript_lua_call_module")
{
    if (!rt || !callback || !entity.alive()) return false;
    CallArgs args = { ref, callback, entity };
    return raw::lua_cpcall(rt.lua, &call_protected, &args) == raw::LUA_OK;
}

fn void release_module(Allocator* allocator, Runtime* rt, int ref) @export("gscript_lua_release_module")
{
    if (rt) raw::lua_unref(rt.lua, ref);
}

<* A null callback disconnects the behavior manager. *>
fn void set_entity_attach(Runtime* rt, AttachFn callback, void* user) @export("gscript_lua_set_entity_attach")
{
    if (!rt) return;
    rt.attach_callback = callback;
    rt.attach_user = user;
}

<* A destroy callback can veto destruction by returning false and leaving an error on the stack. *>
fn void set_entity_destroy(Runtime* rt, DestroyCallback callback, void* user) @export("gscript_lua_set_entity_destroy")
{
    if (!rt) return;
    rt.destroy_callback = callback;
    rt.destroy_user = user;
}

<* Consume one error. Avoid allocating while reporting VM memory failures. *>
fn void take_error(Runtime* rt, char* error, usz size) @export("gscript_lua_take_error")
{
    State* l        = state(rt);
    bool present    = l && raw::lua_gettop(l) > 0;
    ZString message = present && raw::lua_type(l, -1) == raw::LUA_TSTRING ? raw::lua_tostring(l, -1) : "Lua error";
    if (error && size) libc::snprintf(error, size, "%s", message);
    if (present) raw::lua_pop(l, 1);
}

fn void* vm_allocate(void* context, void* ptr, usz old_size, usz size) @local
{
    if (!size)
    {
        core::free(context, ptr);
        return null;
    }
    return ptr ? core::realloc(context, ptr, size) : core::alloc(context, size);
}

fn void open_library(State* l, ZString name, CFunction func) @local
{
    raw::lua_pushcfunction(l, func, name);
    raw::lua_pushstring(l, name);
    raw::lua_call(l, 1, 0);
}

fn int open_libraries(State* l) @local
{
    register_entity(raw::lua_touserdata(l, 1), l);
    open_library(l, "", &raw::luaopen_base);
    open_library(l, raw::LUA_STRLIBNAME, &raw::luaopen_string);
    open_library(l, raw::LUA_MATHLIBNAME, &raw::luaopen_math);
    open_library(l, raw::LUA_TABLIBNAME, &raw::luaopen_table);
    open_library(l, raw::LUA_DBLIBNAME, &raw::luaopen_debug);
    register_logging(l);
    return 0;
}

struct Chunk @private
{
    char* bytes;
    usz size;
    ZString name;
    int* reference;
}

<* The compiler uses libc. Keep ownership outside the frames that Luau can leave via longjmp. *>
fn bool execute(State* l, char* source, usz length, ZString name, int* reference) @local
{
    Chunk chunk = { .name = name ? name : "script", .reference = reference };
    chunk.bytes = raw::luau_compile(source, length, null, &chunk.size);
    if (!chunk.bytes) return fail(l, "could not allocate Luau bytecode");
    defer libc::free(chunk.bytes);
    return raw::lua_cpcall(l, &execute_protected, &chunk) == raw::LUA_OK;
}

fn int execute_protected(State* l) @local
{
    Chunk* chunk = raw::lua_touserdata(l, 1);
    if (raw::luau_load(l, chunk.name, chunk.bytes, chunk.size, 0) != raw::LUA_OK) raw::lua_error(l);
    raw::lua_call(l, 0, chunk.reference ? 1 : 0);
    if (chunk.reference)
    {
        if (!raw::lua_istable(l, -1)) raw::luaL_error(l, "behavior script must return a table");
        *chunk.reference = raw::lua_ref(l, -1);
    }
    return 0;
}

struct CallArgs @private
{
    int reference;
    ZString callback;
    Entity entity;
}

fn int call_protected(State* l) @local
{
    CallArgs* args = raw::lua_touserdata(l, 1);
    if (args.reference <= 0 || raw::lua_getref(l, args.reference) != raw::LUA_TTABLE)
    {
        raw::luaL_error(l, "invalid behavior module");
    }
    raw::lua_getfield(l, -1, args.callback);
    if (raw::lua_isnil(l, -1)) return 0;
    if (!raw::lua_isfunction(l, -1)) raw::luaL_error(l, "behavior callback must be a function");
    push_entity(l, args.entity);
    raw::lua_call(l, 1, 0);
    return 0;
}

<* Leave one error on the stack even if allocating the message fails. *>
fn bool fail(State* l, ZString message) @private
{
    raw::lua_cpcall(l, &raise_message, message);
    return false;
}

fn int raise_message(State* l) @local
{
    raw::lua_pushstring(l, (ZString)raw::lua_touserdata(l, 1));
    raw::lua_error(l);
}
