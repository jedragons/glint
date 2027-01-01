module glint::tests::behaviors;
import glint::ecs, glint::modules::script;

<* Standalone managers outlive a clear, including the world's context values. *>
fn bool after_clear(World* world) @export("gtest_behavior_after_clear")
{
    world.clear();
    Entity entity = world.spawn();
    defer entity.destroy();
    Behavior value;
    if (catch value.init("/glint-native-destroy.lua")) return false;
    if (!entity.@set(Behavior, value))
    {
        value.destroy();
        return false;
    }

    Ref{Behavior} ref = entity.@ref(Behavior);
    Behavior* stored = ref.resolve() ?? null;
    if (!stored || !stored.asset) return false;
    Behavior missing;
    if (catch missing.init("/missing.luau")) return false;
    if (entity.@set(Behavior, missing)) return false;
    missing.destroy();
    return ref.raw.resolve() == stored && entity.@remove(Behavior) && !ref.alive();
}
