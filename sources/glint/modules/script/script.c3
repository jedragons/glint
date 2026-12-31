module glint::modules::script;
import glint::core, glint::ecs, glint::modules::script::bridge, luau, libc;

alias AttachFn = fn bool(Entity entity, ZString path, void* user);
alias DestroyCallback = fn bool(Entity entity, void* user);

<* Owns the VM behind the opaque gscript_lua_Runtime handle. The allocator handle must outlive the VM. *>
struct Runtime
{
    Allocator* allocator;
    Lua* lua;
    bridge::Host host;
    Behaviors* behaviors;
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
    rt.host.allocator = allocator;
    rt.lua = luau::new(&vm_allocate, allocator) ?? null;
    if (!rt.lua || !@ok(rt.lua.exec_raw(&open_libraries, rt)))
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
    if (rt.lua) rt.lua.close();
    if (rt.host.registry.allocator) rt.host.registry.free();
    core::free(allocator, rt);
}

<* Borrow the main thread until the runtime closes. *>
fn Lua* state(Runtime* rt) @export("gscript_lua_state") => rt ? rt.lua : null;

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
fn RegistryKey load_module(
    Allocator* allocator, Runtime* rt, char* source, usz length, ZString name
) @export("gscript_lua_load_module")
{
    RegistryKey ref = luau::NO_REF;
    if (!rt || !source || !execute(rt.lua, source, length, name, &ref)) return luau::NO_REF;
    return ref;
}

<* Missing callbacks are optional. A failed callback leaves its error on the stack. *>
fn bool call_module(Runtime* rt, RegistryKey ref, ZString callback, Entity entity) @export("gscript_lua_call_module")
{
    if (!rt || !callback || !entity.alive()) return false;
    CallArgs args = { ref, callback, entity };
    return @ok(rt.lua.exec_raw(&call_protected, &args));
}

fn void release_module(Allocator* allocator, Runtime* rt, RegistryKey ref) @export("gscript_lua_release_module")
{
    if (rt) rt.lua.remove_registry_value(ref);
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
    Lua* lua        = state(rt);
    ZString message = lua ? lua.error_message("Lua error") : "Lua error";
    if (error && size) libc::snprintf(error, size, "%s", message);
    if (lua && lua.top()) lua.pop();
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

fn int open_libraries(Lua* lua) @local
{
    Runtime* rt = lua.context();
    lua.push_light_userdata(rt);
    lua.set_registry_value_by_ptr(&runtime_key);
    register_entity(rt.allocator, lua);
    lua.load_std_libs({ BASE, STRING, MATH, TABLE, DEBUG });
    register_logging(lua);
    lua.push_light_userdata(rt);
    lua.create_c_function("require", &require_module, 1);
    lua.set_global("require");
    return 0;
}

fn bool execute(Lua* lua, char* source, usz length, ZString name, RegistryKey* reference) @local
{
    if (length > (usz)sz::max) return fail(lua, "Luau source is too large");
    String text = (String)source[:(sz)length];
    return @ok(lua.exec(text, name ? name : "script", reference ? &save_module : null, reference));
}

fn void save_module(Lua* lua, void* context) @local
{
    if (!lua.is_table(-1)) lua.raise("behavior script must return a table");
    RegistryKey* reference = context;
    *reference = lua.create_registry_value();
}

struct CallArgs @private
{
    RegistryKey reference;
    ZString callback;
    Entity entity;
}

fn int call_protected(Lua* lua) @local
{
    CallArgs* args = lua.context();
    if (args.reference <= 0) lua.raise("invalid behavior module");
    lua.registry_value(args.reference);
    if (!lua.is_table(-1)) lua.raise("invalid behavior module");
    lua.get_field(-1, args.callback);
    if (lua.is_nil(-1)) return 0;
    if (!lua.is_function(-1)) lua.raise("behavior callback must be a function");
    push_entity(lua, args.entity);
    lua.call_unprotected(1);
    return 0;
}

fn bool fail(Lua* lua, ZString message) @private
{
    lua.push_error(message);
    return false;
}
