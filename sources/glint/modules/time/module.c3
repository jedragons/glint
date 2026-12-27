module glint::modules::time;
import glint::runtime;

alias FrameTimeFn = fn float(void* user);

struct Host
{
    FrameTimeFn frame_time;
    void* user;
}

extern fn Module descriptor() @cname("gtime_module");
