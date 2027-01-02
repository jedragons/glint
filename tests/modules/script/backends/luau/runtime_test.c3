module glint::tests::luau_probes;
import glint::ecs, glint::modules::script, glint::tests::runtime_fixture;
import glint::tests::components, glint::tests::singletons, glint::tests::value_methods;
import luau, luau::raw;

fn Lua* state(Runtime* rt) @local => rt.vm;

fn void? empty_stack(Runtime* rt)
{
    runtime_fixture::check(state(rt).top() == 0, "restore Luau stack")!;
}

fn void collect(Runtime* rt)
{
    Lua* lua = state(rt);
    raw::lua_gc(lua, raw::LUA_GCCOLLECT, 0);
    raw::lua_gc(lua, raw::LUA_GCCOLLECT, 0);
}

fn void? enable_coroutines(Runtime* rt)
{
    state(rt).exec_raw(&open_coroutines, null)!;
}

fn int open_coroutines(Lua* lua) @local
{
    lua.load_std_libs({ COROUTINE });
    return 0;
}

fn void? caller_stack(Fixture* f)
{
    Lua* lua = state(f.rt);
    lua.pack(17);
    defer lua.set_top(0);
    String syntax = "invalid !";
    runtime_fixture::check(!script::run(f.alloc, f.rt, syntax.ptr, (usz)syntax.len, "invalid"), "reject syntax")!;
    check_stack(lua)!;
    String invalid = "return 123";
    runtime_fixture::check(script::load_module(f.alloc, f.rt, invalid.ptr, (usz)invalid.len, "invalid") == 0,
        "reject non-table module")!;
    check_stack(lua)!;
    char[128] buffer;
    script::take_error(f.rt, &buffer, buffer.len);
    check_stack(lua)!;

    String source = "return {setup = false, update = function(e) e.answer = 42 end}";
    int ref = script::load_module(f.alloc, f.rt, source.ptr, (usz)source.len, "test");
    runtime_fixture::check(ref != 0, "load module above caller stack")!;
    defer script::release_module(f.alloc, f.rt, ref);
    Entity entity = f.world.spawn();
    runtime_fixture::check(!script::call_module(f.rt, ref, "setup", entity), "reject non-function callback")!;
    check_stack(lua)!;
    script::take_error(f.rt, &buffer, buffer.len);
    runtime_fixture::check(script::call_module(f.rt, ref, "destroy", entity), "allow missing callback")!;
    runtime_fixture::check(script::call_module(f.rt, ref, "update", entity), "call valid callback")!;
    check_stack(lua)!;
    script::push_entity(lua, entity);
    lua.get_field(-1, "answer");
    runtime_fixture::check(raw::lua_tointeger(lua, -1) == 42, "read the callback result through another handle")!;
}

fn void? reflected_components(Fixture* f)
{
    Lua* lua = state(f.rt);
    bool ok = components::test_components(f.world, lua);
    runtime_fixture::check(ok, lua.error_message("reflected component API").str_view())!;
}

fn void? reflected_singletons(Fixture* f)
{
    Lua* lua = state(f.rt);
    bool ok = singletons::test_singletons(f.world, lua, &f.allocations);
    runtime_fixture::check(ok, lua.error_message("reflected singleton API").str_view())!;
}

fn void? reflected_value_methods(Fixture* f)
{
    Lua* lua = state(f.rt);
    bool ok = value_methods::test_value_methods(f.world, lua);
    runtime_fixture::check(ok, lua.error_message("reflected value methods and operators").str_view())!;
}

fn void? check_stack(Lua* lua) @local
{
    runtime_fixture::check(lua.top() == 1 && raw::lua_tointeger(lua, 1) == 17, "preserve caller stack")!;
}
