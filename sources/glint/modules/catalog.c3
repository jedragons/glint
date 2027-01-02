module glint::modules::catalog;
import glint::runtime;
import glint::modules::assets, glint::modules::audio, glint::modules::core, glint::modules::dim2;
import glint::modules::math, glint::modules::names, glint::modules::render, glint::modules::script;
import glint::modules::texture, glint::modules::time, glint::modules::vfs, glint::modules::window;
import glint::modules::input, glint::modules::ecs;

<*
 Built-in descriptors for offline export. Game startup uses the modules the
 game actually imports. Descriptor factories must not initialize services.
*>
fn Builtins builtins()
{
    return {
        assets::descriptor(),
        audio::descriptor(),
        core::descriptor(),
        dim2::descriptor(),
        ecs::descriptor(),
        input::descriptor(),
        math::descriptor(),
        names::descriptor(),
        render::descriptor(),
        script::script_module(),
        texture::descriptor(),
        time::descriptor(),
        vfs::descriptor(),
        window::descriptor(),
    };
}

alias Builtins = runtime::Module[14];
