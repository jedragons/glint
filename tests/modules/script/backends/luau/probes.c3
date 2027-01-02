module glint::tests::scripts;
import glint::ecs, glint::meta, glint::modules::script, luau, luau::raw;

struct Finalizer @local
{
    World* world;
    int* result;
}

struct EntityGlobal @local
{
    ZString name;
    Entity entity;
}

fn bool set_entity_global(script::Runtime* rt, ZString name, Entity entity)
{
    EntityGlobal value = { name, entity };
    return rt.language == LUAU && @ok(((Lua*)rt.vm).exec_raw(&publish_entity, &value));
}

fn int publish_entity(Lua* lua) @local
{
    EntityGlobal* value = lua.context();
    script::push_entity(lua, value.entity);
    lua.set_global(value.name);
    return 0;
}

fn bool install_finalizer(script::Runtime* rt, World* world, int* result) @export("gtest_luau_install_finalizer")
{
    Finalizer probe = { world, result };
    return @ok(((Lua*)rt.vm).exec_raw(&push_finalizer, &probe));
}

fn bool borrow_component(script::Runtime* rt, CallSlot source)
{
    return @ok(((Lua*)rt.vm).exec_raw(&push_borrowed, &source));
}

fn void collect(script::Runtime* rt)
{
    raw::lua_gc(rt.vm, raw::LUA_GCCOLLECT, 0);
}

fn int push_finalizer(Lua* lua) @local
{
    Finalizer* probe = raw::lua_newuserdatadtor(lua, Finalizer::size, &finalize);
    *probe = *(Finalizer*)lua.context();
    lua.set_global("finalizer");
    return 0;
}

fn void finalize(Lua* lua, void* data) @local
{
    // Luau destructors must not reenter the VM. Exercise the same native spawn path directly.
    Finalizer* probe = data;
    *probe.result = probe.world.spawn().id != (Id)0 ? 1 : -1;
}

fn int push_borrowed(Lua* lua) @local
{
    script::push_detached_component(lua, *(CallSlot*)lua.context());
    lua.set_global("borrowed");
    return 0;
}
