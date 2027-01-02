module glint::tests::sprites;
import glint::core, glint::ecs, glint::modules::dim2, glint::modules::ecs, glint::modules::math;
import glint::modules::assets, glint::modules::render, glint::modules::script, glint::modules::texture;
import glint::modules::vfs, glint::runtime, glint::tests::allocator, glint::vfs;
import std::core::mem, std::io, std::io::file;

faultdef FAILED;

struct Recorder
{
    TextureDrawParams[4] draws;
    usz count;
    int loads;
    int unloads;
    bool invalid;
}

Recorder recorder @local;

struct Callback
{
    Modules* modules;
    Dim2* instance;
}

const String FIRST @local = `{"frames":{"f":{"x":1,"w":4,"h":5}},"animations":{"a":["f"]}}`;
const String SECOND @local = `{"frames":{"f":{"x":17,"w":4,"h":5}},"animations":{"a":["f"]}}`;
const String OTHER @local = `{"frames":{"other":{"x":3,"w":4,"h":5}},"animations":{}}`;
const String MOTION @local = `{
    "frames":{"first":{"x":4,"duration":150},"second":{"x":8,"duration":300}},
    "animations":{"walk":["first","second"]}
}`;

fn int run(ZString root, ZString cache) @export("gtest_dim2_bindings")
{
    bool shared = cache.str_view() == "shared";
    foreach (path : (ZString[]){ "/game.luau", "/game.lua", "/game.js", null })
    {
        Allocations counts;
        Allocator* alloc = allocator::new_test_allocator(&counts);
        bool ok = @ok(exercise(alloc, path ? root : ".", path, shared));
        if (allocator::free_test_allocator(alloc) || !ok)
        {
            io::eprintfn("dim2 failed for %s", path ? path.str_view() : "component and reload tests");
            return 1;
        }
    }
    return 0;
}

fn Texture load_texture(ZString type, void* bytes, usz size) @export("gtest_dim2_load")
{
    if (!type || type.str_view() != ".png" || !bytes || !size)
    {
        recorder.invalid = true;
        return {};
    }
    recorder.loads += 1;
    return { .id = (uint)recorder.loads, .width = 64, .height = 16, .mipmaps = 1, .format = 7 };
}

fn void unload_texture(Texture image) @export("gtest_dim2_unload")
{
    if (!image.id)
    {
        recorder.invalid = true;
    }
    recorder.unloads += 1;
}

fn void draw(Texture image, TextureDrawParams params) @export("gtest_dim2_draw")
{
    if (!image.id || params.origin.x != 0 || params.origin.y != 0 || params.rotation != 0 ||
        params.tint.a != 255 || recorder.count == recorder.draws.len)
    {
        recorder.invalid = true;
        return;
    }
    recorder.draws[recorder.count] = params;
    recorder.count += 1;
}

