module glint::modules::dim2;
import glint::ecs, glint::runtime, glint::vfs;
import glint::modules::assets, glint::modules::math, glint::modules::script, glint::modules::texture;
import glint::modules::time, glint::modules::vfs, glint::modules::window;

const ZString MODULE_NAME = "glint.dim2";

struct Host
{
    Vfs* vfs;
    Cache* assets;
    Runtime* script;
    float* delta_time;
    bool enabled;
}

struct Service
{
    Dim2* instance;
    float* delta_time;
}

fn Module descriptor() @export("gdim2_module")
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = Module::size,
        .name = MODULE_NAME,
        .import_deps = &import_dependencies,
        .load = &load,
        .unload = &unload,
        .can_unload = &can_unload,
        .update = &update_service,
        .render = &render_service,
        .update_order = 1,
        .render_order = -1,
    };
}

fn bool import_dependencies(Modules* modules, World* world, void* user) @local
{
    return runtime::import_module(world.mem(), modules, script::script_module()) &&
        runtime::import_module(world.mem(), modules, window::descriptor()) &&
        runtime::import_module(world.mem(), modules, texture::descriptor()) &&
        runtime::import_module(world.mem(), modules, math::descriptor());
}

fn bool load(World* world, void* user, char* error, usz size) @local
{
    Component id = world.register_context("gdim2_Service", Service::size, null);
    if (!id || world.get_context(id))
    {
        return false;
    }
    script::Service* scripts = world.get_context(world.find_context("gscript_Service"));
    if (!scripts || !scripts.rt)
    {
        return false;
    }

    Host* host = world.get_context(world.find_context("gdim2_Host"));
    Host configured;
    if (!host)
    {
        Config* config = world.get_context(world.find_context("glint_Config"));
        glint::modules::vfs::Service* files = world.get_context(world.find_context("gvfsmod_Service"));
        if (!config || !files)
        {
            return false;
        }
        configured = {
            .vfs = files.vfs,
            .script = scripts.rt,
            .enabled = !config.headless,
        };
        host = &configured;
    }
    if (!host.vfs || host.script != scripts.rt)
    {
        return false;
    }

    Service service = { .delta_time = host.delta_time };
    if (host.enabled)
    {
        assets::Service* assets = world.get_context(world.find_context("gasset_Service"));
        Cache* cache = host.assets ? host.assets : (assets ? assets.cache : null);
        service.instance = new_dim2(world, host.vfs, cache);
        if (!service.instance)
        {
            return false;
        }
        if (!install(world.mem(), service.instance, host.script.lua))
        {
            destroy(world.mem(), service.instance);
            return false;
        }
    }
    if (world.set_context(id, &service))
    {
        return true;
    }
    if (service.instance)
    {
        destroy(world.mem(), service.instance);
    }
    return false;
}

fn bool can_unload(World* world, void* user) @local
{
    Service* service = get_service(world);
    return !service || !service.instance || !busy(service.instance);
}

fn void unload(World* world, void* user) @local
{
    Service* service = get_service(world);
    if (service && (!service.instance || destroy(world.mem(), service.instance)))
    {
        world.remove_context(world.find_context("gdim2_Service"));
    }
}

fn bool update_service(World* world, void* user, char* error, usz size) @local
{
    Service* service = get_service(world);
    if (service && service.instance)
    {
        float delta = service.delta_time ? *service.delta_time : time::frame_delta(world);
        update(world.mem(), service.instance, delta);
    }
    return true;
}

fn bool render_service(World* world, void* user, char* error, usz size) @local
{
    Service* service = get_service(world);
    if (service && service.instance)
    {
        render(service.instance);
    }
    return true;
}

fn Service* get_service(World* world) @local => world.get_context(world.find_context("gdim2_Service"));
