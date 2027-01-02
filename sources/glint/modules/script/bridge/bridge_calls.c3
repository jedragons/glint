module glint::modules::script::bridge;
import glint::core, glint::ecs, glint::meta;
import std::core::mem, std::core::mem::alloc;

// Adapters that immediately copy a small value into the VM can supply
// aligned result storage. Resources and components always need real handles.
struct ValueBuffer
{
    ulong[4] data;
}

fn bool ValueBuffer.accepts(&self, TypeDesc* type)
{
    return type && type.kind == VALUE && type.size <= ValueBuffer::size && type.alignment <= ValueBuffer::alignment;
}

<*
 No VM callbacks during conversion. Release scratch storage before the adapter raises an exception.
 A supplied buffer receives the value directly unless the call returns NIL.
 @require method != null
 @require !buffer || buffer.accepts(method.result)
*>
fn bool Handle.invoke(&self, Method* method, Value[] inputs, Value* out, ValueBuffer* buffer = null)
{
    Host* host = self.host;
    sz count = method.parameters.len;
    sz hidden = count && method.parameters[0].type.kind == CONTEXT ? 1 : 0;
    sz required = count;
    while (required > hidden && method.parameters[required - 1].optional)
    {
        required--;
    }
    if (inputs.len > count - hidden || (!method.zero_defaults && inputs.len < required - hidden))
    {
        if (method.zero_defaults)
        {
            return host.fail("%s.%s expects at most %d arguments", self.type.name, method.name, count - hidden);
        }
        if (required != count)
        {
            return host.fail("%s.%s expects %d to %d arguments", self.type.name, method.name, required - hidden, count - hidden);
        }
        return host.fail("%s.%s expects %d arguments", self.type.name, method.name, count - hidden);
    }

    if (self.is_validity_probe(method.name))
    {
        *out = { .kind = BOOL, .number = self.alive(self.storage()) ? 1.0 : 0.0 };
        return true;
    }
    if (method.result && method.result.kind == OBJECT && !method.returns_self)
    {
        if (self.role != SINGLETON || method.kind != GETTER || count != 0)
        {
            return host.fail("invalid object getter %s.%s", self.type.name, method.name);
        }
        Handle* child = host.create(SUBOBJECT, method.result);
        if (!child)
        {
            return false;
        }
        child.owner = self.type;
        child.getter = method;
        if (!child.resolve())
        {
            release(child);
            return false;
        }
        return out.object(child);
    }

    // Keep common calls on the stack. Larger values and argument lists use
    // the world's allocator and are released on every return path.
    Allocator* allocator = host.mem();
    CallSlot[4] slots;
    ulong[2][4] bytes;
    CallSlot* args = count <= slots.len ? &slots[0] : core::calloc(allocator, (usz)count, CallSlot::size);
    if (!args)
    {
        return host.fail("cannot allocate argument list");
    }
    defer
    {
        for (sz i = 0; i < count; i++)
        {
            if (args[i].data && (i >= bytes.len || args[i].data != &bytes[i]))
            {
                alloc::free_aligned(*allocator, args[i].data);
            }
        }
        if (args != &slots[0])
        {
            core::free(allocator, args);
        }
    }
    foreach (i, param : method.parameters)
    {
        TypeDesc* type = param.type;
        Value* input = i >= hidden && i - hidden < inputs.len ? &inputs[i - hidden] : null;
        bool omitted = !input || input.kind == NIL;
        args[i] = { .type = type, .size = type.size };
        if (param.optional && omitted)
        {
            continue;
        }
        ulong[2]* local = null;
        if (i < bytes.len) local = &bytes[i];
        void* data = scratch(allocator, type, local);
        if (!data)
        {
            return host.fail("cannot allocate argument");
        }
        args[i].data = data;
        if (i < hidden)
        {
            *(CallContext*)data = { host.world, self.user };
        }
        else if (!(method.zero_defaults && omitted) && !host.decode(input, type, data))
        {
            return false;
        }
    }

    CallSlot result;
    ulong[2] local;
    if (method.result && !method.returns_self)
    {
        TypeDesc* type = method.result;
        result = { type, buffer ? (void*)buffer : scratch(allocator, type, &local), type.size, null };
        if (!result.data)
        {
            return host.fail("cannot allocate result");
        }
    }
    defer
    {
        if (!buffer && result.data && result.data != &local)
        {
            alloc::free_aligned(*allocator, result.data);
        }
    }
    CallSlot receiver;
    if (method.kind != STATIC)
    {
        void* data = self.resolve();
        if (!data)
        {
            return false;
        }
        receiver = { self.type, data, self.type.size, null };
        if (host.destroy_entity && self.is_entity() && method.name == "destroy")
        {
            return host.destroy_entity(host.loader, *(Entity*)data, method);
        }
    }
    CallStatus status = method.invoke(receiver, args, (usz)count, result.data || method.fallible ? &result : null);
    if (status == ABSENT)
    {
        out.kind = NIL;
        return true;
    }
    if (status != OK)
    {
        return host.fail("native method %s.%s failed: %s", self.type.name, method.name,
            result.fault_name ? result.fault_name : (ZString)"invalid native call");
    }
    if (method.returns_self)
    {
        if (self.type.kind == HANDLE && !self.resolve())
        {
            return false;
        }
        self.references++;
        return out.object(self);
    }
    return buffer || !result.data || host.encode(result.type, result.data, out);
}

fn void* scratch(Allocator* allocator, TypeDesc* type, ulong[2]* local) @local
{
    if (local && type.size <= ulong[2]::size && type.alignment <= ulong::alignment)
    {
        return local;
    }
    return alloc::calloc_aligned(*allocator, (sz)type.size, (sz)type.alignment) ?? null;
}
