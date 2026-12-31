module glint::modules::script;
import glint::ecs, glint::runtime, glint::modules::script::bridge;
import glint::modules::script::quickjs, glint::modules::script::lua;
import luau;

// Each behavior manager owns one reference space for its entire lifetime.
// The Luau runtime also provides the existing module services and diagnostic stack.
struct Backend @private
{
    bridge::Host host;
    quickjs::Vm* js;
    lua::Vm* native;
}

fn bool start_backend(Behaviors* b, ModuleBinding[] modules, runtime::Modules* source, ZString path) @private
{
    String name = path ? path.str_view() : "";
    bool javascript = name.ends_with(".js") || name.ends_with(".mjs");
    if (!javascript && !name.ends_with(".lua"))
    {
        return install_modules(b.rt, modules, source);
    }
    if (b.scripts || b.backend.js || b.backend.native)
    {
        return fail(b.rt.lua, "cannot change an active behavior runtime");
    }

    Backend* backend = &b.backend;
    backend.host = { .world = b.world, .attach = &attach_script, .user = b };
    if (!backend.host.prepare(modules, source))
    {
        return fail(b.rt.lua, bridge::error(&backend.host));
    }
    if (javascript)
    {
        backend.js = quickjs::create(b.allocator, &backend.host);
        if (!backend.js) return fail(b.rt.lua, "cannot create QuickJS runtime");
        return quickjs::install(backend.js) || fail(b.rt.lua, quickjs::error(backend.js));
    }
    backend.native = lua::create(b.allocator, &backend.host);
    if (!backend.native) return fail(b.rt.lua, "cannot create Lua runtime");
    return lua::install(backend.native) || fail(b.rt.lua, lua::error(backend.native));
}

fn void Backend.close(&self)
{
    if (self.js) quickjs::destroy(self.js);
    if (self.native) lua::destroy(self.native);
    if (self.host.registry.modules) self.host.registry.free();
    *self = {};
}

fn bool Backend.load(&self, Lua* state, String source, ZString path, Exports* exports)
{
    if (self.js)
    {
        exports.reference = quickjs::load(self.js, source, path);
        if (!exports.reference) return fail(state, quickjs::error(self.js));
    }
    else
    {
        exports.reference = lua::load(self.native, source, path);
        if (!exports.reference) return fail(state, lua::error(self.native));
    }
    exports.table = true;
    return true;
}

fn bool Backend.call(&self, Runtime* rt, int ref, ZString callback, Entity entity)
{
    if (self.js)
    {
        return quickjs::call(self.js, ref, callback, entity) || fail(rt.lua, quickjs::error(self.js));
    }
    if (self.native)
    {
        return lua::call(self.native, ref, callback, entity) || fail(rt.lua, lua::error(self.native));
    }
    return call_module(rt, ref, callback, entity);
}

fn void Backend.release(&self, Lua* state, int ref)
{
    if (self.js)
    {
        quickjs::release(self.js, ref);
    }
    else if (self.native)
    {
        lua::release(self.native, ref);
    }
    else
    {
        state.remove_registry_value(ref);
    }
}

fn void Backend.forget(&self, Id id)
{
    if (self.js) quickjs::forget(self.js, id);
    if (self.native) lua::forget(self.native, id);
}

fn bool attach_script(Entity entity, ZString path, void* user) @local
{
    Behaviors* b = user;
    int top = b.rt.lua.top();
    defer b.rt.lua.set_top(top);
    return behavior_attach(b, entity, path);
}
