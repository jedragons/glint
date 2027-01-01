module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::meta, glint::modules::script, luau, luau::raw;
import glint::modules::time, glint::modules::ecs;
import std::io, std::io::file;

fn void? reflection_fixture()
{
    object_invocation()!;
    Module[] modules = {
        { .abi_version = runtime::ABI_VERSION, .struct_size = Module::size,
            .name = "fixture", .bind = &bind_fixture },
        { .abi_version = runtime::ABI_VERSION, .struct_size = Module::size,
            .name = "assets", .bind = &bind_assets },
    };
    export_fixture(modules)!;

    Allocator allocator = mem;
    World* world = glint::ecs::new_world(&allocator);
    defer world.free();
    Owner owner = { .alive = true };
    int delta = 4;
    runtime::Modules* imported = runtime::new_modules(world);
    defer runtime::free_modules(&allocator, imported);
    foreach (i, source : modules)
    {
        source.user = i ? (void*)&owner : (void*)&delta;
        if (!runtime::import_module(&allocator, imported, source))
        {
            return FAILED~;
        }
    }
    if (!runtime::import_module(&allocator, imported, time::descriptor()) || !world.@register_component(OtherTransform))
    {
        return FAILED~;
    }
    exercise_bridge(world, imported)!;
    if (world.component_meta(world.find_component("fixture.assets.Sprite")) != meta::describe(Sprite) ||
        world.find_component("Sprite"))
    {
        io::eprintfn("expected only the qualified Sprite name in the world");
        return FAILED~;
    }
    exercise_javascript(world, imported, &owner)!;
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

fn void? object_invocation() @local
{
    Mixer mixer;
    TypeDesc* type = meta::describe(Dial);
    Method* getter = meta::describe(Mixer).method("dial", GETTER);
    Method* setter = type.method("level", SETTER);
    if (!getter || getter.result != type || type.kind != OBJECT || type.fields.len || !setter || !setter.fallible)
    {
        io::eprintfn("expected an opaque object with a fallible setter");
        return FAILED~;
    }

    CallSlot owner = { meta::describe(Mixer), &mixer, Mixer::size, null };
    void* pointer;
    CallSlot result = { type, &pointer, void*::size - 1, null };
    if (getter.invoke(owner, null, 0, &result) != INVALID_RESULT)
    {
        io::eprintfn("object getter accepted undersized pointer storage");
        return FAILED~;
    }
    result.size = void*::size;
    if (getter.invoke(owner, null, 0, &result) != OK || pointer != &mixer.dials[0])
    {
        io::eprintfn("object getter did not return the owner's dial");
        return FAILED~;
    }

    int level = -1;
    CallSlot arg = { meta::describe(int), &level, int::size, null };
    CallSlot child = { type, pointer, Dial::size, null };
    CallSlot diagnostic;
    if (setter.invoke(child, &arg, 1, null) != CALL_FAILED ||
        setter.invoke(child, &arg, 1, &diagnostic) != CALL_FAILED ||
        !diagnostic.fault_name || !diagnostic.fault_name.str_view().contains("INVALID_LEVEL"))
    {
        io::eprintfn("expected setter failure with optional fault details");
        return FAILED~;
    }
}

fn void? exercise_vm(Allocator* allocator, World* world, runtime::Modules* imported, Module[] modules,
    Owner* owner) @local
{
    int replacement = 9;
    Runtime* rt = script::new_runtime(allocator);
    defer script::destroy_runtime(allocator, rt);
    if (!script::bind_world(rt, world) || !script::install_modules(rt, imported) ||
        !@ok(rt.lua.exec(`
            assert(require('@glint/fixture/Panel') == Panel)
            assert(require('@glint/assets/Sprite') == Sprite)
            assert(require('@glint/assets/Atlas') == Atlas)
            assert(not pcall(require, '@glint/fixture/Display'))
        `, "=native imports")) ||
        !@ok(rt.lua.exec(SCRIPT, "=fixture")))
    {
        io::eprintfn("reflection: %s", rt.lua.error_message("initialization failed"));
        return FAILED~;
    }
    if (owner.references != 2 || !@ok(rt.lua.exec_raw(&borrow_sprite, owner)) || owner.references != 3)
    {
        return FAILED~;
    }
    if (!@ok(rt.lua.exec(`
        local T = Component.find("Shape")
        local e = ecs.spawn()
        assert(T.set(e, Tint.black).tint.y == 1)
        assert(T.set(e, {tint = {x = 2}}).tint.x == 2)
        assert(e:set(T, {x = 4}).tint.x == 4)
        e:destroy()
        weak_type = setmetatable({T}, {__mode = "v"})
    `, "=component find")))
    {
        io::eprintfn("dynamic type: %s", rt.lua.error_message("initializer failed"));
        return FAILED~;
    }
    // The native copy is unreachable, while the detached view still owns
    // its parent. Collection must release exactly the extra reference.
    if (!@ok(rt.lua.exec("assert(borrowed.id == 42); borrowed = nil", "=borrowed"))) return FAILED~;
    raw::lua_gc(rt.lua, raw::LUA_GCCOLLECT, 0);
    if (owner.references != 2 || !@ok(rt.lua.exec("assert(kept.y == 8 and weak_type[1] == nil)", "=collected")))
    {
        return FAILED~;
    }
    // Existing handles and their finalizers must keep the original world.
    World* other = glint::ecs::new_world(allocator);
    if (!other) return FAILED~;
    defer other.free();
    if (script::bind_world(rt, other) || rt.lua.top() != 1) return FAILED~;
    rt.lua.pop();
    owner.alive = false;
    modules[0].user = &replacement;
    modules[1].user = owner;
    if (!script::install_modules(rt, null, modules) || !@ok(rt.lua.exec(REBOUND, "=rebound")))
    {
        io::eprintfn("rebind: %s", rt.lua.error_message("initialization failed"));
        return FAILED~;
    }
    if (!world.remove_context(world.find_context("fixture.mixer")) ||
        !@ok(rt.lua.exec(STALE_DIAL, "=stale dial")))
    {
        io::eprintfn("Luau stale object: %s", rt.lua.error_message("unload failed"));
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

fn void? export_fixture(Module[] modules) @local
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
    test_typescript(&forward, &reverse)!;
    test_lua(&forward)!;
    test_luau_definitions(&forward)!;
    // Include the real ECS declarations so the editor checks component overloads
    // from the fixture's own registry, including types absent from the game catalog.
    Module gameplay = glint::modules::ecs::descriptor();
    b.clear();
    if (!forward.bind(&gameplay) || !script::definitions(&forward, &b)) return FAILED~;
    a.clear();
    if (!script::definitions(&forward, &a, b.str_view()) || a.str_view() != b.str_view())
    {
        return FAILED~;
    }
    file::save("fixture.d.luau", (char[])b.str_view())!;
}

fn void bind_assets(Binder* binder, void* user) @local
{
    binder.@declare(Atlas);
    binder.@declare(Sprite);
    binder.@declare(Ticket);
    binder.@declare(Badge);
}

fn void bind_fixture(Binder* binder, void* user) @local
{
    binder.@declare(Tint);
    binder.@declare(Shape);
    binder.@declare(Mode, "FixtureMode");
    binder.@declare(Utility, "Utility", "utility");
    binder.@declare(Mixer, "Mixer", "mixer");
    binder.@declare(Dial);
    bind_luau_types(binder);
}

const String SCRIPT @local = `
    assert(utility.answer() == 42)
    local panel = Panel.new()
    panel.multiplier = 3
    assert(panel.multiplier == 3)
    panel.multiplier = nil
    assert(panel.multiplier == nil)
    assert(not pcall(function() panel.multiplier = false end))
    assert(Ticket == nil)
    local badge = Badge.find(7)
    assert(badge:valid() and Badge.try_find(7):valid() and Badge.try_find(0) == nil)
    assert(not pcall(function() return badge.code end))
    assert(not pcall(function() return Badge.new() end))
    ticket = Atlas.ticket()
    ticket_copy = Atlas.duplicate(ticket)
    serial_number = ticket.number
    valid_ticket = ticket.valid
    assert(ticket:valid() and ticket_copy:valid() and ticket_copy:number() == 7)
    assert(not pcall(function() return ticket.serial end))
    assert(not pcall(function() ticket.serial = 9 end))
    assert(not pcall(Atlas.duplicate, {}) and not pcall(Atlas.duplicate, Tint.black))
    assert(not pcall(valid_ticket, ticket, true))
    assert(not pcall(valid_ticket, Tint.black))
    assert(Dial == nil)
    dial = mixer.dial
    adjust = dial.adjust
    dial.level = 5
    assert(dial:adjust(2) == 7 and mixer.dial.level == 7)
    assert(not pcall(function() mixer.dial = dial end))
    local success, failure = pcall(function() dial.level = -1 end)
    assert(not success and string.find(failure, "INVALID_LEVEL", 1, true) and dial.level == 7)
    mixer.select_dial(1)
    assert(dial.level == 0 and adjust(dial, 3) == 3)
    mixer.select_dial(2)
    assert(not pcall(function() return mixer.dial end))
    assert(not pcall(function() return dial.level end))
    mixer.select_dial(0)
    local tint = Tint.black
    tint.x = 9
    assert(Tint.black.x == 0 and Tint.black.y == 1)
    assert(not pcall(function() Tint.black = tint end))
    local entity = ecs.spawn()
    local timerType = Component.find("glint.time.Timer")
    assert(not entity:has(timerType) and entity:try_get(timerType) == nil)
    assert(entity:set(timerType, 2, "once").duration == 2 and Timer.has(entity))
    assert(entity:get(Component.find("glint.time.Timer")).duration == 2)
    entity:remove(timerType)
    assert(not timerType.has(entity))
    assert(not pcall(Component.find, "Timer") and not pcall(Component.find, "glint.time.Timer\0more"))
    assert(not pcall(Component.find, "") and not pcall(Component.find, 123) and not pcall(Component.find))
    local T = Panel
    assert(not entity:has(T) and entity:try_get(T) == nil and not pcall(entity.get, entity, T))
    assert(not pcall(entity.try_get, entity, Tint) and not pcall(entity.has, entity, "Panel"))
    assert(not pcall(entity.get, entity) and not pcall(entity.has, entity, {get = T.get}))
    local panel = entity:set(T)
    assert(panel.enabled == nil and entity:has(T) and not pcall(entity.has, entity, panel))
    assert(entity:set(T, Settings.new(1, true, "once")).enabled and panel.enabled)
    local detached_panel = T.new(Settings.new(2, false, "once"))
    entity:set(T, detached_panel).enabled = true
    assert(not detached_panel.enabled and entity:get(T).enabled and entity:try_get(T).options.scale == 2)
    assert(not pcall(entity.remove, entity, T, 1) and not pcall(entity.set, entity, T, false))
    assert(panel.enabled and select("#", entity:remove(T)) == 0 and not T.has(entity))
    assert(not pcall(entity.set, entity, T, panel) and not entity:has(T))
    local dead = ecs.spawn()
    local try_get, has = dead.try_get, dead.has
    dead:destroy()
    assert(not pcall(try_get, dead, T) and not pcall(has, dead, T))
    assert(not pcall(entity.set, entity, Shape))
    assert(not pcall(Shape.set, entity) and not pcall(Shape.set, entity, {bad = 1}))
    assert(Shape.set(entity, Tint.black).tint.y == 1)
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
    entity:remove(Shape)
    entity:set(Shape, Tint.black)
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
    entity:set(Sprite, copy)
    Sprite.remove(entity)
    assert(not pcall(function() return copy.id end))
    assert(not pcall(Sprite.set, entity, {}))
    assert(not pcall(Sprite.set, entity, atlas))
    saved = atlas.sprite
    saved_shape_type = Shape
    assert(Atlas.inspect(atlas) == "image")
`;

const String REBOUND @local = `
    assert(not ticket:valid() and not valid_ticket(ticket_copy))
    assert(not pcall(serial_number, ticket))
    assert(not pcall(function() return ticket.number end))
    assert(not pcall(Atlas.duplicate, ticket) and not pcall(Atlas.ticket))
    assert(dial.level == 7)
    assert(timer:tick() == 4)
    assert(attached:tick() == 4)
    assert(Shape.new(Tint.black):tick() == 9)
    assert(Shape.get(target):tick() == 9)
    assert(target:get(saved_shape_type):tick() == 9)
    local ok, message = pcall(saved, atlas, "frame")
    assert(not ok and string.find(message, "Atlas is no longer alive", 1, true))
    assert(not pcall(Atlas.inspect, atlas))
    assert(not pcall(function() return atlas.sprite end))
    assert(not pcall(function() return sprite.id end))
`;

const String STALE_DIAL = `
    local ok, message = pcall(function() return dial.level end)
    assert(not ok and string.find(message, "singleton is unavailable", 1, true))
    assert(not pcall(function() dial.level = 10 end))
    assert(not pcall(adjust, dial, 1))
`;

struct Mixer meta::@Singleton("fixture.mixer")
{
    Dial[2] dials;
    uint active;
}

fn void Mixer.init(&self, World* world) meta::@Constructor
{
    self.active = 0;
}

fn Dial* Mixer.get_dial(&self) meta::@Get("dial")
{
    return self.active < self.dials.len ? &self.dials[self.active] : null;
}

fn void Mixer.select_dial(&self, uint index) meta::@Method
{
    self.active = index;
}

faultdef INVALID_LEVEL;

struct Dial meta::@Object("fixture.mixer.Dial")
{
    int level;
}

fn int Dial.get_level(&self) meta::@Get("level") => self.level;

fn void? Dial.set_level(&self, int level) meta::@Set("level")
{
    if (level < 0)
    {
        return INVALID_LEVEL~;
    }
    self.level = level;
}

fn int Dial.adjust(&self, int amount) meta::@Method
{
    self.level += amount;
    return self.level;
}

struct Owner
{
    bool alive;
    int references;
}

struct Ticket meta::@Handle("fixture.assets.Ticket")
{
    World* world;
    Owner* owner;
    int serial;
}

fn bool Ticket.alive(self) meta::@Alive => self.owner.alive && self.serial > 0;

fn int Ticket.number(self) meta::@Method => self.serial;

fn Ticket* Ticket.cancel(&self) meta::@Method
{
    self.serial = 0;
    return self;
}

fn Ticket ticket(CallContext context) => { context.world, context.user, 7 };

fn Ticket duplicate(Ticket source) => source;

struct Badge meta::@Handle("fixture.assets.Badge")
{
    World* world;
    int code;
}

macro Badge.statics(Badge* $unused = null) => meta::@statics(find_badge, try_find_badge);

fn bool Badge.alive(self) meta::@Alive => self.code == 7;

fn Badge find_badge(CallContext context, int code) meta::@Name("find") => { context.world, code };

fn Badge? try_find_badge(CallContext context, int code) meta::@Name("try_find") meta::@NilOn(meta::NIL)
{
    Badge badge = find_badge(context, code);
    if (!badge.alive())
    {
        return meta::NIL~;
    }
    return badge;
}

struct Atlas meta::@Resource("Atlas")
{
    Owner* owner meta::@Ignore;
}

macro Atlas.statics(Atlas* $unused = null) => meta::@statics(load_atlas, inspect, ticket, duplicate);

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

struct Sprite meta::@Component("fixture.assets.Sprite")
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
