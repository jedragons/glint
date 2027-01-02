module glint::modules::script;
import glint::ecs, glint::modules::script::lua;

fn Backend lua_backend() @private
{
    static String[1] files = { ".lua" };
    static String[1] packages = { "/init.lua" };
    return {
        &open, &close, &install, &run_chunk, &load_export, &call_export, &release_export, &forget,
        { files[..], packages[..], true },
    };
}

fn bool open(Runtime* rt) @local
{
    rt.vm = lua::create(rt.allocator, &rt.host);
    return rt.vm != null;
}

fn void close(Runtime* rt) @local => lua::destroy(rt.vm);

fn bool install(Runtime* rt) @local => lua::install(rt.vm) || fail(rt, lua::error(rt.vm));

fn bool run_chunk(Runtime* rt, String source, ZString path) @local
{
    return lua::run(rt.vm, source, path) || fail(rt, lua::error(rt.vm));
}

fn ScriptRef load_export(Runtime* rt, String source, ZString path, bool behavior, bool* callable) @local
{
    int ref = lua::load_export(rt.vm, source, path, behavior, callable);
    if (!ref)
    {
        fail(rt, lua::error(rt.vm));
        return 0;
    }
    return ref;
}

fn bool call_export(Runtime* rt, ScriptRef ref, ZString callback, Entity entity) @local
{
    return lua::call(rt.vm, (int)ref, callback, entity) || fail(rt, lua::error(rt.vm));
}

fn void release_export(Runtime* rt, ScriptRef ref) @local => lua::release(rt.vm, (int)ref);

fn void forget(Runtime* rt, Entity entity) @local => lua::forget(rt.vm, entity.id);
