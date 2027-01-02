module glint::modules::script;
import glint::core, glint::ecs, glint::meta, glint::modules::script::bridge, glint::runtime, libc;

alias DestroyCallback = fn bool(Entity entity, void* user);

struct Runtime
{
    Allocator* allocator;
    Language language;
    Backend backend;
    void* vm;
    bridge::Host host;
    Behaviors* behaviors;
    DestroyCallback destroy_callback;
    void* destroy_user;
    DestroyFrame* destroying;
    char[2048] diagnostic;
}

struct DestroyFrame @private
{
    Entity entity;
    DestroyFrame* previous;
}

<* A runtime owns exactly one VM. Its allocator and bound world must outlive it. *>
fn Runtime* new_runtime(Allocator* allocator, Language language = LUAU) @export("gscript_new_language")
{
    if (!allocator)
    {
        return null;
    }
    Runtime* rt = core::calloc(allocator, 1, Runtime::size);
    if (!rt)
    {
        return null;
    }
    rt.allocator = allocator;
    rt.language = language;
    rt.backend = backend_for(language);
    rt.host = { .allocator = allocator, .loader = rt, .import_script = &import_script, .destroy_entity = &destroy_entity };
    if (!rt.backend.open(rt))
    {
        destroy_runtime(allocator, rt);
        return null;
    }
    return rt;
}

fn Runtime* default_runtime(Allocator* allocator) @export("gscript_new") => new_runtime(allocator);

<* Release the behavior manager first. VM finalizers may still need the registry. *>
fn void destroy_runtime(Allocator* allocator, Runtime* rt) @export("gscript_destroy")
{
    if (!rt)
    {
        return;
    }
    if (rt.vm)
    {
        rt.backend.close(rt);
    }
    if (rt.host.registry.allocator)
    {
        rt.host.registry.free();
    }
    core::free(allocator, rt);
}

fn bool bind_world(Runtime* rt, World* world) @export("gscript_bindings_bind_world")
{
    if (!rt || !world)
    {
        return false;
    }
    if (rt.host.world && rt.host.world != world)
    {
        return fail(rt, "script runtime is already bound to another world");
    }
    rt.host.world = world;
    if (rt.host.registry.find(meta::describe(Entity)))
    {
        return true;
    }
    // Host.prepare includes ECS declarations for standalone runtimes.
    if (!install_modules(rt, null))
    {
        // A failed publication must be retried even if preparation succeeded.
        if (rt.host.registry.allocator)
        {
            rt.host.registry.free();
        }
        return false;
    }
    return true;
}

fn bool install_modules(Runtime* rt, runtime::Modules* imported, Module[] modules = {})
{
    if (!rt)
    {
        return false;
    }
    if (!rt.host.prepare(imported, modules))
    {
        return fail(rt, bridge::error(&rt.host));
    }
    return rt.backend.install(rt);
}

fn bool run(Allocator* allocator, Runtime* rt, char* source, usz length, ZString name) @export("gscript_run")
{
    if (!rt || !source || length > (usz)sz::max)
    {
        return fail(rt, "invalid script source");
    }
    return rt.backend.run(rt, (String)source[:(sz)length], name ? name : "script");
}

fn ScriptRef load_module(
    Allocator* allocator, Runtime* rt, char* source, usz length, ZString name
) @export("gscript_load_module")
{
    if (!rt || !source || length > (usz)sz::max)
    {
        fail(rt, "invalid module source");
        return 0;
    }
    bool callable;
    return rt.backend.load(rt, (String)source[:(sz)length], name ? name : "script", true, &callable);
}

fn bool call_module(Runtime* rt, ScriptRef ref, ZString callback, Entity entity) @export("gscript_call_module")
{
    if (!rt || ref <= 0 || !callback || (rt.host.world && rt.host.world != entity.world) || !entity.alive())
    {
        return fail(rt, "invalid script callback or entity");
    }
    return rt.backend.call(rt, ref, callback, entity);
}

fn void release_module(Allocator* allocator, Runtime* rt, ScriptRef ref) @export("gscript_release_module")
{
    if (rt && ref > 0)
    {
        rt.backend.release(rt, ref);
    }
}

fn void forget_entity(Runtime* rt, Entity entity) @export("gscript_bindings_forget_entity")
{
    if (rt && entity.world && rt.host.world == entity.world)
    {
        rt.backend.forget(rt, entity);
    }
}

fn void set_entity_destroy(Runtime* rt, DestroyCallback callback, void* user) @export("gscript_set_entity_destroy")
{
    if (rt)
    {
        rt.destroy_callback = callback;
        rt.destroy_user = user;
    }
}

fn ZString error(Runtime* rt) @export("gscript_error") => rt ? (ZString)&rt.diagnostic[0] : "invalid script runtime";

fn bool fail(Runtime* rt, ZString message) @export("gscript_fail")
{
    if (rt && (void*)message != (void*)error(rt))
    {
        libc::snprintf(&rt.diagnostic[0], rt.diagnostic.len, "%s", message ? message : (ZString)"script error");
    }
    return false;
}

fn void take_error(Runtime* rt, char* buffer, usz size) @export("gscript_take_error")
{
    if (buffer && size)
    {
        libc::snprintf(buffer, size, "%s", error(rt));
    }
    if (rt)
    {
        rt.diagnostic[0] = 0;
    }
}

// Keep the guard across reentrant script calls. The manager's observer
// forgets fields after detach; standalone hosts have no such observer.
fn bool destroy_entity(void* loader, Entity entity, Method* method) @local
{
    Runtime* rt = loader;
    for (DestroyFrame* it = rt.destroying; it; it = it.previous)
    {
        if (it.entity.world == entity.world && it.entity.id == entity.id)
        {
            return true;
        }
    }
    DestroyFrame frame = { entity, rt.destroying };
    rt.destroying = &frame;
    defer rt.destroying = frame.previous;
    if (rt.destroy_callback)
    {
        rt.diagnostic[0] = 0;
        if (!rt.destroy_callback(entity, rt.destroy_user))
        {
            return rt.host.fail("%s", rt.diagnostic[0] ? error(rt) : (ZString)"entity destroy callback failed");
        }
    }
    CallSlot receiver = { meta::describe(Entity), &entity, Entity::size, null };
    if (entity.alive() && method.invoke(receiver, null, 0, null) != OK)
    {
        return rt.host.fail("could not destroy entity");
    }
    if (!rt.behaviors && !entity.alive())
    {
        forget_entity(rt, entity);
    }
    return true;
}
