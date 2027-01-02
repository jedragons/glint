module glint::modules::script;
import glint::ecs, glint::modules::script::quickjs;

fn Backend quickjs_backend() @private
{
    static String[2] files = { ".js", ".mjs" };
    static String[2] packages = { "/index.js", "/index.mjs" };
    return {
        &open, &close, &install, &run_chunk, &load_export, &call_export, &release_export, &forget,
        { files[..], packages[..], false },
    };
}

fn bool open(Runtime* rt) @local
{
    rt.vm = quickjs::create(rt.allocator, &rt.host);
    return rt.vm != null;
}

fn void close(Runtime* rt) @local => quickjs::destroy(rt.vm);

fn bool install(Runtime* rt) @local => quickjs::install(rt.vm) || fail(rt, quickjs::error(rt.vm));

fn bool run_chunk(Runtime* rt, String source, ZString path) @local
{
    return quickjs::run(rt.vm, source, path) || fail(rt, quickjs::error(rt.vm));
}

fn ScriptRef load_export(Runtime* rt, String source, ZString path, bool behavior, bool* callable) @local
{
    int ref = quickjs::load_export(rt.vm, source, path, behavior, callable);
    if (!ref)
    {
        fail(rt, quickjs::error(rt.vm));
        return 0;
    }
    return ref;
}

fn bool call_export(Runtime* rt, ScriptRef ref, ZString callback, Entity entity) @local
{
    return quickjs::call(rt.vm, (int)ref, callback, entity) || fail(rt, quickjs::error(rt.vm));
}

fn void release_export(Runtime* rt, ScriptRef ref) @local => quickjs::release(rt.vm, (int)ref);

fn void forget(Runtime* rt, Entity entity) @local => quickjs::forget(rt.vm, entity.id);
