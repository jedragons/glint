module glint::modules::dim2;
import glint::core, glint::json;
import std::core::mem;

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

<* Parse into empty storage. On failure release partial allocations and clear the output. *>
fn bool parse_atlas(Allocator* alloc, char* data, usz length, Atlas* out) @export("gdim2_atlas_parse")
{
    if (!out)
    {
        return false;
    }
    *out = {};
    Value* root = data ? json::parse(alloc, data, length, null) : null;
    if (!root)
    {
        return false;
    }
    defer json::free_value(alloc, root);
    if (root.type != OBJECT || !read_frames(alloc, out, json::get(root, "frames")) ||
        !read_animations(alloc, out, json::get(root, "animations")))
    {
        destroy_atlas(alloc, out);
        return false;
    }
    return true;
}

fn void destroy_atlas(Allocator* alloc, Atlas* atlas) @export("gdim2_atlas_destroy")
{
    if (!atlas)
    {
        return;
    }
    for (usz i = 0; i < atlas.frame_count; i++)
    {
        core::free(alloc, atlas.frames[i].name);
    }
    for (usz i = 0; i < atlas.animation_count; i++)
    {
        core::free(alloc, atlas.animations[i].name);
        core::free(alloc, atlas.animations[i].frames);
    }
    core::free(alloc, atlas.frames);
    core::free(alloc, atlas.animations);
    *atlas = {};
}

fn Frame* find_frame(Atlas* atlas, ZString name) @export("gdim2_atlas_frame")
{
    if (atlas && name)
    {
        for (usz i = 0; i < atlas.frame_count; i++)
        {
            if (atlas.frames[i].name && atlas.frames[i].name == name)
            {
                return &atlas.frames[i];
            }
        }
    }
    return null;
}

fn Animation* find_animation(Atlas* atlas, ZString name) @export("gdim2_atlas_animation")
{
    if (atlas && name)
    {
        for (usz i = 0; i < atlas.animation_count; i++)
        {
            if (atlas.animations[i].name && atlas.animations[i].name == name)
            {
                return &atlas.animations[i];
            }
        }
    }
    return null;
}

fn Player new_player(Atlas* atlas, Animation* animation) @export("gdim2_atlas_AnimationPlayer_new")
{
    return { .atlas = atlas, .animation = animation };
}

fn Frame* player_frame(Player* player) @export("gdim2_atlas_AnimationPlayer_frame")
{
    if (!player || !player.atlas || !player.animation || player.current_frame >= player.animation.count)
    {
        return null;
    }
    usz index = player.animation.frames[player.current_frame];
    return index < player.atlas.frame_count ? &player.atlas.frames[index] : null;
}

fn void player_update(Player* player, float dt) @export("gdim2_atlas_AnimationPlayer_update")
{
    Frame* frame = player_frame(player);
    if (!frame)
    {
        return;
    }
    player.time += dt;
    if (player.time > frame.duration)
    {
        player.time = 0;
        player.current_frame = (player.current_frame + 1) % player.animation.count;
    }
}

fn ZString copy_name(Allocator* alloc, char* name, usz length) @local
{
    if (!name || length >= (usz)sz::max || ((ZString)name).len() != (sz)length)
    {
        return null;
    }
    ZString copy = (ZString)core::alloc(alloc, length + 1);
    if (copy)
    {
        mem::copy(copy, name, (sz)length + 1);
    }
    return copy;
}

fn bool read_number(Value* frame, ZString key, float* out) @local
{
    Value* value = json::get(frame, key);
    if (!value)
    {
        return true;
    }
    if (value.type != NUMBER)
    {
        return false;
    }
    double n = value.as.number;
    if (!(n >= 0 && n <= uint::max) || (double)(uint)n != n)
    {
        return false;
    }
    *out = (float)n;
    return true;
}

fn bool read_frames(Allocator* alloc, Atlas* atlas, Value* frames) @local
{
    if (!frames || frames.type != OBJECT || !frames.as.children.length)
    {
        return !frames || frames.type == OBJECT;
    }
    atlas.frames = core::calloc(alloc, frames.as.children.length, Frame::size);
    if (!atlas.frames)
    {
        return false;
    }
    for (Value* item = frames.as.children.first; item; item = item.next)
    {
        if (item.type != OBJECT || find_frame(atlas, (ZString)item.key))
        {
            return false;
        }
        Frame* frame = &atlas.frames[atlas.frame_count];
        atlas.frame_count += 1;
        frame.name = copy_name(alloc, item.key, item.key_length);
        if (!frame.name || !read_number(item, "x", &frame.x) || !read_number(item, "y", &frame.y) ||
            !read_number(item, "w", &frame.width) || !read_number(item, "h", &frame.height) ||
            !read_number(item, "duration", &frame.duration))
        {
            return false;
        }
        frame.duration *= 0.001f;
    }
    return true;
}

fn bool read_animations(Allocator* alloc, Atlas* atlas, Value* animations) @local
{
    if (!animations || animations.type != OBJECT || !animations.as.children.length)
    {
        return !animations || animations.type == OBJECT;
    }
    atlas.animations = core::calloc(alloc, animations.as.children.length, Animation::size);
    if (!atlas.animations)
    {
        return false;
    }
    for (Value* item = animations.as.children.first; item; item = item.next)
    {
        if (item.type != ARRAY || find_animation(atlas, (ZString)item.key))
        {
            return false;
        }
        Animation* animation = &atlas.animations[atlas.animation_count];
        atlas.animation_count += 1;
        animation.name = copy_name(alloc, item.key, item.key_length);
        if (!animation.name)
        {
            return false;
        }
        if (!item.as.children.length)
        {
            continue;
        }
        animation.frames = core::calloc(alloc, item.as.children.length, usz::size);
        if (!animation.frames)
        {
            return false;
        }
        for (Value* ref = item.as.children.first; ref; ref = ref.next)
        {
            if (ref.type != STRING || ((ZString)ref.as.string.data).len() != (sz)ref.as.string.length)
            {
                return false;
            }
            Frame* frame = find_frame(atlas, (ZString)ref.as.string.data);
            if (!frame)
            {
                return false;
            }
            animation.frames[animation.count] = (usz)(frame - atlas.frames);
            animation.count += 1;
        }
    }
    return true;
}
