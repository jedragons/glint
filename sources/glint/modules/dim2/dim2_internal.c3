module glint::modules::dim2;
import glint::ecs, glint::modules::assets, glint::modules::texture, glint::vfs;

struct AtlasAsset @private
{
    Allocator allocator;
    usz refs;
    Dim2* dim;
    AtlasAsset* next;
    ZString path;
    bool dirty;
    Atlas atlas;
    texture::Asset* texture;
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
}
