module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::modules::script::bridge, glint::modules::script::lua;
import std::io;

// Run exactly the same scripts as Luau against the same declarations.
fn void? exercise_lua(World* world, runtime::Modules* imported, ModuleBinding[] modules, Owner* owner,
    String initial, String rebound)
{
    int replacement = 9;
    bridge::Host host = { .world = world };
    if (!host.prepare(modules, imported)) return FAILED~;
    defer host.registry.free();
    Vm* vm = lua::create(world.mem(), &host);
    if (!vm) return FAILED~;
    defer lua::destroy(vm);
    defer owner.alive = true;
    if (!lua::install(vm) || !lua::run(vm, initial, "=fixture") || owner.references != 2)
    {
        io::eprintfn("Lua fixture: %s (%d references)", lua::error(vm), owner.references);
        return FAILED~;
    }
    owner.alive = false;
    ModuleBinding[2] next = { modules[0], modules[1] };
    next[0].descriptor.user = &replacement;
    next[1].descriptor.user = owner;
    if (!host.prepare(next[..]) || !lua::install(vm) || !lua::run(vm, rebound, "=rebound"))
    {
        io::eprintfn("Lua rebind: %s", lua::error(vm));
        return FAILED~;
    }
}
