module glint::runtime;
import glint::modules::vfs, glint::platform::log;

alias Mount = glint::modules::vfs::Mount;

struct Config
{
    ZString asset_root;
    Mount* mounts;
    usz mount_count;
    // Selects the behavior VM: .js/.mjs for QuickJS, .lua for Lua 5.5, otherwise Luau.
    ZString initial_script;
    Module* modules;
    usz module_count;
    int width;
    int height;
    ZString title;
    int fps;
    bool resizable;
    bool vsync;
    log::Level log_level;
    bool headless;
}
