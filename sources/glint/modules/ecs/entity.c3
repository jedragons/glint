module glint::modules::ecs;
import glint::ecs @public, glint::meta, glint::modules::names;

faultdef ENTITY_NOT_FOUND, NAME_UNAVAILABLE;

// Keep the gameplay API on the same generation-checked handle used by native systems.
macro Entity.statics(Entity* $unused = null) => meta::@statics(find, try_find);

fn Entity? find(CallContext context, ZString name)
{
    Entity entity = names::find(context.world, name);
    if (!entity.id) return ENTITY_NOT_FOUND~;
    return entity;
}

fn Entity? try_find(CallContext context, ZString name) meta::@NilOn(ENTITY_NOT_FOUND)
{
    return find(context, name);
}

fn ZString? Entity.get_name(self) meta::@Get("name") meta::@NilOn(meta::NIL)
{
    ZString name = names::get(self);
    if (!name) return meta::NIL~;
    return name;
}

fn void? Entity.set_name(&self, OptionalArg{ZString} name) meta::@Set("name")
{
    if (!names::set(*self, name.present ? name.value : null)) return NAME_UNAVAILABLE~;
}

<*
 Check the world, slot and generation. Empty handles and stale IDs return false.
 An entity remains live while its pre-destroy observer runs.
*>
fn bool Entity.alive(self) meta::@Alive @export("gecs_Entity_alive") => ecs::entity_alive(self);

<*
 Notify the observer, remove components and invalidate the handle before recycling its slot.
 Stale handles and recursive calls for the same entity have no effect.
*>
fn void Entity.destroy(self) meta::@Method @export("gecs_Entity_destroy") => ecs::destroy_entity(self);
