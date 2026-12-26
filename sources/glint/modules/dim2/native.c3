module glint::modules::dim2;
import glint::ecs, glint::modules::types;

// C layouts from dim2.h, dim2_internal.h and atlas.h. Unused services stay opaque.
struct Dim2 @private
{
    World* world;
    void* vfs;
    Component transform, sprite, animated;
    AtlasAsset* assets;
    void* cache;
    bool owns_cache;
    void* textures;
    bool owns_textures;
    Bindings* bindings;
}

struct Transform @private
{
    Vec2 position, scale, origin;
    float rotation;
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

struct AtlasAsset @private
{
    AtlasAsset* next;
    ZString path;
    bool dirty;
    Atlas atlas;
    void* texture;
}

struct Atlas @private
{
    Frame* frames;
    usz frame_count;
    Animation* animations;
    usz animation_count;
}

struct Frame @private
{
    ZString name;
    float x, y, width, height, duration;
}

struct Animation @private
{
    ZString name;
    usz* frames;
    usz count;
}

struct Player @private
{
    Atlas* atlas;
    Animation* animation;
    usz current_frame;
    float time;
}

extern fn AtlasAsset* load_asset(Allocator* allocator, Dim2* dim, ZString path) @private @cname("gdim2__load_asset");
extern fn Frame* find_frame(Atlas* atlas, ZString name) @private @cname("gdim2_atlas_frame");
extern fn Animation* find_animation(Atlas* atlas, ZString name) @private @cname("gdim2_atlas_animation");
extern fn Player new_player(Atlas* atlas, Animation* animation) @private @cname("gdim2_atlas_AnimationPlayer_new");
