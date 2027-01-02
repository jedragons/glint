module glint::tests::declarations;
import glint::ecs, glint::meta, glint::runtime, glint::modules::script::bridge;
import std::io;

struct Globals @local
{
    Handle* ecs;
    Handle* tint;
    Handle* shape;
    Handle* utility;
}

fn void? exercise_bridge(World* world, runtime::Modules* imported)
{
    bridge::Host host = { .world = world };
    if (!host.prepare(imported))
    {
        io::eprintfn("prepare: %s", bridge::error(&host));
        return FAILED~;
    }
    defer host.registry.free();
    exercise_handle(&host)!;
    Globals globals;
    defer bridge::release(globals.ecs);
    defer bridge::release(globals.tint);
    defer bridge::release(globals.shape);
    defer bridge::release(globals.utility);
    if (!bridge::publish(&host, &globals, &capture) || !globals.ecs || !globals.tint ||
        !globals.shape || !globals.utility)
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
    Value message = { .kind = STRING, .text = "test", .length = 4 };
    if (bridge::call(&host, null, "log_info", &message, 1, &result) ||
        bridge::error(&host) != "invalid receiver")
    {
        return FAILED~;
    }
    if (!bridge::call(&host, globals.utility, "answer", null, 0, &result) || result.number != 42 ||
        !bridge::get(globals.tint, "black", &value) ||
        !bridge::call(&host, globals.shape, "new", &value, 1, &shape) ||
        !bridge::call(&host, shape.handle, "tick", null, 0, &result) || result.number != 4 ||
        !bridge::call(&host, globals.ecs, "spawn", null, 0, &target))
    {
        io::eprintfn("native calls: %s", bridge::error(&host));
        return FAILED~;
    }
    Value[2] args = { target, shape };
    Value number = { .kind = NUMBER, .number = 7 };
    bool dynamic;
    // Sharing the same world and descriptor must not make namespaces or
    // instances transferable between script hosts.
    bridge::Host other = { .world = world };
    Handle foreign_type = other.borrow(NAMESPACE, globals.shape.type);
    Value foreign = { .kind = OBJECT, .handle = &foreign_type };
    Handle* foreign_entity = bridge::entity(&other, *(Entity*)target.handle.storage());
    if (!foreign_entity) return FAILED~;
    defer bridge::release(foreign_entity);
    Value other_target = { .kind = OBJECT, .handle = foreign_entity };
    Value[2] foreign_args = { foreign, shape };
    if (bridge::call(&host, target.handle, "try_get", &foreign, 1, &result) ||
        bridge::call(&host, target.handle, "has", &foreign, 1, &result) ||
        bridge::call(&host, target.handle, "set", &foreign_args[0], 2, &result) ||
        bridge::call(&host, globals.shape, "has", &other_target, 1, &result) ||
        bridge::call(&other, foreign_entity, "set", &foreign_args[0], 2, &result))
    {
        io::eprintfn("unexpected cross-host component access");
        return FAILED~;
    }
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

fn void? exercise_handle(bridge::Host* host) @local
{
    TypeDesc* type = meta::describe(Ticket);
    if (type.kind != HANDLE || type.fields.len || type.retain || type.destroy || !type.alive)
    {
        io::eprintfn("expected an opaque non-owning ticket");
        return FAILED~;
    }

    Owner owner = { .alive = true };
    Ticket source = { host.world, &owner, 7 };
    Ticket decoded;
    Value token, result;
    defer bridge::dispose(host, &token);
    defer bridge::dispose(host, &result);
    if (!host.encode(type, &source, &token))
    {
        return FAILED~;
    }
    source.serial = 9;
    bridge::Host other = { .world = host.world };
    if (!host.decode(&token, type, &decoded) || decoded.serial != 7 ||
        other.decode(&token, type, &decoded) || bridge::call(&other, token.handle, "valid", null, 0, &result))
    {
        io::eprintfn("ticket must be copied and scoped to the issuing host");
        return FAILED~;
    }

    World* foreign = ecs::new_world(host.world.mem());
    if (!foreign)
    {
        return FAILED~;
    }
    defer foreign.free();
    source.world = foreign;
    // The validator must not touch the owner until the world check succeeds.
    source.owner = null;
    if (host.encode(type, &source, &result))
    {
        io::eprintfn("accepted a ticket issued for a different world");
        return FAILED~;
    }
    World* original = host.world;
    host.world = foreign;
    bool rejected = !host.decode(&token, type, &decoded) &&
        bridge::call(host, token.handle, "valid", null, 0, &result) && result.kind == BOOL && result.number == 0 &&
        !bridge::call(host, token.handle, "number", null, 0, &result);
    host.world = original;
    if (!rejected)
    {
        io::eprintfn("ticket survived a change of world");
        return FAILED~;
    }

    Value copy;
    defer bridge::dispose(host, &copy);
    if (!host.encode(type, &decoded, &copy) || bridge::call(host, copy.handle, "cancel", null, 0, &result) ||
        host.decode(&copy, type, &decoded) || !host.decode(&token, type, &decoded))
    {
        io::eprintfn("expected an invalid fluent result to fail without expiring the original");
        return FAILED~;
    }
    owner.alive = false;
    if (host.decode(&token, type, &decoded) || !bridge::call(host, token.handle, "valid", null, 0, &result) ||
        result.kind != BOOL || result.number != 0 || bridge::call(host, token.handle, "number", null, 0, &result))
    {
        io::eprintfn("stale ticket should support only valid()");
        return FAILED~;
    }
}

fn bool capture(void* vm, ZString name, Handle* handle) @local
{
    Globals* globals = vm;
    if (name == "ecs")
    {
        globals.ecs = handle;
    }
    else if (name == "Tint")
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
