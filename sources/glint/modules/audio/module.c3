module glint::modules::audio;
import glint::runtime;

struct Service
{
    Device device;
    bool module_owned;
}

extern fn Module descriptor() @cname("gaudio_module");
