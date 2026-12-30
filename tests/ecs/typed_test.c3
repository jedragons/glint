module glint::tests::typed;
import glint::ecs, glint::meta;

struct NativeHealth meta::@Component("Health")
{
    int current, maximum;
}

struct OtherHealth meta::@Component("Health")
{
    float current, maximum;
}

struct Position meta::@Component("game.Position")
{
    float x, y;
}

struct Owned meta::@Component("Owned")
{
    int* destroyed meta::@Ignore;
}

fn Component register_health(World* world) @export("gtest_meta_register_health")
{
    return meta::register_component(world, NativeHealth);
}

fn bool damage_player(Entity player) @export("gtest_ecs_damage_player")
{
    if (try health = player.@get(NativeHealth))
    {
        health.current -= 10;
        return true;
    }
    return false;
}

fn bool typed_access(World* world) @export("gtest_ecs_typed_access")
{
    Entity player = world.spawn();
    if (!register_health(world) || !world.@register_component(Position)) return false;
    if (player.@has(NativeHealth) || player.@ref(NativeHealth).alive()) return false;
    if (@catch(player.@get(NativeHealth)) != ecs::NO_COMPONENT) return false;
    if (!player.@set(NativeHealth, { .current = 100, .maximum = 100 })) return false;
    if (!player.@set(Position, { 10.0, 20.0 })) return false;
    if (!damage_player(player) || !player.@has(NativeHealth)) return false;
    NativeHealth* health = player.@get(NativeHealth) ?? null;
    if (!health || health.current != 90 || health.maximum != 100) return false;
    world.freeze();
    if (!register_health(world) || player.@set(NativeHealth, {})) return false;
    if (!player.@has(NativeHealth) || !player.@remove(Position)) return false;
    return !player.@has(Position) && !player.@remove(Position);
}

fn bool typed_refs(World* world) @export("gtest_ecs_typed_refs")
{
    if (!world.@register_component(Position)) return false;
    Entity first = world.spawn();
    Entity player = world.spawn();
    if (!first.@set(Position, {}) || !player.@set(Position, { 1, 2 })) return false;
    Ref{Position} saved = player.@ref(Position);
    if (!first.@remove(Position)) return false;
    for (int i = 0; i < 32; i++)
    {
        if (!world.spawn().@set(Position, {})) return false;
    }
    Position* moved = saved.resolve() ?? null;
    if (!moved || moved.x != 1 || moved.y != 2) return false;
    Position next = { 3, 4 };
    if (!player.@set(Position, next)) return false;
    Position* replaced = saved.resolve() ?? null;
    if (!replaced || replaced.x != 3 || replaced.y != 4) return false;
    if (!player.@remove(Position) || !player.@set(Position, {})) return false;
    if (saved.alive() || @catch(saved.resolve()) != ecs::STALE_COMPONENT) return false;
    Ref{Position} fresh = player.@ref(Position);
    if (!fresh.alive()) return false;
    player.destroy();
    Entity replacement = world.spawn();
    if (!replacement.@set(Position, {})) return false;
    if (@catch(player.@get(Position)) != ecs::STALE_ENTITY) return false;
    Entity empty = {};
    return !fresh.alive() && inaccessible(player) && inaccessible(empty) && replacement.@has(Position);
}

fn bool typed_identity(World* world) @export("gtest_ecs_typed_identity")
{
    Entity player = world.spawn();
    if (!inaccessible(player) || !register_health(world)) return false;
    if (!player.@set(NativeHealth, { 1, 2 })) return false;
    if (world.@register_component(OtherHealth) || player.@has(OtherHealth)) return false;
    if (player.@set(OtherHealth, {}) || player.@remove(OtherHealth)) return false;
    Ref{OtherHealth} conflict = { player.@ref(NativeHealth).raw };
    if (conflict.alive() || !player.@has(NativeHealth)) return false;
    if (world.find_component("Position") || world.find_component("game.Position")) return false;
    Ref{Position} wrong = { player.@ref(NativeHealth).raw };
    if (wrong.alive() || !inaccessible(player) || !player.@has(NativeHealth)) return false;
    Component wrong_layout = world.register_component_desc({ "game.Position", Position::size, 8, null });
    if (!wrong_layout || !player.set(wrong_layout, null)) return false;
    return inaccessible(player) && !world.@register_component(Position) && player.get(wrong_layout) != null;
}

fn bool typed_assignment(World* world) @export("gtest_ecs_typed_assignment")
{
    int destroyed = 0;
    Entity player = world.spawn();
    defer player.destroy();
    if (!world.@register_component(Owned, &release_owned)) return false;
    if (!player.@set(Owned, { &destroyed })) return false;
    Owned* current = player.@get(Owned) ?? null;
    if (!current || !player.@set(Owned, *current) || destroyed != 0) return false;
    if (!player.@set(Owned, { &destroyed }) || destroyed != 1) return false;
    return player.@remove(Owned) && destroyed == 2;
}

fn void release_owned(void* value) @private
{
    Owned* owned = value;
    (*owned.destroyed)++;
}

fn bool inaccessible(Entity entity) @private
{
    return !entity.@has(Position) && !@ok(entity.@get(Position)) && !entity.@ref(Position).alive()
        && !entity.@set(Position, {}) && !entity.@remove(Position);
}
