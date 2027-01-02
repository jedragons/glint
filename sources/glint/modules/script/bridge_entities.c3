module glint::modules::script::bridge;
import glint::core, glint::ecs, glint::modules::names, glint::meta, glint::platform::log;
import std::core::mem, std::core::mem::alloc;

enum Operation : int (ZString key)
{
    NONE { "" },
    GET { "get" },
    TRY_GET { "try_get" },
    SET { "set" },
    HAS { "has" },
    REMOVE { "remove" },
}

// A namespace identifies a descriptor in one host. Never infer a component
// from a script-visible name or from an instance of the same type.
struct ComponentType
{
    Host* host;
    TypeDesc* type;
    Component id;
}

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
    Operation op = entity_operation(key);
    if (op != NONE)
    {
        if (!args.len || args[0].kind != OBJECT || !args[0].handle || args[0].handle.host != host)
        {
            return host.fail("%s expects a component type", key);
        }
        return host.apply_component(op, args[0].handle.component_type(), self.entity, args[1..], out);
    }
    return host.fail("invalid entity call: %s", key);
}

fn bool Host.attach_script(&self, Entity target, ZString path)
{
    return (self.attach && self.attach(target, path, self.user)) || self.fail("cannot attach %s", path);
}

fn bool Value.is_name(&self) => self.kind == STRING && self.text && (usz)self.text.len() == self.length;

fn bool Host.find_component(&self, ZString key, Value[] args, Value* out) @private
{
    if (key != "find" || args.len != 1 || !args[0].is_name() || !args[0].length)
    {
        return self.fail("Component.find expects one non-empty component name");
    }
    // Resolve the ECS name, then require a namespace in this host's selection.
    ZString name = args[0].text;
    TypeDesc* type = self.world ? self.world.component_meta(self.world.find_component(name)) : null;
    if (!type || type.kind != COMPONENT || !self.registry.find(type))
    {
        return self.fail("no reflected component named '%s'", name);
    }
    return out.object(self.create(NAMESPACE, type));
}

fn ComponentType Handle.component_type(&self)
{
    if (self.role != NAMESPACE || !self.type || self.type.kind != COMPONENT || !self.host.world)
    {
        return {};
    }
    return { self.host, self.type, self.host.world.find_component(self.type.name) };
}

fn Operation component_operation(TypeDesc* type, ZString key) @private
{
    if (type.kind != COMPONENT || key == Operation.TRY_GET.key)
    {
        return NONE;
    }
    return entity_operation(key);
}

fn bool Handle.component(&self, Operation op, Value[] args, Value* out)
{
    Host* host = self.host;
    if (!args.len || args[0].kind != OBJECT || !args[0].handle ||
        args[0].handle.role != ENTITY || args[0].handle.host != host)
    {
        return host.fail("%s.%s expects a live entity", self.type.name, op.key);
    }
    return host.apply_component(op, self.component_type(), args[0].handle.entity, args[1..], out);
}

fn bool Host.apply_component(&self, Operation op, ComponentType component, Entity target, Value[] args, Value* out)
{
    TypeDesc* type = component.type;
    Component index = component.id;
    if (component.host != self || !type || type.kind != COMPONENT || !self.world ||
        self.world.component_meta(index) != type)
    {
        return self.fail("expected a registered reflected component type");
    }
    if (target.world != self.world || !target.alive())
    {
        return self.fail("%s.%s expects a live entity", type.name, op.key);
    }
    if (op != SET && args.len)
    {
        return self.fail("invalid arguments for %s.%s", type.name, op.key);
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
    if (op == SET && !self.replace(target, index, type, args))
    {
        return false;
    }
    ComponentRef ref = target.ref(index);
    if (!ref.instance)
    {
        if (op == TRY_GET)
        {
            out.kind = NIL;
            return true;
        }
        return self.fail("entity has no %s component", type.name);
    }
    Handle* handle = self.create(ATTACHED, type);
    if (!handle)
    {
        return false;
    }
    handle.ref = ref;
    if (!handle.resolve())
    {
        release(handle);
        return false;
    }
    return out.object(handle);
}

fn bool Value.is_instance(&self, TypeDesc* type)
{
    return self.kind == OBJECT && self.handle && self.handle.type == type && self.handle.role != NAMESPACE;
}

fn bool entity_method(ZString key) @local
{
    return key == "valid" || key == "destroy" || key == "attach_module" || entity_operation(key) != NONE;
}

fn Operation entity_operation(ZString key) @local
{
    foreach (op : Operation::values)
    {
        if (op.key == key)
        {
            return op;
        }
    }
    return NONE;
}

fn bool Host.replace(&self, Entity target, Component index, TypeDesc* type, Value[] args) @local
{
    Value constructed;
    defer dispose(self, &constructed);
    Value* value = args.ptr;
    if (args.len != 1 || !args[0].is_instance(type))
    {
        Method* constructor = type.constructor(args.len ? ConstructorKind.GENERAL : ConstructorKind.DEFAULT);
        if (!constructor)
        {
            return self.fail("no matching constructor for %s", type.name);
        }
        Handle receiver = self.borrow(NAMESPACE, type);
        if (!receiver.invoke(constructor, args, &constructed))
        {
            return false;
        }
        value = &constructed;
    }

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
