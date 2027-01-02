module glint::ecs;
import glint::meta;

faultdef NO_COMPONENT, STALE_ENTITY, STALE_COMPONENT;

<* A non-owning reference to one attachment. The world must outlive the reference. *>
struct Ref <ComponentType>
{
    ComponentRef raw;
}

<* Register the native layout and its static metadata under the @Component name. *>
macro Component World.@register_component(&self, $Type, DestroyFn destroy = null)
{
    TypeDesc* type = meta::component_descriptor($Type);
    return register_type{Pool}(&self.pools, self.frozen, type.name, type.size, destroy ? destroy : type.destroy,
        (sz)type.alignment, type);
}

<*
 Insert or replace a registered component. Evaluate the initializer once, before the pool can move.
 As with Entity.set, a successful copy transfers ownership of any resources in the value.
*>
macro bool Entity.@set(self, $Type, #value)
{
    return @assign_component{$Type}(self, #value);
}

<*
 Borrow until removal, pool relocation or world teardown. Use @ref across structural changes.
 A dead entity yields STALE_ENTITY. Missing or incompatible components yield NO_COMPONENT.
*>
macro Entity.@get(self, $Type)
{
    return borrow_component{$Type}(self);
}

macro bool Entity.@has(self, $Type)
{
    return self.get(typed_component{$Type}(self.world)) != null;
}

macro bool Entity.@remove(self, $Type)
{
    return self.remove(typed_component{$Type}(self.world));
}

<* Capture the current attachment. An absent value produces an empty reference. *>
macro Entity.@ref(self, $Type)
{
    Ref{$Type} result = { self.ref(typed_component{$Type}(self.world)) };
    return result;
}

fn bool Ref.alive(self)
{
    return (self.resolve() ?? null) != null;
}

<* Reacquire the row after pool growth or swap removal. A new attachment cannot revive an old ref. *>
fn ComponentType*? Ref.resolve(self)
{
    void* value = self.raw.resolve();
    if (!value) return STALE_COMPONENT~;
    Pool* pool = self.raw.entity.world.pool(self.raw.component);
    TypeDesc* type = meta::component_descriptor(ComponentType);
    if (pool.name != type.name || !matches_type(pool, type)) return STALE_COMPONENT~;
    return (ComponentType*)value;
}

macro bool @assign_component(Entity entity, ComponentType #value) <ComponentType> @private
{
    Component id = typed_component{ComponentType}(entity.world);
    // Preserve the address for Pool.replace's self-assignment check.
    $if $defined(&#value):
        return entity.set(id, &#value) != null;
    $else
        ComponentType value = #value;
        return entity.set(id, &value) != null;
    $endif
}

fn ComponentType*? borrow_component(Entity entity) <ComponentType> @private
{
    void* value = entity.get(typed_component{ComponentType}(entity.world));
    if (!value)
    {
        if (!entity.alive()) return STALE_ENTITY~;
        return NO_COMPONENT~;
    }
    return (ComponentType*)value;
}

<*
 A C or script registration may use the same name with an incompatible layout.
 Look up the public name in this world without registering it. Size-only pools
 need a full descriptor before typed access can rely on their alignment.
*>
fn Component typed_component(World* world) <ComponentType> @private
{
    if (!world) return (Component)0;
    TypeDesc* type = meta::component_descriptor(ComponentType);
    Component id = world.find_component(type.name);
    if (!id || !matches_type(world.pool(id), type)) return (Component)0;
    return id;
}

fn bool matches_type(Pool* pool, TypeDesc* type) @private
{
    if (pool.metadata) return pool.metadata == type;
    if (type.on_attach || type.on_detach)
    {
        return false;
    }
    return (usz)pool.size == type.size && (usz)pool.alignment == type.alignment;
}
