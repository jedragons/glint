module glint::modules::catalog;
import glint::runtime;
import glint::modules::assets, glint::modules::audio, glint::modules::core, glint::modules::dim2;
import glint::modules::math, glint::modules::names, glint::modules::render, glint::modules::script;
import glint::modules::texture, glint::modules::time, glint::modules::vfs, glint::modules::window;

<*
 Shared by engine startup and offline export. When migrating a module,
 replace its null entry with the address of its declaration hook.
 Descriptor factories must not initialize runtime services.
*>
fn Builtins builtins()
{
    return {
        { assets::descriptor(), null },
        { audio::descriptor(), null },
        { core::descriptor(), null },
        { dim2::descriptor(), null },
        { math::descriptor(), null },
        { names::descriptor(), null },
        { render::descriptor(), null },
        { script::script_module(), null },
        { texture::descriptor(), null },
        { time::descriptor(), null },
        { vfs::descriptor(), null },
        { window::descriptor(), null },
    };
}

alias Builtins = ModuleBinding[12];
