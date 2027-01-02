module glint::modules::script::bridge;
import glint::core, glint::ecs, glint::meta, glint::runtime;
import glint::modules::ecs;
import std::core::mem, std::io;

// Keep the adapter ABI in sync with bridge.h. A host borrows its world and
// module users. Close every VM and its finalizers before freeing the host.
struct Host
{
    World* world;
    Registry registry;
    char[512] diagnostic;
    Allocator* allocator;
    void* loader;
    ImportFn import_script;
    DestroyEntityFn destroy_entity;
}

alias DestroyEntityFn = fn bool(void* loader, Entity entity, Method* method);
alias ImportFn = fn int(void* loader, String from, String name);
alias Publish = fn bool(void* vm, ZString name, Handle* handle);

enum Tag : uint
{
    VOID, NIL, BOOL, NUMBER, STRING, OBJECT, METHOD, STATIC, DYNAMIC,
}

struct Value
{
    Tag kind;
    double number;
    ZString text;
    usz length;
    Handle* handle;
}

enum Role
{
    COMPONENTS, NAMESPACE, SINGLETON, ATTACHED, OWNED, VIEW, BORROWED, SUBOBJECT,
}

struct Handle
{
    Host* host;
    Role role;
    TypeDesc* type;
    void* user;
    usz references;
    union
    {
        ComponentRef ref;
        struct
        {
            TypeDesc* owner;
            Method* getter;
        }
    }
    Handle* root;
    usz offset;
    void* borrowed;
}

<* Collect and prepare the entire selection before publishing any globals. *>
fn bool Host.prepare(&self, Modules* imported, Module[] modules = {})
{
    Registry next = { .allocator = *self.mem() };
    if (!next.collect(modules, imported) || !prepare_world(&next, self.world))
    {
        self.fail("%s", next.error);
        next.free();
        return false;
    }
    if (self.registry.modules)
    {
        self.registry.free();
    }
    self.registry = next;
    return true;
}

// Standalone hosts also receive the same entity API as the game's core module.
fn bool prepare_world(Registry* registry, World* world) @local
{
    if (world && !registry.find(meta::describe(Entity)))
    {
        Module gameplay = glint::modules::ecs::descriptor();
        if (!registry.bind(&gameplay) || !registry.resolve()) return false;
    }
    foreach (entry : registry.entries())
    {
        if (entry.name == "Component" || entry.global_name == "Component")
        {
            return registry.fail("Component is reserved for ECS type lookup");
        }
    }
    return registry.prepare(world);
}

// Component.find returns a VM namespace, so the bridge publishes it directly.
fn ZString Host.import_name(&self, String path, bool singletons = false)
{
    if (path.len > 7 && path[:7].compare_to_ignore_case("@glint/") == 0 &&
        path[7..] == "ecs/Component" && self.registry.find(meta::describe(Entity)))
    {
        return "Component";
    }
    return self.registry.import_name(path, singletons);
}

fn bool publish(Host* host, void* vm, Publish install) @export("gbridge_publish")
{
    Handle* components = host.create(COMPONENTS);
    if (!components || !install(vm, "Component", components))
    {
        return false;
    }
    foreach (&entry : host.registry.entries())
    {
        if (entry.type.kind == ENUM || entry.type.instance_only())
        {
            continue;
        }
        Handle* type = host.create(NAMESPACE, entry.type);
        if (!type || !install(vm, entry.name, type))
        {
            return false;
        }
        if (entry.global_name)
        {
            Handle* instance = host.create(SINGLETON, entry.type);
            if (!instance || !install(vm, entry.global_name, instance))
            {
                return false;
            }
        }
    }
    return true;
}

fn bool get(Handle* self, ZString key, Value* out) @export("gbridge_get")
{
    *out = {};
    Host* host = self.host;
    TypeDesc* type = self.type;
    switch (self.role)
    {
        case COMPONENTS:
            out.kind = STATIC;
            return key == "find" || host.fail("unknown Component member %s", key);
        case NAMESPACE:
            foreach (item : type.constants)
            {
                if (item.name == key)
                {
                    return host.encode(type, item.data, out);
                }
            }
            if (type.method(key, STATIC) || component_operation(type, key) != NONE)
            {
                out.kind = STATIC;
                return true;
            }
        default:
            return self.read_member(type.member(key), out);
    }
    return host.fail("unknown member %s.%s", type.name, key);
}

