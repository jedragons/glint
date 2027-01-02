module glint::modules::dim2;
import glint::core, glint::ecs, glint::math, glint::vfs, luau;
import glint::modules::assets, glint::modules::render, glint::modules::texture;

struct Transform
{
    Vec2 position;
    Vec2 scale;
    Vec2 origin;
    float rotation luau::@Field;
}

fn Dim2* new_dim2(World* world, Vfs* vfs, Cache* cache) @export("gdim2_new")
{
    if (!world || !vfs)
    {
        return null;
    }
    Allocator* alloc = world.mem();
    Dim2* dim = core::calloc(alloc, 1, Dim2::size);
    if (!dim)
    {
        return null;
    }
    dim.world = world;
    dim.vfs = vfs;
    dim.bindings = new_bindings(alloc, dim);
    if (!dim.bindings)
    {
        core::free(alloc, dim);
        return null;
    }
    dim.owns_cache = !cache;
    dim.cache = cache ? cache : assets::create(alloc);
    texture::Service* service = world.get_context(world.find_context("gtexture_Service"));
    if (service)
    {
        if (texture::matches(service.assets, dim.cache, vfs))
        {
            dim.textures = service.assets;
        }
    }
    else if (dim.cache)
    {
        dim.textures = texture::create(alloc, dim.cache, vfs);
        dim.owns_textures = dim.textures != null;
    }

    dim.transform = world.register_component("gdim2_Transform2D", Transform::size, null);
    dim.sprite = world.register_component("gdim2__Sprite", Sprite::size, null);
    dim.animated = world.register_component("gdim2__AnimatedSprite", AnimatedSprite::size, null);
    if (!dim.transform || !dim.sprite || !dim.animated || !dim.cache || !dim.textures ||
        !assets::register(alloc, dim.cache, ATLAS_TYPE, AtlasAsset::size, &cache_load, &cache_reload, &cache_unload, dim))
    {
        release(alloc, dim);
        return null;
    }
    return dim;
}

fn bool destroy(Allocator* alloc, Dim2* dim) @export("gdim2_destroy")
{
    if (!dim)
    {
        return true;
    }
    // Keep the entire instance intact until the active cache callback or poll has returned.
    if (!assets::unregister(alloc, dim.cache, ATLAS_TYPE))
    {
        return false;
    }
    remove_all(dim.world, dim.sprite);
    remove_all(dim.world, dim.animated);
    release(alloc, dim);
    return true;
}

fn bool busy(Dim2* dim) @export("gdim2_busy") => dim && assets::busy(dim.cache);

fn void update(Allocator* alloc, Dim2* dim, float delta) @export("gdim2_update")
{
    if (!dim)
    {
        return;
    }
    if (dim.owns_cache)
    {
        assets::poll(alloc, dim.cache);
    }
    for (AtlasAsset* asset = dim.assets; asset; asset = asset.next)
    {
        if (asset.dirty)
        {
            assets::reload(alloc, dim.cache, ATLAS_TYPE, asset.path);
        }
    }
    usz count = dim.world.component_count(dim.animated);
    for (usz i = 0; i < count; i++)
    {
        AnimatedSprite* sprite = dim.world.component_entity(dim.animated, i).get(dim.animated);
        player_update(&sprite.player, delta);
    }
}

fn void render(Dim2* dim) @export("gdim2_render")
{
    if (!dim)
    {
        return;
    }
    usz count = dim.world.component_count(dim.sprite);
    for (usz i = 0; i < count; i++)
    {
        Entity entity = dim.world.component_entity(dim.sprite, i);
        Sprite* sprite = entity.get(dim.sprite);
        draw_frame(sprite.asset, sprite.frame, entity.get(dim.transform));
    }
    count = dim.world.component_count(dim.animated);
    for (usz i = 0; i < count; i++)
    {
        Entity entity = dim.world.component_entity(dim.animated, i);
        AnimatedSprite* sprite = entity.get(dim.animated);
        draw_frame(sprite.asset, player_frame(&sprite.player), entity.get(dim.transform));
    }
}

fn void remove_all(World* world, Component type) @local
{
    while (world.component_count(type))
    {
        world.component_entity(type, 0).remove(type);
    }
}

fn void release(Allocator* alloc, Dim2* dim) @local
{
    if (dim.owns_textures)
    {
        texture::destroy(alloc, dim.textures);
    }
    if (dim.owns_cache)
    {
        assets::destroy(alloc, dim.cache);
    }
    destroy_bindings(dim.bindings);
    core::free(alloc, dim);
}

fn void draw_frame(AtlasAsset* asset, Frame* frame, Transform* transform) @local
{
    if (!frame || !transform)
    {
        return;
    }
    render::draw_texture_params(asset.texture.texture, {
        .source = { frame.x, frame.y, frame.width, frame.height },
        .dest = { transform.position.x, transform.position.y,
            frame.width * transform.scale.x, frame.height * transform.scale.y },
        .origin = transform.origin,
        .rotation = transform.rotation,
        .tint = { 255, 255, 255, 255 },
    });
}
