module glint::modules::window;
import glint::platform::log, glint::runtime;

const ZString MODULE_NAME = "glint.window";

alias FrameTimeFn = fn float(void* user);

struct Host
{
    FrameTimeFn frame_time;
    void* user;
    bool create_window;
    int width;
    int height;
    int fps;
    ZString title;
    bool vsync;
    bool resizable;
    log::Level log_level;
}

struct Service
{
    bool open;
    bool owns_lua_context;
    bool owns_time_context;
}

extern fn Module descriptor() @cname("gwindow_module");
