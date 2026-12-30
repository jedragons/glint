module glint::ecs;
import glint::meta;
import std::core::mem::alloc;

faultdef NO_SINGLETON, SINGLETON_UNAVAILABLE;

<*
 Construct once at the final address. The constructor owns partial cleanup on failure.
 Unload with remove_context; the same name can then receive a replacement.
*>
macro World.@bind_singleton(&self, $Type) => bind_singleton{$Type}(self);

<* Borrow until context removal or world teardown. Never constructs on lookup. *>
macro World.@singleton(&self, $Type) => borrow_singleton{$Type}(self);

<* A reserved name survives unload. The descriptor is only available while live. *>
fn ZString World.singleton_name(&self, Component id)
{
    Context* entry = self.context(id);
    return entry && entry.singleton ? entry.name : null;
}

fn TypeDesc* World.singleton_meta(&self, Component id)
{
    Context* entry = self.context(id);
    return entry ? entry.metadata : null;
}

fn Service*? bind_singleton(World* world) <Service> @private
{
    TypeDesc* type = singleton_descriptor(Service);
    if (world.frozen || world.clearing) return SINGLETON_UNAVAILABLE~;
    Component id = world.find_context(type.name);
    if (!id)
    {
        id = world.register_context(type.name, type.size, null);
        if (!id) return SINGLETON_UNAVAILABLE~;
        world.context(id).singleton = true;
    }
    Context* entry = world.context(id);
    if (!entry.singleton || entry.value || entry.busy) return SINGLETON_UNAVAILABLE~;

    // Hooks may register more contexts, relocating the registry.
    entry.busy = true;
    defer world.context(id).busy = false;
    Service* value = alloc::calloc_aligned(world.allocator, Service::size, Service::alignment)!;
    defer catch alloc::free_aligned(world.allocator, value);
    world.destroying++;
    defer world.destroying--;
    $foreach $name : Service::methods:
        var $hook = meta::reflect_method(Service, $name);
        $if $hook.has_tag("glint_constructor"):
            $if meta::fallible_void($Typefrom($hook.type.returns)):
                Service.$eval($name)(value, world)!;
            $else
                Service.$eval($name)(value, world);
            $endif
        $endif
    $endforeach
    entry = world.context(id);
    entry.size = Service::size;
    entry.destroy = &destroy_singleton{Service};
    entry.metadata = type;
    entry.value = value;
    return value;
}

fn Service*? borrow_singleton(World* world) <Service> @private
{
    TypeDesc* type = singleton_descriptor(Service);
    Component id = world.find_context(type.name);
    if (world.singleton_meta(id) != type) return NO_SINGLETON~;
    return (Service*)world.get_context(id);
}

fn void release_singleton(World* self, Component id, Context* entry) @private
{
    // Unpublish before calling user code, including recursive lookup or removal.
    void* value = entry.value;
    DestroyFn destroy = entry.destroy;
    entry.busy = true;
    entry.value = null;
    entry.metadata = null;
    entry.destroy = null;
    self.destroying++;
    destroy(value);
    self.destroying--;
    alloc::free_aligned(self.allocator, value);
    self.context(id).busy = false;
}

fn void destroy_singleton(void* value) <Service> @private
{
    $foreach $name : Service::methods:
        $if meta::reflect_method(Service, $name).has_tag("glint_destructor"):
            Service.$eval($name)((Service*)value);
        $endif
    $endforeach
}

macro TypeDesc* singleton_descriptor($Type) @private
{
    $if !meta::is_singleton($Type):
        $error $Type::name +++ " requires @Singleton";
    $endif
    return meta::describe($Type);
}
