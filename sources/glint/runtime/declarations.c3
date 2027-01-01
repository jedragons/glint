module glint::runtime;
import glint::meta, glint::ecs;
import std::core::mem, std::core::mem::alloc;
import std::io, std::sort;

alias Prepare = fn bool(World* world);

struct Declaration
{
    ZString module_name;
    ZString name;
    TypeDesc* type;
    ZString global_name;
    Prepare prepare;
    void* user;
}

<*
 Initialize with the caller's allocator and defer free(). Names belong to the registry.
 Keep the defining libraries and their immutable descriptors alive until free().
*>
struct Registry
{
    Allocator allocator;
    Binder* modules;
    Declaration[] storage;
    sz count;
    bool binding;
    char[512] diagnostic;
    String error;
}

<* Borrowed only for the duration of a module's bind hook. *>
struct Binder
{
    Registry* registry;
    Binder* next;
    ZString name;
    void* user;
}

<*
 Collect imported game modules and any explicit descriptors before resolving
 references. Offline callers can supply descriptors without a module manager.
*>
fn bool Registry.collect(&self, Module[] modules, Modules* imported = null)
{
    if (imported)
    {
        for (usz i = 0; ; i++)
        {
            Module* source = module_at(imported, i);
            if (!source)
            {
                break;
            }
            if (!self.bind(source))
            {
                return false;
            }
        }
    }
    foreach (&source : modules)
    {
        if (!self.bind(source))
        {
            return false;
        }
    }

    return self.resolve();
}

<* Prepare world storage for every descriptor before exposing any script globals. *>
fn bool Registry.prepare(&self, World* world)
{
    foreach (&entry : self.entries())
    {
        TypeDesc* type = entry.type;
        if (type.kind == RESOURCE && !type.alive)
        {
            return self.fail("%s.%s: resources require @Alive", entry.module_name, entry.name);
        }
        if (entry.prepare && (!world || !entry.prepare(world)))
        {
            return self.fail("cannot prepare %s.%s", entry.module_name, entry.name);
        }
        if (type.kind == COMPONENT)
        {
            Component id = world ? world.find_component(type.name) : 0;
            if (!id || world.component_meta(id) != type)
            {
                return self.fail("missing component %s.%s", entry.module_name, entry.name);
            }
            if (world.component_desc(id).destroy != type.destroy || (type.destroy && !type.retain))
            {
                return self.fail("%s requires native lifetime management", type.name);
            }
        }
        if (type.kind == SINGLETON && (!world || world.singleton_meta(world.find_context(type.name)) != type))
        {
            return self.fail("missing singleton %s.%s", entry.module_name, entry.name);
        }
    }
    return true;
}

<*
 Collect one module's declarations without importing dependencies or running lifecycle hooks.
 A failed hook rolls back its own declarations and can be retried.
*>
fn bool Registry.bind(&self, Module* source)
{
    if (self.binding)
    {
        return false;
    }

    self.error = "";
    if (!source || source.abi_version != ABI_VERSION || source.struct_size < Module::size)
    {
        return self.fail("Invalid module descriptor or incompatible ABI");
    }

    ZString name = source.name;
    if (!named(name))
    {
        return self.fail("Missing module name");
    }
    if (!source.bind)
    {
        return true;
    }

    for (Binder* bound = self.modules; bound; bound = bound.next)
    {
        if (bound.name == name)
        {
            return self.fail("%s: module already bound", name);
        }
    }

    Binder* binder = new_binder(self, name);
    if (!binder)
    {
        return self.fail("%s: out of memory", name);
    }

    sz first = self.count;
    binder.user = source.user;
    self.binding = true;
    source.bind(binder, source.user);
    self.binding = false;
    if (self.error.len)
    {
        truncate(self, first);
        alloc::free(self.allocator, binder);
        return false;
    }

    // Keep a single copy of the owner's name shared by all its declarations.
    binder.registry = null;
    binder.next = self.modules;
    self.modules = binder;
    return true;
}

<*
 Expose the last segment of the reflected name unless the module supplies an alias.
 Registration runs when installing into a live world and uses the full reflected name.
*>
macro bool Binder.@declare(&self, $Type, ZString name = null, ZString global_name = null)
{
    TypeDesc* type = meta::describe($Type);
    Prepare prepare = null;
    $if meta::is_component($Type):
        prepare = fn bool(World* world) => (bool)world.@register_component($Type);
    $endif
    $if meta::is_singleton($Type):
        prepare = fn bool(World* world)
        {
            return @ok(world.@singleton($Type)) || @ok(world.@bind_singleton($Type));
        };
    $endif
    return self.declare_type(name ? name : script_name(type.name), type, global_name, prepare);
}

