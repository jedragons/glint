module glint::modules::dim2;

struct Frame
{
    ZString name;
    float x;
    float y;
    float width;
    float height;
    float duration;
}

struct Animation
{
    ZString name;
    usz* frames;
    usz count;
}

struct Atlas
{
    Frame* frames;
    usz frame_count;
    Animation* animations;
    usz animation_count;
}

struct Player
{
    Atlas* atlas;
    Animation* animation;
    usz current_frame;
    float time;
}

extern fn bool parse_atlas(Allocator* alloc, char* json, usz length, Atlas* out) @cname("gdim2_atlas_parse");
extern fn void destroy_atlas(Allocator* alloc, Atlas* atlas) @cname("gdim2_atlas_destroy");
extern fn Frame* find_frame(Atlas* atlas, ZString name) @cname("gdim2_atlas_frame");
extern fn Animation* find_animation(Atlas* atlas, ZString name) @cname("gdim2_atlas_animation");
extern fn Player new_player(Atlas* atlas, Animation* animation) @cname("gdim2_atlas_AnimationPlayer_new");
extern fn Frame* player_frame(Player* player) @cname("gdim2_atlas_AnimationPlayer_frame");
extern fn void player_update(Player* player, float dt) @cname("gdim2_atlas_AnimationPlayer_update");
