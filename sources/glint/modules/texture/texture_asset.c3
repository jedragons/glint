module glint::modules::texture;
import glint::modules::assets, glint::modules::render, glint::vfs;

typedef Assets = void;

struct Asset
{
    Texture texture;
}

const ZString ASSET_TYPE = "glint.texture";

extern fn Assets* create(Allocator* alloc, Cache* cache, Vfs* vfs) @cname("gtexture_new");
extern fn bool destroy(Allocator* alloc, Assets* assets) @cname("gtexture_destroy");
extern fn Asset* load(Allocator* alloc, Assets* assets, ZString path) @cname("gtexture_load");
extern fn bool matches(Assets* assets, Cache* cache, Vfs* vfs) @cname("gtexture_matches");
