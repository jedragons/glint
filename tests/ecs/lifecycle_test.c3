module glint::tests::lifecycle;
import glint::ecs, glint::meta;

faultdef REJECTED;

struct Events
{
    int attached;
    int detached;
    int destroyed;
    bool invalid;
}

struct Watched @align(32) meta::@Component("test.Watched")
{
    Events* events meta::@Ignore;
    int value;
}

struct Nested meta::@Component("test.Nested")
{
    Events* events meta::@Ignore;
    bool grow;
}

fn bool lifecycle(World* world) @export("gtest_ecs_lifecycle")
{
    Events events;
    defer world.clear_entities();
    Component id = world.@register_component(Watched);
    TypeDesc* type = world.component_meta(id);
    if (!type || type.methods.len != 0 || !type.on_attach || !type.on_detach)
    {
        return false;
    }

    Entity entity = world.spawn();
    Watched bad = { &events, -1 };
    if (entity.set(id, &bad) || entity.@has(Watched) || world.component_count(id) != 0)
    {
        return false;
    }
    if (!entity.@set(Watched, { &events, 1 }))
    {
        return false;
    }
    Ref{Watched} saved = entity.@ref(Watched);
    Watched* old = saved.resolve() ?? null;
    if (!old || old.value != 2 || !entity.@set(Watched, *old) || events.attached != 1)
    {
        return false;
    }
    if (entity.@set(Watched, bad) || saved.raw.resolve() != old || events.detached != 0 || events.destroyed != 0)
    {
        return false;
    }
    Watched replacement = { &events, 10 };
    if (!entity.set(id, &replacement) || events.attached != 2 || events.detached != 1 || events.destroyed != 1)
    {
        return false;
    }
    Watched* current = saved.resolve() ?? null;
    if (!current || current.value != 11 || !entity.remove(id) || entity.remove(id) || saved.alive())
    {
        return false;
    }
    if (!entity.@set(Watched, replacement) || !world.spawn().@set(Watched, replacement))
    {
        return false;
    }
    entity.destroy();
    world.freeze();
    world.clear_entities();
    return !events.invalid && events.attached == 4 && events.detached == 4 && events.destroyed == 4;
}

fn bool nested_hooks(World* world) @export("gtest_ecs_nested_hooks")
{
    Events events;
    defer world.clear_entities();
    Entity first = world.spawn();
    Entity owner = world.spawn();
    if (!world.@register_component(Nested) || !first.@set(Nested, { &events, false }) ||
        !owner.@set(Nested, { &events, true }))
    {
        return false;
    }
    if (events.invalid || events.attached != 34 || !owner.@remove(Nested))
    {
        return false;
    }
    world.clear_entities();
    return !events.invalid && events.detached == events.attached;
}

fn void? Watched.attach(&self, Entity entity) meta::@OnAttach
{
    if (self.value < 0)
    {
        return REJECTED~;
    }
    if (entity.@ref(Watched).raw.resolve() != self || (usz)self % Watched::alignment != 0)
    {
        self.events.invalid = true;
    }
    self.value += 1;
    self.events.attached += 1;
}

fn void Watched.detach(&self, Entity entity) meta::@OnDetach
{
    if (!entity.alive() || self.events.detached != self.events.destroyed)
    {
        self.events.invalid = true;
    }
    self.events.detached += 1;
}

fn void Watched.release(&self) meta::@Destructor
{
    self.events.destroyed += 1;
}

fn void Watched.retain(&self) meta::@Retain {}

fn void Nested.attach(&self, Entity entity) meta::@OnAttach
{
    self.events.attached += 1;
    if (!self.grow)
    {
        return;
    }
    entity.destroy();
    entity.world.clear();
    if (!entity.alive() || entity.@remove(Nested) || entity.@set(Nested, { self.events, false }))
    {
        self.events.invalid = true;
    }
    for (int i = 0; i < 32; i++)
    {
        if (!entity.world.spawn().@set(Nested, { self.events, false }))
        {
            self.events.invalid = true;
        }
    }
    if (entity.@ref(Nested).raw.resolve() != self)
    {
        self.events.invalid = true;
    }
}

fn void Nested.detach(&self, Entity entity) meta::@OnDetach
{
    if (self.grow)
    {
        Component id = entity.world.find_component("test.Nested");
        entity.world.component_entity(id, 0).destroy();
        if (entity.remove(id) || entity.set(id, null) || entity.get(id) != self)
        {
            self.events.invalid = true;
        }
    }
    self.events.detached += 1;
}
