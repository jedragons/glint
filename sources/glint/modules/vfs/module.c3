module glint::modules::vfs;
import glint::runtime, glint::vfs;

const ZString MODULE_NAME = "glint.vfs";

struct Mount
{
    ZString point;
    ZString root;
}

struct Host
{
    ZString asset_root;
    Mount* mounts;
    usz mount_count;
}

struct Service
{
    Vfs* vfs;
    bool module_owned;
}

extern fn Module descriptor() @cname("gvfsmod_module");
