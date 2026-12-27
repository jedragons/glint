module glint::modules::assets;
import glint::runtime;

const ZString MODULE_NAME = "glint.assets";

struct Service
{
    Cache* cache;
    bool module_owned;
    bool host_polls;
}

extern fn Module descriptor() @cname("gasset_module");
