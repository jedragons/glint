module glint::modules::script::bridge;
import glint::core, glint::ecs, glint::meta, glint::platform::log;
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
    Handle* result = host.create(OWNED, meta::describe(Entity));
    if (result)
    {
        *(Entity*)result.storage() = target;
    }
    return result;
}

fn bool Handle.is_entity(&self) => self.role == OWNED && self.type == meta::describe(Entity);

fn Id id(Handle* handle) @export("gbridge_id") => handle.is_entity() ? ((Entity*)handle.storage()).id : 0;

fn bool Host.global(&self, ZString key, Value[] args, Value* out)
{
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

fn bool Handle.entity_component(&self, Operation op, Value[] args, Value* out) @private
{
    Host* host = self.host;
    Entity* target = self.resolve();
    if (!target) return false;
    if (!args.len || args[0].kind != OBJECT || !args[0].handle || args[0].handle.host != host)
    {
        return host.fail("%s expects a component type", op.key);
    }
    return host.apply_component(op, args[0].handle.component_type(), *target, args[1..], out);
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
        !args[0].handle.is_entity() || args[0].handle.host != host)
    {
        return host.fail("%s.%s expects a live entity", self.type.name, op.key);
    }
    return host.apply_component(op, self.component_type(), *(Entity*)args[0].handle.storage(), args[1..], out);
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

fn Operation entity_operation(ZString key)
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
