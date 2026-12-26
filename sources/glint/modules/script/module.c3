module glint::modules::script;
import glint::ecs;

// C ABI of gmod_Module and the world contexts used by the script module.
typedef Modules = void;
alias ImportFn = fn bool(Modules* modules, World* world, void* user);
alias RunFn = fn bool(World* world, void* user, char* error, usz size);
alias HookFn = fn void(World* world, void* user);
alias CanUnloadFn = fn bool(World* world, void* user);

struct ModuleConfig
{
    void* entries;
    usz count;
}

struct Module
{
    uint abi_version;
    uint struct_size;
    ZString name;
    void* user;
    ImportFn import_deps;
    RunFn load;
    RunFn start;
    HookFn unload;
    RunFn update;
    RunFn render;
    int update_order;
    int render_order;
    ModuleConfig config;
    CanUnloadFn can_unload;
}

struct Service
{
    Runtime* rt;
    Behaviors* behaviors;
    bool module_owned;
    bool host_updates;
}

struct VfsService @private
{
    Vfs* vfs;
    bool module_owned;
}

struct AssetService @private
{
    Cache* cache;
    bool module_owned;
    bool host_polls;
}

// Only the prefix through initial_script is read, and only during startup.
struct ConfigPrefix @private
{
    ZString asset_root;
    void* mounts;
    usz mount_count;
    ZString initial_script;
}

extern fn Module asset_module() @local @cname("gasset_module");
extern fn bool import_module(Allocator* allocator, Modules* modules, Module descriptor) @local @cname("gmod_Modules_import");

<* Return the script module by value, matching GMOD_INIT in runtime/modules.h. *>
fn Module script_module() @export("gscript_module")
{
    return {
        .abi_version = 5, .struct_size = Module::size, .name = "glint.script", .import_deps = &import_assets, .load = &load_service,
        .start = &start_service, .update = &update_service, .unload = &unload_service
    };
}

fn bool import_assets(Modules* modules, World* world, void* user) @local
{
    return import_module(world.mem(), modules, asset_module());
}

<* Reuse a host-provided service. Otherwise publish the runtime only after all initialization succeeds. *>
fn bool load_service(World* world, void* user, char* error, usz size) @local
{
    Component id        = world.register_context("gscript_Service", Service::size, null);
    Component vfs_id    = world.register_context("gvfsmod_Service", VfsService::size, null);
    Component assets_id = world.register_context("gasset_Service", AssetService::size, null);
    if (!id || !vfs_id || !assets_id) return false;
    VfsService* vfs      = world.get_context(vfs_id);
    AssetService* assets = world.get_context(assets_id);
    if (!vfs || !vfs.vfs || !assets || !assets.cache) return false;
    Service* existing = world.get_context(id);
    if (existing) return existing.rt != null && existing.behaviors != null;

    Allocator* allocator = world.mem();
    Service service      = { .rt = new_runtime(allocator), .module_owned = true };
    if (!service.rt) return false;
    if (bind_world(service.rt, world))
    {
        service.behaviors = new_behavior(service.rt, world, vfs.vfs, assets.cache);
        if (service.behaviors && world.set_context(id, &service)) return true;
        behavior_destroy(allocator, service.behaviors);
    }
    destroy_runtime(allocator, service.rt);
    return false;
}

fn bool start_service(World* world, void* user, char* error, usz size) @local
{
    ConfigPrefix* config = world.get_context(world.find_context("glint_Config"));
    if (!config || !config.initial_script) return true;
    Service* service = world.get_context(world.find_context("gscript_Service"));
    if (!service || !service.behaviors) return false;
    Entity entity = world.spawn();
    if (!entity.id) return false;
    if (behavior_attach(service.behaviors, entity, config.initial_script)) return true;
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
