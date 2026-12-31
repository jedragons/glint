module glint::modules::math;
import glint::ecs, glint::modules::script, glint::modules::window, glint::runtime;

fn runtime::Module descriptor() @export("gmath_module")
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = runtime::Module::size,
        .name = "glint.math",
        .import_deps = &import_dependencies,
        .load = &load,
    };
}

fn bool import_dependencies(runtime::Modules* modules, World* world, void* user) @local
{
    // Hosts can supply their own VM without loading the window module.
    if (script::lua_service(world))
    {
        return true;
    }

    return runtime::import_module(world.mem(), modules, window::descriptor());
}

fn bool load(World* world, void* user, char* error, usz error_size) @local
{
    script::LuaService* service = script::lua_service(world);
    return service && service.lua && install(world.mem(), service.lua);
}
