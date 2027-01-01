module glint::modules::ecs;
import glint::ecs, glint::meta, glint::modules::names;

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
