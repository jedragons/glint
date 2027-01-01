module glint::modules::input;
import glint::ecs;
import glint::modules::math;
import glint::runtime;

const String MODULE_NAME = "glint.input";

fn Module descriptor()
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = Module::size,
        .name = MODULE_NAME,
        .import_deps = &import_dependencies,
        .bind = &bind,
        .load = &load,
        .unload = &unload,
    };
}

fn bool import_dependencies(Modules* modules, World* world, void* user) @local
{
    return runtime::import_module(world.mem(), modules, math::descriptor());
}

fn void bind(Binder* binder, void* user) @local
{
    binder.@declare(KeyboardKey);
    binder.@declare(MouseButton);
    binder.@declare(GamepadButton);
    binder.@declare(GamepadAxis);
    binder.@declare(Gesture);
    binder.@declare(MouseCursor);
    binder.@declare(Keyboard);
    binder.@declare(Mouse);
    binder.@declare(Gamepad);
    binder.@declare(Touch);
    binder.@declare(Cursor);
    binder.@declare(Input, "Input", "input");
}

fn bool load(World* world, void* user, char* error, usz size) @local
{
    return @ok(world.@bind_singleton(Input));
}

fn void unload(World* world, void* user) @local
{
    world.remove_context(world.find_context(MODULE_NAME));
}
