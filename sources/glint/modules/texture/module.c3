module glint::modules::texture;
import glint::runtime;

const ZString MODULE_NAME = "glint.texture";

struct Service
{
    Assets* assets;
    bool module_owned;
}

extern fn Module descriptor() @cname("gtexture_module");