fn bool set(Handle* self, ZString key, Value* value, bool* dynamic) @export("gbridge_set")
{
    *dynamic = false;
    if (self.role == NAMESPACE || self.role == COMPONENTS)
    {
        return self.host.fail("%s is read-only", key);
    }
    if (Field* field = self.type.field(key))
    {
        if (!field.readonly)
        {
            char* data = self.resolve();
            return data && self.host.decode(value, field.type, data + field.offset);
        }
    }
    else if (Method* setter = self.type.method(key, SETTER))
    {
        Value ignored;
        bool ok = self.invoke(setter, value[:1], &ignored);
        dispose(self.host, &ignored);
        return ok;
    }
    else if (self.is_entity() && entity_operation(key) == NONE &&
        !self.type.method(key, METHOD) && !self.type.method(key, GETTER))
    {
        if (!self.resolve()) return false;
        *dynamic = true;
        return true;
    }
    return self.host.fail("%s.%s is read-only or unknown", self.type.name, key);
}

fn bool call(Host* host, Handle* self, ZString key, Value* args, usz count, Value* out) @export("gbridge_call")
{
    *out = {};
    Value[] inputs = count ? args[:(sz)count] : (Value[]){};
    if (!self)
    {
        return host.global(key, inputs, out);
    }
    if (self.host != host)
    {
        return host.fail("invalid receiver");
    }
    if (self.role == COMPONENTS)
    {
        return host.find_component(key, inputs, out);
    }
    if (self.role == NAMESPACE && self.type.kind == COMPONENT)
    {
        Operation op = component_operation(self.type, key);
        if (op != NONE) return self.component(op, inputs, out);
    }
    if (self.is_entity())
    {
        Operation op = entity_operation(key);
        if (op != NONE) return self.entity_component(op, inputs, out);
    }
    Method* method = self.select_method(key, count);
    if (!method)
    {
        return host.fail("unknown method %s.%s", self.type.name, key);
    }
    return self.invoke(method, inputs, out);
}

// Resolve the descriptor before reserving VM storage. Never carry the
// address of an ECS row across a VM allocation.
struct Member
{
    ZString key;
    TypeDesc* result;
    Field* field;
    Method* getter;
}

fn Member TypeDesc.member(&self, ZString key)
{
    if (Field* field = self.field(key)) return { key, field.type, field, null };
    if (Method* getter = self.method(key, GETTER)) return { key, getter.result, null, getter };
    return { .key = key };
}

fn bool Handle.read_member(&self, Member member, Value* out)
{
    if (member.getter) return self.invoke(member.getter, {}, out);
    if (self.is_validity_probe(member.key) && self.type.method(member.key, METHOD))
    {
        out.kind = METHOD;
        return true;
    }
    char* data = self.resolve();
    if (!data) return false;
    Field* field = member.field;
    if (field)
    {
        if (field.view || (self.role == VIEW && field.type.kind == VALUE && !field.readonly))
        {
            Handle* view = self.host.create(VIEW, field.type);
            if (!view) return false;
            view.root = self.root ? self.root : self;
            view.root.references++;
            view.offset = self.offset + field.offset;
            return out.object(view);
        }
        return self.host.encode(field.type, data + field.offset, out);
    }
    if (!self.type.method(member.key, METHOD))
    {
        if (self.is_entity())
        {
            out.kind = entity_operation(member.key) != NONE ? Tag.METHOD : Tag.DYNAMIC;
            return true;
        }
        return self.host.fail("unknown member %s.%s", self.type.name, member.key);
    }
    out.kind = self.role == SINGLETON ? Tag.STATIC : Tag.METHOD;
    return true;
}

// Only this generated method can inspect a stale token. Never dispatch a
// user method on the unchecked storage, even for hand-built descriptors.
fn bool Handle.is_validity_probe(&self, ZString key)
{
    return self.role == OWNED && self.type.kind == HANDLE && key == "valid";
}

fn bool Handle.alive(&self, void* data)
{
    TypeDesc* type = self.type;
    if (type.kind == HANDLE)
    {
        if (self.role != OWNED || !type.alive)
        {
            return false;
        }
        if (type.matches_world && !type.matches_world(data, self.host.world))
        {
            return false;
        }
    }
    return !type.alive || type.alive(data);
}

// Adapters that accept structured literals need the selected parameter types
// before converting their arguments. Keep overload selection in one place.
fn Method* Handle.select_method(&self, ZString key, usz count)
{
    MethodKind kind = self.role == NAMESPACE ? MethodKind.STATIC : MethodKind.METHOD;
    Method* method = self.type.method(key, kind);
    if (method && method.constructor != NONE)
    {
        ConstructorKind role = count ? ConstructorKind.GENERAL : ConstructorKind.DEFAULT;
        if (Method* selected = self.type.constructor(role))
        {
            method = selected;
        }
    }
    return method;
}