fn void? exercise(Allocator* alloc, ZString root, ZString path, bool shared) @local
{
    recorder = {};
    World* world = glint::ecs::new_world(alloc);
    check(world != null, "create world")!;
    defer world.free();
    Vfs* files = glint::vfs::create(alloc);
    check(files != null, "create VFS")!;
    defer glint::vfs::destroy(alloc, files);
    check(glint::vfs::mount(alloc, files, "/", root), "mount assets")!;
    if (!path)
    {
        check(glint::vfs::mount_filesystem(alloc, files, "/virtual",
            { .exists = &exists, .read = &read, .list = &list }), "mount in-memory atlas")!;
    }
    glint::modules::vfs::Service fs = { .vfs = files };
    Config config = { .initial_script = path, .headless = true };
    float delta = 0.2f;
    dim2::Host host = { .vfs = files, .enabled = true, .delta_time = &delta };
    Component files_id = world.register_context("gvfsmod_Service", glint::modules::vfs::Service::size, null);
    check(world.set_context(files_id, &fs) &&
        world.set_context(world.register_context("glint_Config", Config::size, null), &config) &&
        world.set_context(world.register_context("gdim2_Host", dim2::Host::size, null), &host), "publish host")!;

    Cache* cache = shared ? assets::create(alloc) : null;
    defer if (cache)
    {
        assets::destroy(alloc, cache);
    }
    if (shared)
    {
        assets::Service service = { .cache = cache, .host_polls = true };
        check(cache && world.set_context(world.register_context("gasset_Service", assets::Service::size, null),
            &service), "publish shared cache")!;
    }
    Modules* modules = runtime::new_modules(world);
    check(modules != null, "create module manager")!;
    defer runtime::free_modules(alloc, modules);
    check(runtime::import_module(alloc, modules, script::script_module()) &&
        runtime::import_module(alloc, modules, glint::modules::ecs::descriptor()) &&
        runtime::import_module(alloc, modules, dim2::descriptor()) &&
        runtime::import_module(alloc, modules, dim2::descriptor()) &&
        runtime::import_module(alloc, modules, math::descriptor()), "import repeated dependencies")!;
    if (!runtime::load(alloc, modules))
    {
        io::eprintfn("dim2: %s", runtime::error(modules));
        return FAILED~;
    }
    Component id = world.find_context("gdim2_Service");
    dim2::Service* service = world.get_context(id);
    check(service && service.instance, "load dim2 service")!;
    if (path)
    {
        example(alloc, modules)!;
    }
    else
    {
        script::Service* scripts = world.get_context(world.find_context("gscript_Service"));
        check(scripts && scripts.rt, "load script service")!;
        Cache* active = service.instance.cache;
        Callback callback = { modules, service.instance };
        check(assets::register(alloc, active, "unloader", int::size, &during_load, null, null, &callback) &&
            assets::load(alloc, active, "unloader", "/item") && world.get_context(id) &&
            assets::unregister(alloc, active, "unloader"), "cache callback vetoes destruction and unload")!;
        bindings(alloc, modules, scripts.rt, service.instance, cache)!;
        check(dim2::destroy(alloc, service.instance), "destroy the instance before its detached values")!;
        service.instance = null;
        execute(alloc, scripts.rt, `
            assert(not pcall(function() atlas:sprite("other") end))
            assert(not pcall(function() other:snapshot() end))
            assert(not pcall(function() walk:snapshot() end))
            assert(not pcall(Sprite.set, entity, other))
            assert(not pcall(AnimatedSprite.set, animated, walk))
            assert(not pcall(Atlas.load, "/atlas.json"))
        `)!;
    }
    check(runtime::unload(alloc, modules) && !world.get_context(id), "remove dim2 service")!;
    check(!recorder.invalid && recorder.loads == recorder.unloads, "release each loaded image once")!;
    if (shared)
    {
        check(!assets::contains(cache, dim2::ATLAS_TYPE, "/atlas.json"), "release borrowed cache entries")!;
    }
}

fn void? example(Allocator* alloc, Modules* modules) @local
{
    check(runtime::render(alloc, modules), "render atlas example")!;
    frames(96, 224, 0, 0)!;
    check(runtime::update(alloc, modules) && runtime::render(alloc, modules), "advance example")!;
    frames(96, 224, 0, 16)!;
    check(recorder.loads == 1, "both sprites use the same texture")!;
}

