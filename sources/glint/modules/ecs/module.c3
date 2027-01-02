module glint::modules::ecs;
import glint::ecs, glint::meta, glint::modules::names, glint::runtime;

fn Module descriptor()
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = Module::size,
        .name = "glint.ecs",
        .import_deps = &import_names,
        .bind = &bind,
    };
}

fn bool import_names(Modules* modules, World* world, void* user) @local
{
    return runtime::import_module(world.mem(), modules, names::descriptor());
}

fn void bind(Binder* binder, void* user) @local
{
    binder.@declare(Ecs, "Ecs", "ecs");
    binder.@declare(Entity);
}

typedef Ecs meta::@Singleton("glint.ecs") = meta::Stateless;

faultdef SPAWN_FAILED;

fn Entity? Ecs.spawn(self, CallContext context) meta::@Method
{
    Entity entity = context.world.spawn();
    if (!entity.id) return SPAWN_FAILED~;
    return entity;
}
