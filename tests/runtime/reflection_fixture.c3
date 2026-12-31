module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::meta, glint::modules::script, luau, luau::raw;
import std::io, std::io::file;

fn void? reflection_fixture()
{
    ModuleBinding[] modules = {
        { .descriptor = { .abi_version = runtime::ABI_VERSION, .struct_size = Module::size,
            .name = "fixture" }, .bind = &bind_fixture },
        { .descriptor = { .abi_version = runtime::ABI_VERSION, .struct_size = Module::size,
            .name = "assets" }, .bind = &bind_assets },
    };
    export_fixture(modules)!;

    Allocator allocator = mem;
    World* world = ecs::new_world(&allocator);
    defer world.free();
    Owner owner = { .alive = true };
    int delta = 4;
    runtime::Modules* imported = runtime::new_modules(world);
    defer runtime::free_modules(&allocator, imported);
    foreach (i, source : modules)
    {
        source.descriptor.user = i ? (void*)&owner : (void*)&delta;
        if (!runtime::import_module(&allocator, imported, source.descriptor))
        {
            return FAILED~;
        }
    }
    exercise_bridge(world, imported, modules)!;
    exercise_javascript(world, imported, modules, &owner)!;
    if (owner.references) return FAILED~;
    exercise_lua(world, imported, modules, &owner, SCRIPT, REBOUND)!;
    if (owner.references) return FAILED~;
    exercise_vm(&allocator, world, imported, modules, &owner)!;
    if (owner.references)
    {
        io::eprintfn("leaked %d asset references", owner.references);
        return FAILED~;
    }
}

fn void? exercise_vm(Allocator* allocator, World* world, runtime::Modules* imported, ModuleBinding[] modules,
    Owner* owner) @local
{
    int replacement = 9;
    Runtime* rt = script::new_runtime(allocator);
    defer script::destroy_runtime(allocator, rt);
    if (!script::bind_world(rt, world) || !script::install_modules(rt, modules, imported) ||
        !@ok(rt.lua.exec(SCRIPT, "=fixture")))
    {
        io::eprintfn("reflection: %s", rt.lua.error_message("initialization failed"));
        return FAILED~;
    }
    if (owner.references != 2 || !@ok(rt.lua.exec_raw(&borrow_sprite, owner)) || owner.references != 3)
    {
        return FAILED~;
    }
    // The native copy is unreachable, while the detached view still owns
    // its parent. Collection must release exactly the extra reference.
    if (!@ok(rt.lua.exec("assert(borrowed.id == 42); borrowed = nil", "=borrowed"))) return FAILED~;
    raw::lua_gc(rt.lua, raw::LUA_GCCOLLECT, 0);
    if (owner.references != 2 || !@ok(rt.lua.exec("assert(kept.y == 8)", "=collected"))) return FAILED~;
    // Existing handles and their finalizers must keep the original world.
    World* other = ecs::new_world(allocator);
    if (!other) return FAILED~;
    defer other.free();
    if (script::bind_world(rt, other) || rt.lua.top() != 1) return FAILED~;
    rt.lua.pop();
    owner.alive = false;
    modules[0].descriptor.user = &replacement;
    modules[1].descriptor.user = owner;
    if (!script::install_modules(rt, modules) || !@ok(rt.lua.exec(REBOUND, "=rebound")))
    {
        io::eprintfn("rebind: %s", rt.lua.error_message("initialization failed"));
        return FAILED~;
    }
}

fn int borrow_sprite(Lua* lua) @local
{
    Sprite source = { lua.context(), 42 };
    script::push_detached_component(lua, { meta::describe(Sprite), &source, Sprite::size, null });
    lua.set_global("borrowed");
    return 0;
}

fn void? export_fixture(ModuleBinding[] modules) @local
{
    Registry forward = { .allocator = mem };
    Registry reverse = { .allocator = mem };
    defer forward.free();
    defer reverse.free();
    DString a, b;
    a.init(mem);
    b.init(mem);
    defer a.free();
    defer b.free();
    if (!forward.collect(modules) || !reverse.bind(&modules[1]) || !reverse.bind(&modules[0]) ||
        !script::definitions(&forward, &a) || !script::definitions(&reverse, &b) ||
        a.str_view() != b.str_view() || !a.str_view().contains("function tick(self, dt: number?): number") ||
        !a.str_view().contains("read black: Tint") || !a.str_view().contains("function normalize(self): Tint?"))
    {
        io::eprintfn("export: %s %s\n%s", forward.error, reverse.error, a.str_view());
        return FAILED~;
    }
    b.clear();
    b.append_string("declare extern type Entity with end\ndeclare function spawn(): Entity\n");
    b.append_string(a.str_view());
    a.clear();
    if (!script::definitions(&forward, &a, b.str_view()) || a.str_view() != b.str_view())
    {
        return FAILED~;
    }
    file::save("fixture.d.luau", (char[])b.str_view())!;
    test_typescript(&forward, &reverse)!;
    test_lua(&forward)!;
    test_luau_definitions(&forward)!;
}

fn bool bind_assets(Binder* binder, void* user) @local
{
    return binder.@declare(Atlas) && binder.@declare(Sprite);
}

fn bool bind_fixture(Binder* binder, void* user) @local
{
    return binder.@declare(Tint) && binder.@declare(Shape) && binder.@declare(Mode, "FixtureMode") &&
        binder.@declare(Utility, "Utility", "utility") && bind_luau_types(binder);
}