fn void? bindings(Allocator* alloc, Modules* modules, Runtime* rt, Dim2* dim, Cache* shared) @local
{
    execute(alloc, rt, `assert(Atlas.load("/virtual/atlas.json"):sprite("f"))`)!;
    execute(alloc, rt, TRANSFORMS)!;
    save("atlas.json", FIRST)!;
    save("atlas.png", "png")!;
    execute(alloc, rt, SPRITES)!;
    dim2::render(dim);
    frames(13, 40, 1, 1)!;
    TextureDrawParams sprite = recorder.draws[0];
    check(sprite.dest.y == 17 && sprite.dest.w == 8 && sprite.dest.h == 15, "transform scales destination")!;

    texture::Asset* image = texture::load(alloc, dim.textures, "/atlas.png");
    check(image && recorder.loads == 2, "texture cache reuses atlas image")!;
    save("atlas.png", "replacement image")!;
    advance(alloc, modules, shared)!;
    check(texture::load(alloc, dim.textures, "/atlas.png") == image && recorder.unloads == 1,
        "texture reload replaces the image in place")!;
    foreach (invalid : (String[]){ "invalid JSON", OTHER })
    {
        save("atlas.json", invalid)!;
        advance(alloc, modules, shared)!;
        dim2::render(dim);
        frames(13, 40, 1, 1)!;
    }
    save("atlas.json", SECOND)!;
    advance(alloc, modules, shared)!;
    dim2::render(dim);
    frames(13, 40, 17, 17)!;
    execute(alloc, rt, `
        Sprite.set(entity, saved)
        AnimatedSprite.set(animated, walk)
        assert(atlas:sprite("f") and atlas:animation("a"))
    `)!;
    dim2::render(dim);
    frames(13, 40, 17, 17)!;
    save("atlas.json", OTHER)!;
    advance(alloc, modules, shared)!;
    execute(alloc, rt, `
        Sprite.remove(entity)
        AnimatedSprite.remove(animated)
        assert(not Sprite.has(entity) and not AnimatedSprite.has(animated))
    `)!;
    advance(alloc, modules, shared)!;
    execute(alloc, rt, `
        other = atlas:sprite("other")
        Sprite.set(entity, other)
        assert(not pcall(Sprite.set, entity, saved))
        assert(not pcall(AnimatedSprite.set, animated, walk))
    `)!;
    save("motion.json", MOTION)!;
    save("motion.png", "png")!;
    execute(alloc, rt, `animated:set(AnimatedSprite, "/motion.json", "walk")`)!;
    advance(alloc, modules, shared)!;
    advance(alloc, modules, shared)!;
    execute(alloc, rt, `
        local still = entity:get(Sprite):snapshot()
        local moving = animated:get(AnimatedSprite):snapshot()
        entity:remove(Sprite)
        animated:remove(AnimatedSprite)
        entity:set(Sprite, still)
        animated:set(AnimatedSprite, moving)
    `)!;
    dim2::render(dim);
    frames(13, 40, 3, 8)!;
    advance(alloc, modules, shared)!;
    dim2::render(dim);
    frames(13, 40, 3, 4)!;
}

fn void? advance(Allocator* alloc, Modules* modules, Cache* shared) @local
{
    if (shared)
    {
        assets::poll(alloc, shared);
    }
    check(runtime::update(alloc, modules), "poll assets and advance animation")!;
}

fn void? frames(float still, float animated, float x, float next) @local
{
    check(!recorder.invalid && recorder.count == 2, "draw two sprites with default tint, rotation and origin")!;
    check(recorder.draws[0].dest.x == still && recorder.draws[0].source.x == x, "static sprite frame")!;
    check(recorder.draws[1].dest.x == animated && recorder.draws[1].source.x == next, "animation frame")!;
    recorder.count = 0;
}

fn void? execute(Allocator* alloc, Runtime* rt, String source) @local
{
    if (!script::run(alloc, rt, source.ptr, (usz)source.len, "dim2"))
    {
        char[1024] error;
        script::take_error(rt, &error[0], error.len);
        io::eprintfn("dim2: %s", (ZString)&error[0]);
        return FAILED~;
    }
}

fn void? save(String path, String contents) @local
{
    File stream = file::open(path, "wb")!;
    defer catch (void)stream.close();
    io::write_all(&stream, (char[])contents)!;
    stream.close()!;
}

fn bool during_load(Allocator* alloc, void* instance, ZString path, void* user) @local
{
    Callback* callback = user;
    return dim2::busy(callback.instance) && !dim2::destroy(alloc, callback.instance) &&
        !runtime::unload(alloc, callback.modules);
}

fn bool exists(Allocator* alloc, void* context, ZString path) @local
{
    return path.str_view() == "atlas.json" || path.str_view() == "atlas.png";
}