<* The first failure cancels this module's declarations. Hooks may return early on false. *>
fn bool Binder.declare_type(&self, ZString name, TypeDesc* type, ZString global_name = null, Prepare prepare = null)
{
    Registry* registry = self.registry;
    if (!registry || registry.error.len)
    {
        return false;
    }
    if (!named(name) || !type || !named(type.name))
    {
        return registry.fail("%s: missing public name or type descriptor", self.name);
    }
    if (type.kind < Kind.ENUM || (type.kind > Kind.SINGLETON && type.kind != OBJECT && type.kind != HANDLE))
    {
        return registry.fail("%s: invalid type for %s", self.name, name);
    }
    if (global_name && (type.kind != SINGLETON || !named(global_name)))
    {
        return registry.fail("%s: invalid singleton global for %s", self.name, name);
    }

    Declaration entry = { self.name, name, type, global_name, prepare, self.user };
    if (!append(registry, entry))
    {
        return registry.fail("%s: out of memory declaring %s", self.name, name);
    }

    return true;
}

<* Report a module-specific error without replacing an earlier diagnostic. *>
fn void Binder.fail(&self, String format, args...)
{
    if (!self.registry || self.registry.error.len)
    {
        return;
    }

    char[self.registry.diagnostic.len] buffer;
    String message = (String)(io::bprintf(buffer[..], format, ...args) ?? buffer[..]);
    self.registry.fail("%s: %s", self.name, message.len ? message : "bind hook failed");
}

fn void binder_fail(Binder* binder, ZString message) @export("gmod_Binder_fail")
{
    binder.fail("%s", message ? message.str_view() : "");
}

<* Check all public names before resolving references. Bind missing providers and retry as needed. *>
fn bool Registry.resolve(&self)
{
    if (self.binding)
    {
        return false;
    }

    self.error = "";
    Declaration[] entries = self.entries();
    if (entries.len > 1)
    {
        sort::quicksort(entries, &compare);
    }

    foreach (i, &entry : entries)
    {
        if (!check_unique(self, entry, entries[:i]))
        {
            return false;
        }
    }

    foreach (&entry : entries)
    {
        if (!check_references(self, entry))
        {
            return false;
        }
    }

    return true;
}

<* Borrow the declarations until the next bind, resolve or free. *>
fn Declaration[] Registry.entries(&self) => self.storage[:self.count];

fn Declaration* Registry.find(&self, TypeDesc* type)
{
    foreach (&entry : self.entries())
    {
        if (entry.type == type)
        {
            return entry;
        }
    }

    return null;
}

<*
 Resolve @glint/module/PublicName to the name used when publishing globals.
 Dotted module names form directories; the glint. prefix is implicit.
 Lua and JavaScript also publish singleton instances. Luau resolves them
 directly from the world before looking up type namespaces.
*>
fn ZString Registry.import_name(&self, String path, bool singletons = false)
{
    if (path.len <= 7 || path[:7].compare_to_ignore_case("@glint/") != 0 ||
        path.contains_char('.') || path.contains_char('\\') || path.contains_char(':'))
    {
        return null;
    }

    if (path[path.len - 1] == '/' || path.contains("//"))
    {
        return null;
    }
    if (singletons)
    {
        foreach (&entry : self.entries())
        {
            String type = entry.type.name.str_view();
            if (entry.global_name && type.starts_with("glint.") && matches_path(type[6..], path[7..]))
            {
                return entry.global_name;
            }
        }
    }

    sz slash = path.rindex_of_char('/') ?? 0;
    if (slash <= 7)
    {
        return null;
    }
    String name = path[slash + 1..];
    String owner = path[7..slash - 1];
    foreach (&entry : self.entries())
    {
        if (entry.name.str_view() != name || entry.type.kind == ENUM || entry.type.instance_only())
        {
            continue;
        }
        String module_name = entry.module_name.str_view().strip_prefix("glint.");
        return matches_path(module_name, owner) ? entry.name : null;
    }
    return null;
}

fn void Registry.free(&self)
{
    if (self.binding)
    {
        return;
    }

    truncate(self, 0);
    alloc::free(self.allocator, self.storage.ptr);
    while (self.modules)
    {
        Binder* owner = self.modules;
        self.modules = owner.next;
        alloc::free(self.allocator, owner);
    }

    *self = {};
}

fn int compare(Declaration* left, Declaration* right) @local
{
    int order = left.name.str_view().compare_to(right.name.str_view());
    return order ? order : left.module_name.str_view().compare_to(right.module_name.str_view());
}

fn bool check_unique(Registry* self, Declaration* entry, Declaration[] previous) @local
{
    if (entry.name == entry.global_name)
    {
        return self.fail("%s.%s: singleton global duplicates type name", entry.module_name, entry.name);
    }

    foreach (&other : previous)
    {
        ZString duplicate;
        if (has_name(other, entry.name))
        {
            duplicate = entry.name;
        }
        else if (entry.global_name && has_name(other, entry.global_name))
        {
            duplicate = entry.global_name;
        }
        else if (entry.type == other.type)
        {
            duplicate = entry.type.name;
        }
        else
        {
            continue;
        }

        return self.fail("%s.%s and %s.%s: duplicate declaration '%s'",
            other.module_name, other.name, entry.module_name, entry.name, duplicate);
    }

    return true;
}

