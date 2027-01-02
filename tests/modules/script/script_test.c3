module glint::tests::script_lifecycle;
import glint::ecs, glint::modules::names, glint::modules::script, glint::tests::runtime_fixture;

struct Destroy @local
{
    Runtime* rt;
    int calls;
    ZString veto;
    bool recurse;
}

fn int run(int argc, char** argv) @export("gtest_script_lifecycle_run")
{
    return runtime_fixture::run_cases({
        { "entity handles share fields", &shared_fields, false },
        { "a veto leaves the entity alive", &veto, false },
        { "destruction can be retried after a callback error", &retry, false },
        { "recursive destruction invalidates every handle", &recursive, false },
        { "entity slots do not retain destroyed fields", &reuse, false },
        { "delayed cleanup preserves a reused entity slot", &delayed_cleanup, false },
        { "native destruction invalidates a script handle", &native_destroy, false },
    });
}

fn Entity? spawn(Fixture* f) @local
{
    f.eval("e = ecs.spawn(); e.name = 'target'; assert(e:valid())")!;
    Entity entity = names::find(f.world, "target");
    runtime_fixture::check(entity.alive(), "find the bound entity")!;
    return entity;
}

fn void? shared_fields(Fixture* f) @local
{
    spawn(f)!;
    f.eval("e.number = 42; e.data = {4, 5}; assert(e:valid())")!;
    f.eval(`
        local other = Entity.find('target')
        assert(other.number == 42)
        assert(other.data[2] == 5)
    `)!;
}

fn void? veto(Fixture* f) @local
{
    Entity entity = spawn(f)!;
    Destroy callback = { .rt = f.rt, .veto = "destroy rejected" };
    script::set_entity_destroy(f.rt, &on_destroy, &callback);
    defer script::set_entity_destroy(f.rt, null, null);
    f.eval(`
        local destroyed, err = pcall(function() e:destroy() end)
        assert(not destroyed and string.match(err, 'destroy rejected$'), tostring(err))
        assert(e:valid())
    `)!;
    runtime_fixture::check(callback.calls == 1, "destroy callback runs once")!;
    runtime_fixture::check(entity.alive(), "veto leaves the native entity alive")!;
}

fn void? retry(Fixture* f) @local
{
    spawn(f)!;
    Destroy callback = { .rt = f.rt, .veto = "native error" };
    script::set_entity_destroy(f.rt, &on_destroy, &callback);
    defer script::set_entity_destroy(f.rt, null, null);
    f.eval(`
        local ok, err = pcall(function() e:destroy() end)
        assert(not ok and string.match(err, 'native error$') and e:valid(), tostring(err))
    `)!;
    callback.veto = null;
    f.eval("e:destroy(); assert(not e:valid())")!;
    runtime_fixture::check(callback.calls == 2, "the recursion guard was restored")!;
}

fn void? recursive(Fixture* f) @local
{
    Entity entity = spawn(f)!;
    Destroy callback = { .rt = f.rt, .recurse = true };
    script::set_entity_destroy(f.rt, &on_destroy, &callback);
    defer script::set_entity_destroy(f.rt, null, null);
    f.eval(`
        local other = Entity.find('target')
        e:destroy()
        assert(not e:valid() and not other:valid())
        assert(not pcall(function() return e.number end))
        assert(not pcall(function() e.number = 5 end))
    `)!;
    runtime_fixture::check(callback.calls == 1, "destroy callback runs once")!;
    runtime_fixture::check(!entity.alive(), "native entity destroyed")!;
}

fn void? reuse(Fixture* f) @local
{
    Entity old = spawn(f)!;
    f.eval("e.number = 42; e:destroy()")!;
    Entity replacement = spawn(f)!;
    runtime_fixture::check((uint)replacement.id == (uint)old.id && replacement.id != old.id, "reuse entity slot")!;
    f.eval("assert(e.number == nil)")!;
}

fn void? delayed_cleanup(Fixture* f) @local
{
    Entity old = spawn(f)!;
    f.eval("e.number = 42")!;
    old.destroy();
    Entity replacement = spawn(f)!;
    runtime_fixture::check((uint)replacement.id == (uint)old.id && replacement.id != old.id, "reuse entity slot")!;
    f.eval("assert(e.number == nil); e.number = 7")!;
    script::forget_entity(f.rt, old);
    f.eval("assert(e.number == 7)")!;
}

fn void? native_destroy(Fixture* f) @local
{
    Entity entity = spawn(f)!;
    entity.destroy();
    script::forget_entity(f.rt, entity);
    f.eval("assert(not e:valid()); assert(not pcall(function() return e.number end))")!;
}

fn bool on_destroy(Entity entity, void* user) @local
{
    Destroy* callback = user;
    callback.calls += 1;
    if (callback.veto != null)
    {
        return script::fail(callback.rt, callback.veto);
    }
    if (callback.recurse)
    {
        String source = "e:destroy(); assert(e:valid())";
        return script::run(entity.world.mem(), callback.rt, source.ptr, (usz)source.len, "reentrant destroy");
    }
    return true;
}
