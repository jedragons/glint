module glint::modules::script::bridge;
import glint::core, glint::ecs, glint::meta;
import std::core::mem, std::core::mem::alloc;

<*
 No VM callbacks during conversion. Release scratch storage before the adapter raises an exception.
 @require method != null
*>
fn bool Handle.invoke(&self, Method* method, Value[] inputs, Value* out)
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
        return host.fail("wrong number of arguments for %s.%s", self.type.name, method.name);
    }

    // Keep common calls on the stack. Larger values and argument lists use
    // the world's allocator and are released on every return path.
    Allocator* allocator = host.world.mem();
    CallSlot[4] slots;
    ulong[4] bytes;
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
        void* data = scratch(allocator, type, i < bytes.len ? &bytes[i] : null);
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
    ulong local;
    if (method.result && !method.returns_self)
    {
        TypeDesc* type = method.result;
        result = { type, scratch(allocator, type, &local), type.size, null };
        if (!result.data)
        {
            return host.fail("cannot allocate result");
        }
    }
    defer
    {
        if (result.data && result.data != &local)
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
    }
    CallStatus status = method.invoke(receiver, args, (usz)count, result.data ? &result : null);
    if (status == ABSENT)
    {
        out.kind = NIL;
        return true;
    }
    if (status != OK)
    {
        return host.fail("%s.%s failed: %s", self.type.name, method.name,
            result.fault_name ? result.fault_name : (ZString)"invalid native call");
    }
    if (method.returns_self)
    {
        self.references++;
        return out.object(self);
    }
    return !result.data || host.encode(result.type, result.data, out);
}

fn void* scratch(Allocator* allocator, TypeDesc* type, ulong* local) @local
{
    if (local && type.size <= ulong::size && type.alignment <= ulong::alignment)
    {
        return local;
    }
    return alloc::calloc_aligned(*allocator, (sz)type.size, (sz)type.alignment) ?? null;
}