const String SCRIPT @local = `
    assert(utility.answer() == 42)
    local tint = Tint.black
    tint.x = 9
    assert(Tint.black.x == 0 and Tint.black.y == 1)
    assert(not pcall(function() Tint.black = tint end))
    local entity = spawn()
    assert(not pcall(Shape.set, entity) and not pcall(Shape.set, entity, {}))
    timer = Shape.new(Tint.black)
    assert(timer:tick() == 4 and timer:tick(nil) == 4 and timer:tick(0) == 0)
    assert(timer:tick(8) == 8 and not pcall(function() timer:tick(1,2) end))
    local valid, reason = pcall(function() timer:tick(1.5) end)
    assert(not valid and string.find(reason, "expected int", 1, true))
    assert(Tint.new():normalize() == nil and Tint.black:normalize().y == 1)
    assert(timer:echo("a\0b") == "a\0b")
    local shape = Shape.set(entity, Shape.new(Tint.new(2, 3)))
    assert(not pcall(Shape.remove, entity, 1) and Shape.has(entity))
    assert(shape:tick() == 4)
    assert(shape.tint.x == 2)
    local view = shape.tint
    view.x = 7
    assert(shape.tint.x == 7 and (Tint.black + view).x == 7)
    local detached = Shape.new(Tint.black).tint
    detached.y = 8
    kept = detached
    assert((detached + Tint.black).y == 9)
    local add = view.add
    Shape.remove(entity)
    Shape.set(entity, Shape.new(Tint.black))
    local ok, message = pcall(function() return view.x end)
    assert(not ok and string.find(message, "Shape component no longer exists", 1, true))
    assert(not pcall(function() view.x = 1 end))
    assert(not pcall(add, view, Tint.black))
    attached = Shape.get(entity)
    target = entity
    assert(not pcall(Atlas.load, "bad\0path"))
    atlas = Atlas.load("image")
    sprite = atlas:sprite("frame")
    local copy = Sprite.set(entity, sprite)
    assert(copy.id == 7 and Sprite.get(entity).id == 7)
    Sprite.set(entity, copy)
    Sprite.remove(entity)
    assert(not pcall(function() return copy.id end))
    assert(not pcall(Sprite.set, entity, {}))
    assert(not pcall(Sprite.set, entity, atlas))
    saved = atlas.sprite
    assert(Atlas.inspect(atlas) == "image")
`;

const String REBOUND @local = `
    assert(timer:tick() == 4)
    assert(attached:tick() == 4)
    assert(Shape.new(Tint.black):tick() == 9)
    assert(Shape.get(target):tick() == 9)
    local ok, message = pcall(saved, atlas, "frame")
    assert(not ok and string.find(message, "Atlas is no longer alive", 1, true))
    assert(not pcall(Atlas.inspect, atlas))
    assert(not pcall(function() return atlas.sprite end))
    assert(not pcall(function() return sprite.id end))
`;

struct Owner
{
    bool alive;
    int references;
}

struct Atlas meta::@Resource("Atlas")
{
    Owner* owner meta::@Ignore;
}

macro Atlas.statics(Atlas* $unused = null) => meta::@statics(load_atlas, inspect);

fn Atlas load_atlas(CallContext context, ZString path) meta::@Name("load")
{
    Owner* owner = context.user;
    owner.references++;
    return { owner };
}

fn ZString inspect(Atlas atlas) => "image";

fn bool Atlas.alive(&self) meta::@Alive => self.owner.alive;

fn void Atlas.release(&self) meta::@Destructor
{
    self.owner.references--;
}

fn Sprite Atlas.sprite(&self, ZString name) meta::@Method
{
    self.owner.references++;
    return { self.owner, 7 };
}

struct Sprite meta::@Component("Sprite")
{
    Owner* owner meta::@Ignore;
    int id meta::@ReadOnly;
}

fn bool Sprite.alive(&self) meta::@Alive => self.owner.alive;

fn void Sprite.retain(&self) meta::@Retain
{
    self.owner.references++;
}

fn void Sprite.release(&self) meta::@Destructor
{
    self.owner.references--;
}

typedef Utility meta::@Singleton("glint.utility") = meta::Stateless;

fn int Utility.answer(self) meta::@Method => 42;

struct Shape meta::@Component("Shape") meta::@FieldConstructor
{
    Tint tint meta::@View;
}

enum Mode
{
    ONCE,
    REPEATING,
}

fn Mode Shape.mode(self) meta::@Get("mode") => ONCE;

fn int Shape.tick(&self, CallContext context, OptionalArg{int} dt) meta::@Method
{
    return dt.present ? dt.value : *(int*)context.user;
}

fn String Shape.echo(self, String text) meta::@Method => text;

struct Tint meta::@Value("Tint") meta::@FieldConstructor meta::@DefaultConstructor
{
    int x, y;
}

const Tint BLACK = { 0, 1 };

macro Tint.constants(Tint* $unused = null) => { { "black", &BLACK } };

fn Tint Tint.add(self, Tint other) meta::@Add => { self.x + other.x, self.y + other.y };

fn Tint? Tint.normalize(self) meta::@Method meta::@NilOn(meta::NIL)
{
    if (!self.x && !self.y)
    {
        return meta::NIL~;
    }
    return self;
}
