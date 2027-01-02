module glint::modules::script;
import glint::ecs, glint::modules::assets, glint::modules::vfs, glint::runtime;

struct Service
{
    Runtime* rt;
    Behaviors* behaviors;
    bool module_owned;
    bool host_updates;
}

<* Return the script module by value, matching GMOD_INIT in runtime/modules.h. *>
fn runtime::Module script_module() @export("gscript_module")
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = runtime::Module::size,
        .name = "glint.script",
        .bind = &bind,
        .import_deps = &import_assets,
        .load = &load_service,
        .start = &start_service,
        .update = &update_service,
        .unload = &unload_service,
    };
}

fn void bind(Binder* binder, void* user) @local
{
    binder.@declare(Behavior);
    binder.@declare(Log, "Log", "log");
}

fn bool import_assets(runtime::Modules* modules, World* world, void* user) @local
{
    if (!runtime::import_module(world.mem(), modules, assets::descriptor()))
    {
        return false;
    }
    // Borrowed only during this manager's start hook, after all imports and loads.
    Component id = world.register_context("gscript_ModuleSource", runtime::Modules*::size, null);
    return id && world.set_context(id, &modules) != null;
}

<* Reuse a host-provided service. Otherwise publish the runtime only after all initialization succeeds. *>
fn bool load_service(World* world, void* user, char* error, usz size) @local
{
    Component id        = world.register_context("gscript_Service", Service::size, null);
    Component vfs_id    = world.register_context("gvfsmod_Service", glint::modules::vfs::Service::size, null);
    Component assets_id = world.register_context("gasset_Service", assets::Service::size, null);
    if (!id || !vfs_id || !assets_id)
    {
        return false;
    }
    glint::modules::vfs::Service* vfs = world.get_context(vfs_id);
    assets::Service* asset_svc        = world.get_context(assets_id);
    if (!vfs || !vfs.vfs || !asset_svc || !asset_svc.cache)
    {
        return false;
    }
    Service* existing = world.get_context(id);
    if (existing)
    {
        return existing.rt != null && existing.behaviors != null;
    }

    Allocator* allocator = world.mem();
    Config* config = world.get_context(world.find_context("glint_Config"));
    Language language = language_for(config ? config.initial_script : null);
    Service service = { .rt = new_runtime(allocator, language), .module_owned = true };
    if (!service.rt)
    {
        return false;
    }
    if (bind_world(service.rt, world))
    {
        service.behaviors = new_behavior(service.rt, world, vfs.vfs, asset_svc.cache);
        if (service.behaviors && world.set_context(id, &service))
        {
            return true;
        }
        behavior_destroy(allocator, service.behaviors);
    }
    destroy_runtime(allocator, service.rt);
    return false;
}

fn bool start_service(World* world, void* user, char* error, usz size) @local
{
    Service* service = world.get_context(world.find_context("gscript_Service"));
    runtime::Modules** source = world.get_context(world.find_context("gscript_ModuleSource"));
    runtime::Config* config = world.get_context(world.find_context("glint_Config"));
    ZString path = config ? config.initial_script : null;
    if (path && service && service.rt.language != language_for(path))
    {
        fail(service.rt, "entry script does not match the host runtime");
        take_error(service.rt, error, size);
        return false;
    }
    if (source && service && !install_modules(service.rt, *source))
    {
        take_error(service.rt, error, size);
        return false;
    }
    if (!path)
    {
        return true;
    }
    if (!service || !service.behaviors)
    {
        return false;
    }
    Entity entity = world.spawn();
    if (!entity.id)
    {
        return false;
    }
    if (behavior_attach(service.behaviors, entity, path))
    {
        return true;
    }
    take_error(service.rt, error, size);
    entity.destroy();
    return false;
}

fn bool update_service(World* world, void* user, char* error, usz size) @local
{
    Service* service = world.get_context(world.find_context("gscript_Service"));
    if (!service || !service.module_owned || service.host_updates) return true;
    if (update(world.mem(), service.behaviors, false)) return true;
    take_error(service.rt, error, size);
    return false;
}

<* Release the manager and its registry references before closing the VM. *>
fn void unload_service(World* world, void* user) @local
{
    Component id     = world.find_context("gscript_Service");
    Service* service = world.get_context(id);
    if (!service || !service.module_owned) return;
    if (!behavior_destroy(world.mem(), service.behaviors)) return;
    destroy_runtime(world.mem(), service.rt);
    world.remove_context(id);
}
