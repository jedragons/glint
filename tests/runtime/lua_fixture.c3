module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::modules::script, glint::tests::scripts;
import std::io;

// Run exactly the same scripts as Luau against the same declarations.
fn void? exercise_lua(World* world, runtime::Modules* imported, Module[] modules, Owner* owner,
    String initial, String rebound)
{
    int replacement = 9;
    script::Runtime* rt = script::new_runtime(world.mem(), script::Language.LUA);
    if (!rt)
    {
        return FAILED~;
    }
    defer script::destroy_runtime(world.mem(), rt);
    defer owner.alive = true;
    if (!script::bind_world(rt, world) || !script::install_modules(rt, imported) ||
        !scripts::run_chunk(rt, initial, "=fixture") || owner.references != 2 ||
        !scripts::run_chunk(rt, `assert(not pcall(Component.find, "other.Transform"))
            assert(not pcall(Component.find, "glint.time.Timer", 1))`, "=component lookup"))
    {
        io::eprintfn("Lua fixture: %s (%d references)", script::error(rt), owner.references);
        return FAILED~;
    }
    owner.alive = false;
    Module[2] next = { modules[0], modules[1] };
    next[0].user = &replacement;
    next[1].user = owner;
    if (!script::install_modules(rt, null, next[..]) || !scripts::run_chunk(rt, rebound, "=rebound"))
    {
        io::eprintfn("Lua rebind: %s", script::error(rt));
        return FAILED~;
    }
    if (!world.remove_context(world.find_context("fixture.mixer")) ||
        !scripts::run_chunk(rt, STALE_DIAL, "=stale dial"))
    {
        io::eprintfn("Lua stale object: %s", script::error(rt));
        return FAILED~;
    }
}