fn void* read(Allocator* alloc, void* context, ZString path, usz* size) @local
{
    String data = path.str_view() == "atlas.json" ? FIRST : "png";
    void* bytes = core::alloc(alloc, (usz)data.len);
    if (bytes)
    {
        mem::copy(bytes, data.ptr, data.len);
        if (size)
        {
            *size = (usz)data.len;
        }
    }
    return bytes;
}

fn bool list(Allocator* alloc, void* context, ZString path, EntryFn visit, void* user) @local => false;

fn void? check(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("dim2: %s", message);
        return FAILED~;
    }
}

const String TRANSFORMS @local = `
    entity = ecs.spawn()
    animated = ecs.spawn()
    local t = Transform2D.new()
    assert(t.scale.x == 1 and t.scale.y == 1 and t.position.x == 0 and t.rotation == 0)
    assert(not pcall(Transform2D.new, Vec2.zero()))
    t.position = Vec2.new(8, 12)
    local p, v = t.position, Vec2.new(2, 3)
    assert((p + v).x == 10 and (v + p).y == 15 and (p - v).x == 6 and (v - p).y == -9)
    assert(Vec2.dot(p, v) == 52 and Vec2.dot(v, p) == 52 and not pcall(Vec2.dot, t, v))
    assert(math.abs(p:length() - math.sqrt(208)) < 1e-5 and math.abs(p:normalize():length() - 1) < 1e-5)
    assert(p:scale(2).x == 16 and (p + t.scale).y == 13)
    t.position = p + v
    assert(Vec2.dot(p, v) == 65)
    orphan = Transform2D.new(Vec2.new(7, 0), v, Vec2.zero(), 0).position
    local live = Transform2D.set(entity, t)
    live.position.x = 13
    live.position.y = 17
    live.scale = v
    live.origin = Vec2.zero()
    live.rotation = 45
    assert(Transform2D.get(entity).position.x == 13 and live.scale.y == 3 and t.position.x == 10)
    Transform2D.set(entity, live)
    local view = live.position
    local length, scale, normalize = view.length, view.scale, view.normalize
    assert(Vec2.dot(view, v) == 77)
    Transform2D.remove(entity)
    Transform2D.set(entity, Vec2.new(13, 17), v, Vec2.zero(), 0)
    assert(not pcall(function() return live.rotation end) and not pcall(function() return view.x end))
    assert(not pcall(Vec2.dot, view, v) and not pcall(length, view) and not pcall(scale, view, 2))
    assert(not pcall(normalize, view) and not pcall(function() return view + v end))
    assert(not pcall(function() return v + view end))
    Transform2D.set(animated).position.x = 40
`;

const String SPRITES @local = `
    assert(orphan:scale(2).x == 14)
    local path = "/atlas.json"
    atlas = Atlas.load(path)
    saved = atlas:sprite("f")
    walk = atlas:animation("a")
    Sprite.set(entity, path, "f")
    AnimatedSprite.set(animated, path, "a")
    Sprite.set(entity, Sprite.get(entity))
    AnimatedSprite.set(animated, AnimatedSprite.get(animated))
    Sprite.set(entity, Sprite.load(path, "f"))
    AnimatedSprite.set(animated, AnimatedSprite.load(path, "a"))
    assert(not pcall(Sprite.set, entity, path, "missing"))
    assert(not pcall(Sprite.set, entity, "/missing.json", "f"))
    assert(not pcall(AnimatedSprite.set, animated, path, "missing"))
    assert(not pcall(AnimatedSprite.set, animated, "/missing.json", "a"))
    assert(Sprite.has(entity) and AnimatedSprite.has(animated))
    assert(not pcall(atlas.sprite, atlas, "missing") and not pcall(atlas.animation, atlas, "missing"))
    assert(not pcall(Atlas.load, "/missing.json") and not pcall(Sprite.load, "/missing.json", "f"))
    assert(not pcall(AnimatedSprite.load, path, "missing"))
`;
