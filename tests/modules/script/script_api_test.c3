module glint::tests::script_api;
import glint::ecs, glint::modules::script, glint::tests::runtime_fixture, glint::tests::luau_probes;

fn int run(int argc, char** argv) @export("gtest_script_run")
{
    return runtime_fixture::run_cases({
        { "run a valid chunk", &valid_chunk, true },
        { "consume a syntax error", &invalid_chunk, true },
        { "recover after module errors", &module_errors, false },
        { "bound entity names and lifetime", &entity_names, false },
        { "module entity callbacks", &entity_callbacks, false },
        { "Luau caller stack", &luau_probes::caller_stack, false },
        { "reflected components", &luau_probes::reflected_components, false },
        { "reflected singletons", &luau_probes::reflected_singletons, false },
        { "reflected value methods", &luau_probes::reflected_value_methods, false },
    });
}

fn void? valid_chunk(Fixture* f) @local
{
    f.eval("answer = math.floor(42.9)")!;
    f.eval("assert(answer == 42)")!;
}

fn void? invalid_chunk(Fixture* f) @local
{
    String source = "invalid !";
    runtime_fixture::check(!script::run(f.alloc, f.rt, source.ptr, (usz)source.len, "invalid"),
        "reject invalid syntax")!;
    usz length = (usz)runtime_fixture::diagnostic(f.rt).len;
    runtime_fixture::check(length > 0, "syntax error is available")!;
    runtime_fixture::check((usz)runtime_fixture::diagnostic(f.rt).len == length, "reading preserves the error")!;
    char[512] buffer;
    script::take_error(f.rt, &buffer, buffer.len);
    runtime_fixture::check((usz)((ZString)&buffer).len() == length, "copy the syntax error")!;
    runtime_fixture::check(runtime_fixture::diagnostic(f.rt) == "", "take_error consumes the error")!;
    f.eval("assert(2 + 2 == 4)")!;
}

fn void? module_errors(Fixture* f) @local
{
    String invalid = "return 123";
    int ref = script::load_module(f.alloc, f.rt, invalid.ptr, (usz)invalid.len, "invalid");
    runtime_fixture::check(ref == 0, "reject non-table module")!;
    expect_error(f.rt, "must return a table")!;

    String source = `
        local n: number = 40
        n += 2
        return {setup = false, update = function(e) e.answer = n; updated = e end}
    `;
    ref = script::load_module(f.alloc, f.rt, source.ptr, (usz)source.len, "typed");
    runtime_fixture::check(ref != 0, "load typed Luau module")!;
    defer script::release_module(f.alloc, f.rt, ref);
    Entity entity = f.world.spawn();
    runtime_fixture::check(!script::call_module(f.rt, ref, "setup", entity), "reject non-function callback")!;
    expect_error(f.rt, "must be a function")!;
    runtime_fixture::check(script::call_module(f.rt, ref, "destroy", entity), "missing callback is optional")!;
    runtime_fixture::check(script::call_module(f.rt, ref, "update", entity), "reuse the same module")!;
    f.eval("assert(updated.answer == 42)")!;
}

fn void? expect_error(Runtime* rt, String reason) @local
{
    runtime_fixture::check(runtime_fixture::diagnostic(rt).contains(reason), reason)!;
    char[128] buffer;
    script::take_error(rt, &buffer, buffer.len);
    runtime_fixture::check(((ZString)&buffer).str_view().contains(reason), "copy the module diagnostic")!;
    runtime_fixture::check(runtime_fixture::diagnostic(rt) == "", "consume the module diagnostic")!;
}

fn void? entity_names(Fixture* f) @local
{
    f.eval(`
        assert(not pcall(ecs.spawn, nil) and not pcall(ecs.spawn, 'hero.luau'))
        local hero = ecs.spawn()
        assert(hero:valid())
        hero.name = 'hero'
        assert(Entity.find('hero').name == 'hero')
        assert(Entity.try_find('missing') == nil)
        hero:destroy()
        assert(not hero:valid())
        assert(Entity.try_find('hero') == nil)
    `, "spawn")!;
}

fn void? entity_callbacks(Fixture* f) @local
{
    Entity entity = f.world.spawn();
    runtime_fixture::check(entity.alive(), "spawn callback target")!;
    String source = `
        return {
            setup = function(entity)
                assert(type(entity) == 'userdata' and entity:valid())
                entity.value = 42
                alive = true
            end,
            update = function(entity) observed = entity.value end
        }
    `;
    int ref = script::load_module(f.alloc, f.rt, source.ptr, (usz)source.len, "behavior");
    runtime_fixture::check(ref != 0, "load behavior table")!;
    defer script::release_module(f.alloc, f.rt, ref);
    runtime_fixture::check(script::call_module(f.rt, ref, "setup", entity), "run setup callback")!;
    f.eval("assert(alive)")!;
    runtime_fixture::check(script::call_module(f.rt, ref, "update", entity), "run update callback")!;
    f.eval("assert(observed == 42)")!;
}