fn ZString operator_name(Handle* self, uint op) @export("gbridge_operator")
{
    if (!self.type || self.type.kind != VALUE || self.role == NAMESPACE || !op)
    {
        return null;
    }
    foreach (method : self.type.methods)
    {
        if ((uint)method.operator_kind == op)
        {
            return method.name;
        }
    }
    return null;
}

fn ZString error(Host* host) @export("gbridge_error") => (ZString)&host.diagnostic[0];

fn void dispose(Host* host, Value* value) @export("gbridge_dispose")
{
    if (value.kind == STRING)
    {
        core::free(host.mem(), value.text);
    }
    release(value.handle);
    *value = {};
}

fn void release(Handle* handle) @export("gbridge_release")
{
    if (!handle || --handle.references)
    {
        return;
    }
    if (handle.role == OWNED && handle.type.destroy)
    {
        handle.type.destroy(handle.storage());
    }
    release(handle.root);
    core::free(handle.host.mem(), handle);
}

// Luau can allocate results before binding a world. Keep its VM allocator
// stable across that transition, including for results awaiting finalization.
fn Allocator* Host.mem(&self)
{
    if (self.allocator) return self.allocator;
    return self.world ? self.world.mem() : core::malloc_allocator();
}

fn Handle* Host.create(&self, Role role, TypeDesc* type = null)
{
    usz extra = role == OWNED ? type.size + type.alignment - 1 : 0;
    Handle* handle = core::calloc(self.mem(), 1, Handle::size + extra);
    if (!handle)
    {
        self.fail("cannot allocate script handle");
        return null;
    }
    *handle = self.borrow(role, type);
    return handle;
}

// A borrowed receiver lives for one dispatch. Its initial reference belongs
// to the caller; only additional references (e.g. fluent results) are released.
fn Handle Host.borrow(&self, Role role, TypeDesc* type, void* data = null)
{
    Handle handle = { .host = self, .role = role, .type = type, .references = 1, .borrowed = data };
    if (!type) return handle;
    if (Declaration* entry = self.registry.find(type))
    {
        handle.user = entry.user;
    }
    return handle;
}

fn void* Handle.storage(&self) => mem::aligned_pointer(self + 1, (sz)self.type.alignment);

// Reacquire the root on every access. Pool growth and removal both invalidate
// raw addresses, and a new attachment can occupy the same row.
fn void* Handle.resolve(&self)
{
    Host* host = self.host;
    TypeDesc* type = self.type;
    void* data;
    switch (self.role)
    {
        case ATTACHED:
            data = self.ref.resolve();
            if (!data)
            {
                host.fail("%s component no longer exists", type.name);
                return null;
            }
        case SINGLETON:
            return resolve_singleton(host, type);
        case SUBOBJECT:
            // Luau may borrow a stack receiver. Retain only the static descriptors
            // and ask the current owner for its child on every operation.
            void* instance = resolve_singleton(host, self.owner);
            if (!instance)
            {
                return null;
            }
            CallSlot receiver = { self.owner, instance, self.owner.size, null };
            CallSlot result = { type, &data, void*::size, null };
            if (self.getter.invoke(receiver, null, 0, &result) != OK || !data)
            {
                host.fail("%s.%s is unavailable", self.owner.name, self.getter.name);
                return null;
            }
        case VIEW:
            char* root = self.root.resolve();
            return root ? root + self.offset : null;
        case OWNED:
            data = self.storage();
        case BORROWED:
            data = self.borrowed;
        default:
            host.fail("expected an instance");
            return null;
    }
    if (!self.alive(data))
    {
        host.fail("%s is no longer alive", type.name);
        return null;
    }
    return data;
}

fn bool Value.object(&self, Handle* handle)
{
    *self = { .kind = OBJECT, .handle = handle };
    return handle != null;
}

fn bool Host.fail(&self, String format, args...)
{
    char[] buffer = self.diagnostic[:self.diagnostic.len - 1];
    char[] message = io::bprintf(buffer, format, ...args) ?? buffer;
    self.diagnostic[message.len] = 0;
    return false;
}

fn void* resolve_singleton(Host* host, TypeDesc* type) @local
{
    Component id = host.world ? host.world.find_context(type.name) : 0;
    if (id && host.world.singleton_meta(id) == type)
    {
        if (void* data = host.world.get_context(id))
        {
            return data;
        }
    }
    host.fail("%s singleton is unavailable", type.name);
    return null;
}
