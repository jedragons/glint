module glint::runtime;
import glint::meta;
import std::core::mem, std::core::mem::alloc;
import std::io, std::sort;

<* Pair a runtime descriptor with an optional offline hook without extending the module ABI. *>
struct ModuleBinding
{
    Module descriptor;
    ModuleBind bind;
}

alias ModuleBind = fn bool(Binder* binder, void* user);

struct Declaration
{
    ZString module_name;
    ZString name;
    TypeDesc* type;
    ZString global_name;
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
}

<*
 Collect one module's declarations without importing dependencies or running lifecycle hooks.
 A failed hook rolls back its own declarations and can be retried.
*>
fn bool Registry.bind(&self, ModuleBinding* source)
{
    if (self.binding)
    {
        return false;
    }

    self.error = "";
    if (!source || source.descriptor.abi_version != ABI_VERSION || source.descriptor.struct_size < Module::size)
    {
        return self.fail("Invalid module descriptor or incompatible ABI");
    }

    ZString name = source.descriptor.name;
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

    Binder* binder = self.new_binder(name);
    if (!binder)
    {
        return self.fail("%s: out of memory", name);
    }

    sz first = self.count;
    self.binding = true;
    bool ok = source.bind(binder, source.descriptor.user);
    self.binding = false;
    if (!ok || self.error.len)
    {
        if (!self.error.len)
        {
            self.fail("%s: bind hook failed", binder.name);
        }

        self.truncate(first);
        alloc::free(self.allocator, binder);
        return false;
    }

    // Keep a single copy of the owner's name shared by all its declarations.
    binder.registry = null;
    binder.next = self.modules;
    self.modules = binder;
    return true;
}

<* A failed declaration aborts the entire bind even if the hook ignores the return value. *>
fn bool Binder.declare_type(&self, ZString name, TypeDesc* type, ZString global_name = null)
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
    if (type.kind < Kind.ENUM || type.kind > Kind.SINGLETON)
    {
        return registry.fail("%s: invalid type for %s", self.name, name);
    }
    if (global_name && (type.kind != SINGLETON || !named(global_name)))
    {
        return registry.fail("%s: invalid singleton global for %s", self.name, name);
    }

    Declaration entry = { self.name, name, type, global_name };
    if (!registry.append(entry))
    {
        return registry.fail("%s: out of memory declaring %s", self.name, name);
    }

    return true;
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
        if (!self.unique(entry, entries[:i]))
        {
            return false;
        }
    }

    foreach (&entry : entries)
    {
        if (!self.references(entry))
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

fn void Registry.free(&self)
{
    if (self.binding)
    {
        return;
    }

    self.truncate(0);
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

fn bool Registry.unique(&self, Declaration* entry, Declaration[] previous) @local
{
    if (entry.name == entry.global_name)
    {
        return self.fail("%s.%s: singleton global duplicates type name", entry.module_name, entry.name);
    }

    foreach (&other : previous)
    {
        ZString duplicate;
        if (other.has_name(entry.name))
        {
            duplicate = entry.name;
        }
        else if (entry.global_name && other.has_name(entry.global_name))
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

fn bool Declaration.has_name(&self, ZString name) @local => self.name == name || self.global_name == name;

fn bool Registry.references(&self, Declaration* entry) @local
{
    TypeDesc* type = entry.type;
    if ((type.fields.len && !type.fields.ptr) || (type.methods.len && !type.methods.ptr))
    {
        return self.fail("%s.%s: missing members", entry.module_name, entry.name);
    }

    foreach (&field : type.fields)
    {
        if (!self.check_type(entry, field.name, field.type))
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

        foreach (&param : method.parameters)
        {
            if (!self.check_type(entry, method.name, param.type, param.name))
            {
                return false;
            }
        }
        if (method.result && !self.check_type(entry, method.name, method.result))
        {
            return false;
        }
    }

    return true;
}

fn bool Registry.check_type(&self, Declaration* entry, ZString member, TypeDesc* type, ZString param = null) @local
{
    if (!named(member))
    {
        return self.fail("%s.%s: unnamed member", entry.module_name, entry.name);
    }
    if (type && (type.kind <= Kind.FLOAT || self.find(type)))
    {
        return true;
    }

    String name = type && named(type.name) ? type.name.str_view() : "<unknown>";
    return self.fail("%s.%s.%s%s%s: missing type '%s'",
        entry.module_name, entry.name, member, param ? "." : "", param ? param.str_view() : "", name);
}

fn Binder* Registry.new_binder(&self, ZString name) @local
{
    sz size = name.len() + 1;
    if (size > sz::max - Binder::size)
    {
        return null;
    }

    Binder* binder = alloc::malloc_try(self.allocator, Binder::size + size) ?? null;
    if (binder)
    {
        *binder = { self, null, (ZString)(binder + 1) };
        mem::copy(binder.name, name, size);
    }

    return binder;
}

fn bool Registry.append(&self, Declaration entry) @local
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

fn void Registry.truncate(&self, sz count) @local
{
    while (self.count > count)
    {
        self.count -= 1;
        alloc::free(self.allocator, self.storage[self.count].name);
    }
}

fn bool Registry.fail(&self, String format, args...) @local
{
    char[] buffer = self.diagnostic[..];
    self.error = (String)(io::bprintf(buffer, format, ...args) ?? buffer);
    return false;
}

fn bool named(ZString name) @local => name && name[0] != 0;
