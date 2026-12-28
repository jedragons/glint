module glint::modules::dim2;
import glint::ecs, glint::modules::assets, glint::modules::texture, glint::vfs;

struct AtlasAsset @private
{
    AtlasAsset* next;
    ZString path;
    bool dirty;
    Atlas atlas;
    texture::Asset* texture;
}

struct Sprite @private
{
    AtlasAsset* asset;
    Frame* frame;
}

struct AnimatedSprite @private
{
    AtlasAsset* asset;
    Player player;
}

struct Dim2
{
    World* world;
    Vfs* vfs;
    Component transform;
    Component sprite;
    Component animated;
    AtlasAsset* assets;
    Cache* cache;
    bool owns_cache;
    Assets* textures;
    bool owns_textures;
    Bindings* bindings;
}

extern fn AtlasAsset* load_asset(Allocator* alloc, Dim2* dim2, ZString path) @private @cname("gdim2__load_asset");