fn bool matches_path(String name, String path) @local
{
    if (name.len != path.len)
    {
        return false;
    }
    foreach (i, c : name)
    {
        if (path[i] != (c == '.' ? '/' : c))
        {
            return false;
        }
    }
    return true;
}

fn bool has_name(Declaration* entry, ZString name) @local => entry.name == name || entry.global_name == name;

fn bool check_references(Registry* self, Declaration* entry) @local
{
    TypeDesc* type = entry.type;
    if ((type.fields.len && !type.fields.ptr) || (type.methods.len && !type.methods.ptr) ||
        (type.constants.len && !type.constants.ptr))
    {
        return self.fail("%s.%s: missing members", entry.module_name, entry.name);
    }
    if (type.kind == HANDLE && (!type.alive || type.retain || type.destroy || type.fields.len))
    {
        return self.fail("%s.%s: expected an opaque non-owning handle with @Alive", entry.module_name, entry.name);
    }

    foreach (item : type.constants)
    {
        if (type.kind != VALUE || !named(item.name) || !item.data)
        {
            return self.fail("%s.%s: invalid constant", entry.module_name, entry.name);
        }
    }

    foreach (&field : type.fields)
    {
        if (!check_type(self, entry, field.name, field.type))
        {
            return false;
        }
    }

    foreach (&method : type.methods)
    {
        if (!named(method.name) || (method.parameters.len && !method.parameters.ptr))
        {
            return self.fail("%s.%s: invalid method", entry.module_name, entry.name);
        }
        if (type.kind == HANDLE && (method.constructor != NONE || (method.kind == STATIC && method.name == "new")))
        {
            return self.fail("%s.%s: handles cannot have constructors", entry.module_name, entry.name);
        }

        foreach (&param : method.parameters)
        {
            if (!check_type(self, entry, method.name, param.type, param.name))
            {
                return false;
            }
        }
        if (method.result && !check_type(self, entry, method.name, method.result))
        {
            return false;
        }
    }

    return true;
}

fn bool check_type(Registry* self, Declaration* entry, ZString member, TypeDesc* type, ZString param = null) @local
{
    if (!named(member))
    {
        return self.fail("%s.%s: unnamed member", entry.module_name, entry.name);
    }
    if (type && (type.kind <= Kind.FLOAT || type.kind == CONTEXT || type.kind == STRING ||
        type.kind == ZSTRING || self.find(type)))
    {
        return true;
    }

    String name = type && named(type.name) ? type.name.str_view() : "<unknown>";
    return self.fail("%s.%s.%s%s%s: missing type '%s'",
        entry.module_name, entry.name, member, param ? "." : "", param ? param.str_view() : "", name);
}

fn Binder* new_binder(Registry* self, ZString name) @local
{
    sz size = name.len() + 1;
    if (size > sz::max - Binder::size)
    {
        return null;
    }

    Binder* binder = alloc::malloc_try(self.allocator, Binder::size + size) ?? null;
    if (binder)
    {
        *binder = { self, null, (ZString)(binder + 1), null };
        mem::copy(binder.name, name, size);
    }

    return binder;
}

fn bool append(Registry* self, Declaration entry) @local
{
    if (self.count == self.storage.len)
    {
        if (self.count > sz::max / Declaration::size / 2)
        {
            return false;
        }

        sz capacity = self.count ? self.count * 2 : 8;
        sz bytes = capacity * Declaration::size;
        Declaration* entries = alloc::realloc_try(self.allocator, self.storage.ptr, bytes) ?? null;
        if (!entries)
        {
            return false;
        }

        self.storage = entries[:capacity];
    }

    sz size = entry.name.len() + 1;
    sz extra = entry.global_name ? entry.global_name.len() + 1 : 0;
    if (size > sz::max - extra)
    {
        return false;
    }

    char* copy = alloc::malloc_try(self.allocator, size + extra) ?? null;
    if (!copy)
    {
        return false;
    }

    mem::copy(copy, entry.name, size);
    entry.name = (ZString)copy;
    if (extra)
    {
        mem::copy(copy + size, entry.global_name, extra);
        entry.global_name = (ZString)(copy + size);
    }

    self.storage[self.count] = entry;
    self.count += 1;
    return true;
}

fn void truncate(Registry* self, sz count) @local
{
    while (self.count > count)
    {
        self.count -= 1;
        alloc::free(self.allocator, self.storage[self.count].name);
    }
}

<* Record the diagnostic from a declaration hook or a backend in registry-owned storage. *>
fn bool Registry.fail(&self, String format, args...)
{
    char[] buffer = self.diagnostic[..];
    self.error = (String)(io::bprintf(buffer, format, ...args) ?? buffer);
    return false;
}

fn ZString script_name(ZString name) @local
{
    String full = name.str_view();
    if (try dot = full.rindex_of_char('.'))
    {
        return (ZString)(full.ptr + dot + 1);
    }

    return name;
}

fn bool named(ZString name) @local => name && name[0] != 0;
