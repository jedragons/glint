module glint::modules::dim2;
import glint::core, glint::ecs, glint::modules::assets, glint::modules::texture, glint::vfs;
import std::core::mem;

const ZString ATLAS_TYPE = "glint.dim2.atlas";

fn AtlasAsset* load_asset(Allocator* alloc, Dim2* dim, ZString path) @private
{
    return assets::load(alloc, dim.cache, ATLAS_TYPE, path);
}

fn bool cache_load(Allocator* alloc, void* instance, ZString path, void* user) @private
{
    Dim2* dim = user;
    AtlasAsset* asset = instance;
    ZString image = texture_path(alloc, path.str_view());
    if (!image)
    {
        return false;
    }
    defer core::free(alloc, image);
    sz length = path.len() + 1;
    asset.path = (ZString)core::alloc(alloc, (usz)length);
    if (!asset.path)
    {
        return false;
    }
    mem::copy(asset.path, path, length);
    if (read_atlas(alloc, dim.vfs, path, &asset.atlas))
    {
        asset.texture = texture::load(alloc, dim.textures, image);
    }
    ZString native = (ZString)vfs::real_path(alloc, dim.vfs, path);
    defer core::free(alloc, native);
    if (!asset.texture || (native && !assets::watch(alloc, dim.cache, ATLAS_TYPE, path, native)))
    {
        destroy_atlas(alloc, &asset.atlas);
        core::free(alloc, asset.path);
        return false;
    }
    asset.next = dim.assets;
    dim.assets = asset;
    return true;
}

fn void cache_unload(Allocator* alloc, void* instance, void* user) @private
{
    Dim2* dim = user;
    AtlasAsset* asset = instance;
    AtlasAsset** link = &dim.assets;
    while (*link && *link != asset)
    {
        link = &(*link).next;
    }
    if (*link)
    {
        *link = asset.next;
    }
    destroy_atlas(alloc, &asset.atlas);
    core::free(alloc, asset.path);
}

fn bool cache_reload(Allocator* alloc, void* instance, ZString path, void* user) @private
{
    Dim2* dim = user;
    AtlasAsset* asset = instance;
    Atlas next;
    asset.dirty = true;
    if (!read_atlas(alloc, dim.vfs, path, &next))
    {
        return false;
    }
    // A partial edit can remove live names. Validate everything before changing any frame pointers.
    if (!relink(dim, asset, &next, false))
    {
        destroy_atlas(alloc, &next);
        return false;
    }
    relink(dim, asset, &next, true);
    destroy_atlas(alloc, &asset.atlas);
    asset.atlas = next;
    asset.dirty = false;
    return true;
}

fn bool relink(Dim2* dim, AtlasAsset* asset, Atlas* next, bool commit) @local
{
    usz count = dim.world.component_count(dim.sprite);
    for (usz i = 0; i < count; i++)
    {
        Sprite* sprite = dim.world.component_entity(dim.sprite, i).get(dim.sprite);
        if (sprite.asset != asset)
        {
            continue;
        }
        Frame* frame = find_frame(next, sprite.frame.name);
        if (!frame)
        {
            return false;
        }
        if (commit)
        {
            sprite.frame = frame;
        }
    }
    count = dim.world.component_count(dim.animated);
    for (usz i = 0; i < count; i++)
    {
        AnimatedSprite* sprite = dim.world.component_entity(dim.animated, i).get(dim.animated);
        if (sprite.asset != asset)
        {
            continue;
        }
        Animation* animation = find_animation(next, sprite.player.animation.name);
        if (!animation)
        {
            return false;
        }
        if (commit)
        {
            sprite.player.animation = animation;
            if (sprite.player.current_frame >= animation.count)
            {
                sprite.player.current_frame = 0;
                sprite.player.time = 0;
            }
        }
    }
    return true;
}

fn ZString texture_path(Allocator* alloc, String path) @local
{
    sz slash = path.rindex_of_char('/') ?? -1;
    sz dot = path.rindex_of_char('.') ?? -1;
    sz stem = dot > slash ? dot : path.len;
    ZString image = (ZString)core::alloc(alloc, (usz)stem + 5);
    if (image)
    {
        mem::copy(image, path.ptr, stem);
        mem::copy((char*)image + stem, ".png", 5);
    }
    return image;
}

fn bool read_atlas(Allocator* alloc, Vfs* files, ZString path, Atlas* atlas) @local
{
    usz size;
    char* data = vfs::read(alloc, files, path, &size);
    if (!data)
    {
        return false;
    }
    defer core::free(alloc, data);
    return parse_atlas(alloc, data, size, atlas);
}
