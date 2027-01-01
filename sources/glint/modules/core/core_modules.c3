module glint::modules::core;
import glint::ecs, glint::runtime;
import glint::modules::audio, glint::modules::dim2, glint::modules::math, glint::modules::ecs;
import glint::modules::render, glint::modules::script, glint::modules::texture, glint::modules::time;
import glint::modules::input, glint::modules::window;

fn Module descriptor()
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = Module::size,
        .name = "glint.core",
        .import_deps = &import_dependencies,
    };
}

fn bool import_dependencies(Modules* modules, World* world, void* user) @local
{
    // Load in dependency order. Shutdown releases devices before closing the window.
    Module[*] dependencies = {
        script::script_module(), window::descriptor(), glint::modules::ecs::descriptor(), render::descriptor(),
        math::descriptor(), input::descriptor(), time::descriptor(), texture::descriptor(), audio::descriptor(),
        dim2::descriptor(),
    };
    foreach (dependency : dependencies)
    {
        if (!runtime::import_module(world.mem(), modules, dependency))
        {
            return false;
        }
    }
    return true;
}
