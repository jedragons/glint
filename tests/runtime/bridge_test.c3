module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::modules::script::bridge;
import std::io;

struct Globals @local
{
    Handle* tint;
    Handle* shape;
    Handle* utility;
}

fn void? exercise_bridge(World* world, runtime::Modules* imported, ModuleBinding[] modules)
{
    bridge::Host host = { .world = world };
    if (!host.prepare(modules, imported))
    {
        io::eprintfn("prepare: %s", bridge::error(&host));
        return FAILED~;
    }
    defer host.registry.free();
    Globals globals;
    defer bridge::release(globals.tint);
    defer bridge::release(globals.shape);
    defer bridge::release(globals.utility);
    if (!bridge::publish(&host, &globals, &capture) || !globals.tint || !globals.shape || !globals.utility)
    {
        return FAILED~;
    }

    Value value, shape, target, attached, view, result;
    defer bridge::dispose(&host, &value);
    defer bridge::dispose(&host, &shape);
    defer bridge::dispose(&host, &target);
    defer bridge::dispose(&host, &attached);
    defer bridge::dispose(&host, &view);
    defer bridge::dispose(&host, &result);
    if (!bridge::call(&host, globals.utility, "answer", null, 0, &result) || result.number != 42 ||
        !bridge::get(globals.tint, "black", &value) ||
        !bridge::call(&host, globals.shape, "new", &value, 1, &shape) ||
        !bridge::call(&host, shape.handle, "tick", null, 0, &result) || result.number != 4 ||
        !bridge::call(&host, null, "spawn", null, 0, &target))
    {
        io::eprintfn("native calls: %s", bridge::error(&host));
        return FAILED~;
    }
    Value[2] args = { target, shape };
    Value number = { .kind = NUMBER, .number = 7 };
    bool dynamic;
    if (!bridge::call(&host, globals.shape, "set", &args[0], 2, &attached) ||
        !bridge::get(attached.handle, "tint", &view) || !bridge::set(view.handle, "x", &number, &dynamic) ||
        !bridge::get(view.handle, "x", &result) || result.number != 7)
    {
        io::eprintfn("attachment: %s", bridge::error(&host));
        return FAILED~;
    }
    bridge::dispose(&host, &attached);
    number.number = 1.5;
    if (bridge::set(view.handle, "x", &number, &dynamic) || !bridge::get(view.handle, "x", &result) ||
        result.number != 7 || !bridge::call(&host, globals.shape, "remove", &target, 1, &result) ||
        !bridge::call(&host, globals.shape, "set", &args[0], 2, &attached) ||
        bridge::get(view.handle, "x", &result) || bridge::error(&host) != "Shape component no longer exists" ||
        !bridge::call(&host, target.handle, "destroy", null, 0, &result) ||
        bridge::call(&host, attached.handle, "tick", null, 0, &result) ||
        bridge::get(target.handle, "name", &result))
    {
        io::eprintfn("lifetime: %s", bridge::error(&host));
        return FAILED~;
    }
}

fn bool capture(void* vm, ZString name, Handle* handle) @local
{
    Globals* globals = vm;
    if (name == "Tint")
    {
        globals.tint = handle;
    }
    else if (name == "Shape")
    {
        globals.shape = handle;
    }
    else if (name == "utility")
    {
        globals.utility = handle;
    }
    else
    {
        bridge::release(handle);
    }
    return true;
}
