module glint::modules::window;
import glint::ecs, glint::runtime, libc;

const String MODULE_NAME = "glint.window";

fn Module descriptor()
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = Module::size,
        .name = MODULE_NAME,
        .bind = &bind,
        .load = &load,
        .unload = &unload,
    };
}

fn void bind(Binder* binder, void* user) @local
{
    binder.@declare(Window, "Window", "window");
}

// Open before graphics modules load, even if the host never starts a VM.
fn bool load(World* world, void* user, char* error, usz size) @local
{
    if (catch reason = world.@bind_singleton(Window))
    {
        if (error && size)
        {
            ZString message = reason == OPEN_FAILED ? "could not open window" : "could not bind window";
            libc::snprintf(error, size, "%s", message);
        }
        return false;
    }
    return true;
}

fn void unload(World* world, void* user) @local
{
    world.remove_context(world.find_context(MODULE_NAME));
}
