module glint::modules::script;
import glint::core, glint::ecs, glint::modules::script::bridge, luau, luau::raw;

struct LuauExport @local
{
    RegistryKey key;
    bool behavior;
    bool callable;
}

struct LuauCall @local
{
    RegistryKey key;
    ZString callback;
    Entity entity;
}

fn Backend luau_backend() @private
{
    static String[2] files = { ".luau", ".lua" };
    static String[2] packages = { "/init.luau", "/init.lua" };
    return {
        &open, &close, &install, &run_chunk, &load_export, &call_export, &release_export, &forget,
        { files[..], packages[..], true },
    };
}

fn bool open(Runtime* rt) @local
{
    Lua* lua = luau::new(&vm_allocate, rt.allocator) ?? null;
    rt.vm = lua;
    return lua && @ok(lua.exec_raw(&open_libraries, rt));
}

fn void close(Runtime* rt) @local
{
    Lua* lua = rt.vm;
    lua.close();
}

fn bool install(Runtime* rt) @local
{
    Lua* lua = rt.vm;
    return @ok(lua.exec_raw(&install_declarations, rt)) || capture_error(rt);
}

fn bool run_chunk(Runtime* rt, String source, ZString path) @local
{
    Lua* lua = rt.vm;
    return @ok(lua.exec(source, path)) || capture_error(rt);
}

fn ScriptRef load_export(Runtime* rt, String source, ZString path, bool behavior, bool* callable) @local
{
    Lua* lua = rt.vm;
    LuauExport result = { .behavior = behavior };
    if (catch lua.exec(source, path, &save_export, &result))
    {
        capture_error(rt);
        return 0;
    }
    *callable = result.callable;
    return (ScriptRef)result.key;
}

fn bool call_export(Runtime* rt, ScriptRef ref, ZString callback, Entity entity) @local
{
    Lua* lua = rt.vm;
    LuauCall args = { (RegistryKey)ref, callback, entity };
    return @ok(lua.exec_raw(&call_protected, &args)) || capture_error(rt);
}

fn void release_export(Runtime* rt, ScriptRef ref) @local
{
    Lua* lua = rt.vm;
    lua.remove_registry_value((RegistryKey)ref);
}

fn void forget(Runtime* rt, Entity entity) @local
{
    Lua* lua = rt.vm;
    int top = lua.top();
    if (catch lua.exec_raw(&forget_protected, &entity))
    {
        lua.set_top(top);
    }
}

fn int open_libraries(Lua* lua) @local
{
    Runtime* rt = lua.context();
    lua.push_light_userdata(rt);
    lua.set_registry_value_by_ptr(&runtime_key);
    register_entity(rt.allocator, lua);
    lua.load_std_libs({ BASE, STRING, MATH, TABLE, DEBUG });
    lua.push_light_userdata(rt);
    lua.create_c_function("require", &require_module, 1);
    lua.set_global("require");
    return 0;
}

fn void save_export(Lua* lua, void* context) @local
{
    LuauExport* result = context;
    result.callable = lua.is_table(-1);
    if (result.behavior && !result.callable)
    {
        lua.raise("behavior script must return a table");
    }
    if (lua.is_nil(-1))
    {
        lua.raise("required module must return a non-nil value");
    }
    result.key = lua.create_registry_value();
}

fn int call_protected(Lua* lua) @local
{
    LuauCall* args = lua.context();
    lua.registry_value(args.key);
    if (!lua.is_table(-1))
    {
        lua.raise("invalid behavior module");
    }
    lua.get_field(-1, args.callback);
    if (lua.is_nil(-1))
    {
        return 0;
    }
    if (!lua.is_function(-1))
    {
        lua.raise("behavior callback must be a function");
    }
    push_entity(lua, args.entity);
    lua.call_unprotected(1);
    return 0;
}

fn int require_module(Lua* lua) @local
{
    Runtime* rt = lua.capture();
    String name = check_name(lua, 1).str_view();
    if (require_singleton(lua, rt.host.world, name) || require_type(rt, lua, name))
    {
        return 1;
    }
    int ref = rt.host.import_script(rt.host.loader, caller_path(lua), name);
    if (!ref)
    {
        lua.raise(bridge::error(&rt.host));
    }
    lua.registry_value(ref);
    return 1;
}

// Late requires still resolve relative to the function that issued them.
fn String caller_path(Lua* lua) @local
{
    raw::Debug info;
    for (int level = 1; raw::lua_getinfo(lua, level, "s", &info); level++)
    {
        if (info.source)
        {
            String path = info.source.str_view().strip_prefix("@");
            if (path.starts_with("/"))
            {
                return path;
            }
        }
    }
    return "/";
}

fn bool capture_error(Runtime* rt) @local
{
    Lua* lua = rt.vm;
    fail(rt, lua.error_message("Luau error"));
    lua.pop();
    return false;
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
