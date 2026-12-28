module glint::modules::dim2;
import glint::modules::assets, glint::modules::script, glint::runtime, glint::vfs;

const ZString MODULE_NAME = "glint.dim2";

struct Host
{
    Vfs* vfs;
    Cache* assets;
    Runtime* script;
    float* delta_time;
    bool enabled;
}

struct Service
{
    Dim2* instance;
    float* delta_time;
}

extern fn Module descriptor() @cname("gdim2_module");
