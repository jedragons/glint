module glint::modules::script::bridge;
import glint::core, glint::ecs, glint::modules::names, glint::meta, glint::platform::log;
import std::core::mem, std::core::mem::alloc;

fn Handle* entity(Host* host, Entity target) @export("gbridge_entity")
{
    if (target.world != host.world || !target.alive())
    {
        host.fail("invalid entity");
        return null;
    }
    Handle* result = host.create(ENTITY);
    if (result)
    {
        result.entity = target;
    }
    return result;
}

fn Id id(Handle* handle) @export("gbridge_id") => handle.role == ENTITY ? handle.entity.id : 0;

fn bool Host.global(&self, ZString key, Value[] args, Value* out)
{
    if (key == "spawn")
    {
        if (args.len > 1 || (args.len && args[0].kind != NIL && !args[0].is_name()))
        {
            return self.fail("spawn expects an optional script path");
        }
        Entity target = self.world.spawn();
        if (!target.id)
        {
            return self.fail("cannot spawn entity");
        }
        if (args.len && args[0].kind == STRING && !self.attach_script(target, args[0].text))
        {
            target.destroy();
            return false;
        }
        if (!out.object(entity(self, target)))
        {
            target.destroy();
            return false;
        }
        return true;
    }
    if (args.len == 1 && args[0].kind == STRING)
    {
        ZString[] keys = { "log_trace", "log_debug", "log_info", "log_warn", "log_error", "log_fatal" };
        log::Level[] levels = { TRACE, DEBUG, INFO, WARN, ERROR, ERROR };
        foreach (i, name : keys)
        {
            if (key == name)
            {
                log::log(levels[i], "%s", args[0].text);
                return key != "log_fatal" || self.fail("%s", args[0].text);
            }
        }
    }
    return self.fail("invalid global call: %s", key);
}

fn bool Handle.get_entity(&self, ZString key, Value* out)
{
    if (self.role == ENTITIES)
    {
        out.kind = STATIC;
        return key == "find" || key == "try_find" || self.host.fail("unknown Entity member %s", key);
    }
    if (key != "valid" && !self.entity.alive())
    {
        return self.host.fail("invalid entity");
    }
    if (key == "name")
    {
        ZString name = names::get(self.entity);
        out.kind = NIL;
        return !name || self.host.string_result(name.str_view(), out);
    }
    out.kind = entity_method(key) ? Tag.METHOD : Tag.DYNAMIC;
    return true;
}

fn bool Handle.set_entity(&self, ZString key, Value* value, bool* dynamic)
{
    if (!self.entity.alive() || entity_method(key))
    {
        return self.host.fail("invalid entity or read-only member %s", key);
    }
    if (key != "name")
    {
        *dynamic = true;
        return true;
    }
    if (value.kind != NIL && !value.is_name())
    {
        return self.host.fail("expected an entity name");
    }
    return names::set(self.entity, value.kind == NIL ? null : value.text) || self.host.fail("cannot set entity name");
}

fn bool Handle.call_entity(&self, ZString key, Value[] args, Value* out)
{
    Host* host = self.host;
    if (self.role == ENTITIES)
    {
        if ((key != "find" && key != "try_find") || args.len != 1 || !args[0].is_name())
        {
            return host.fail("expected one entity name");
        }
        Entity found = names::find(host.world, args[0].text);
        if (!found.id)
        {
            out.kind = NIL;
            return key == "try_find" || host.fail("entity '%s' does not exist", args[0].text);
        }
        return out.object(entity(host, found));
    }
    if (key == "valid" && !args.len)
    {
        *out = { .kind = BOOL, .number = self.entity.alive() ? 1.0 : 0.0 };
        return true;
    }
    if (!self.entity.alive())
    {
        return host.fail("invalid entity");
    }
    if (key == "destroy" && !args.len)
    {
        self.entity.destroy();
        return true;
    }
    if (key == "attach_module" && args.len == 1 && args[0].is_name())
    {
        return host.attach_script(self.entity, args[0].text);
    }
    return host.fail("invalid entity call: %s", key);
}

fn bool Host.attach_script(&self, Entity target, ZString path)
{
    return (self.attach && self.attach(target, path, self.user)) || self.fail("cannot attach %s", path);
}

fn bool entity_method(ZString key) @local => key == "valid" || key == "destroy" || key == "attach_module";

fn bool Value.is_name(&self) => self.kind == STRING && self.text && (usz)self.text.len() == self.length;

enum Operation : int (ZString key)
{
    NONE { "" },
    GET { "get" },
    SET { "set" },
    HAS { "has" },
    REMOVE { "remove" },
}

fn Operation component_operation(TypeDesc* type, ZString key) @private
{
    if (type.kind != COMPONENT) return NONE;
    foreach (op : Operation::values)
    {
        if (op.key == key) return op;
    }
    return NONE;
}

fn bool Handle.component(&self, Operation op, Value[] args, Value* out)
{
    Host* host = self.host;
    TypeDesc* type = self.type;
    if (args.len != (op == SET ? 2 : 1) || args[0].kind != OBJECT || !args[0].handle ||
        args[0].handle.role != ENTITY || args[0].handle.host != host)
    {
        return host.fail("%s.%s expects a live entity%s", type.name, op.key, op == SET ? " and a component" : "");
    }
    Component index = host.world.find_component(type.name);
    return host.apply_component(op, type, index, args[0].handle.entity, op == SET ? &args[1] : null, out);
}

fn bool Host.apply_component(&self, Operation op, TypeDesc* type, Component index, Entity target, Value* value, Value* out)
{
    if (target.world != self.world || !target.alive())
    {
        return self.fail("%s.%s expects a live entity", type.name, op.key);
    }
    if (op == HAS)
    {
        *out = { .kind = BOOL, .number = target.get(index) ? 1.0 : 0.0 };
        return true;
    }
    if (op == REMOVE)
    {
        target.remove(index);
        return true;
    }
    if (op == SET && !self.replace(target, index, type, value))
    {
        return false;
    }
    Handle* handle = self.create(ATTACHED, type);
    if (!handle)
    {
        return false;
    }
    handle.ref = target.ref(index);
    if (!handle.ref.instance || !handle.resolve())
    {
        if (!handle.ref.instance)
        {
            self.fail("entity has no %s component", type.name);
        }
        release(handle);
        return false;
    }
    return out.object(handle);
}

fn bool Host.replace(&self, Entity target, Component index, TypeDesc* type, Value* value)
{
    // Take a copy before growing the pool or destroying the old value, even
    // for self-assignment. A failed replacement leaves ownership here.
    Allocator allocator = *self.world.mem();
    void* data = alloc::calloc_aligned(allocator, (sz)type.size, (sz)type.alignment) ?? null;
    if (!data)
    {
        return self.fail("cannot allocate component copy");
    }
    defer alloc::free_aligned(allocator, data);
    if (!self.decode(value, type, data))
    {
        return false;
    }
    if (type.retain)
    {
        type.retain(data);
    }
    if (target.set(index, data))
    {
        return true;
    }
    if (type.destroy)
    {
        type.destroy(data);
    }
    return self.fail("cannot set %s component", type.name);
}
