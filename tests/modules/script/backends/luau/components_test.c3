module glint::tests::components;
import glint::ecs, glint::meta, glint::modules::script, luau, luau::raw;

struct Point meta::@Value("Point")
{
    float x, y;
}

faultdef NEGATIVE;

fn void Point.origin(&self) meta::@DefaultConstructor
{
    self.x = 1;
}

fn void? Point.init(&self, float x, float y) meta::@Constructor
{
    self.x = x;
    if (y < 0)
    {
        return NEGATIVE~;
    }

    self.y = y;
}

enum Mode : char { ONCE, REPEATING }

struct Stats @align(32) meta::@Component("game.Stats") meta::@FieldConstructor meta::@DefaultConstructor
{
    int current meta::@Name("health");
    uint points;
    char level;
    short bonus;
    long score;
    double multiplier;
    bool active;
    Mode mode;
    Point position;
    int revision meta::@ReadOnly;
    int hidden meta::@Ignore;
}

struct Owned meta::@Component("Owned") meta::@FieldConstructor
{
    int count;
}

bool owned_initialized @local;

struct Other meta::@Component("Other") { int count; }
struct Texture meta::@Resource("Texture") { int width; }

fn bool test_components(World* world, Lua* lua) @export("gtest_script_components")
{
    Component stats = world.@register_component(Stats);
    if (!stats || !world.@register_component(Other) ||
        !world.@register_component(Owned, &release_owned))
    {
        return false;
    }

    script::push_statics(lua, meta::describe(Point));
    lua.set_global("Point");
    script::push_component_type(lua, world, stats);
    lua.set_global("Stats");
    Stats source = { .current = 14, .revision = 7 };
    script::push_detached_component(lua, { meta::describe(Stats), &source, Stats::size, null });
    lua.set_global("snapshot");
    source.current = 0;
    // Exercise both entry points without going through Component.find.
    owned_initialized = false;
    script::push_statics(lua, meta::describe(Owned));
    lua.set_global("Owned");
    lua.create_c_function("copyOwned", &copy_owned);
    lua.set_global("copyOwned");
    script::push_statics(lua, meta::describe(Texture));
    lua.set_global("Texture");

    if (catch lua.exec(STATICS, "=statics"))
    {
        return false;
    }
    if (catch lua.exec(RESULTS, "=results"))
    {
        return false;
    }
    if (catch lua.exec(FIELDS, "=fields"))
    {
        return false;
    }
    if (catch lua.exec(METHODS, "=methods"))
    {
        return false;
    }
    if (catch lua.exec(LIFETIME, "=lifetime"))
    {
        return false;
    }
    if (catch lua.exec(DETACHED, "=detached"))
    {
        return false;
    }

    raw::lua_gc(lua, raw::LUA_GCCOLLECT, 0);
    if (catch lua.exec(AFTER_GC, "=after_gc"))
    {
        return false;
    }

    return !owned_initialized && !source.current && lua.top() == 0;
}

const String STATICS = `
    local new = Point.new
    assert(Point.default == nil and Point.init == nil)
    assert(new().x == 1 and new().y == 0)
    assert(new(3, 4).x == 3 and new(3, 4).y == 4)
    assert(not pcall(new, 1) and not pcall(new, 1, nil) and not pcall(new, 1, 2, 3))
    assert(not pcall(new, 1, -1))
    local Stats = Component.find("game.Stats")
    local offset = Stats.offset
    local p = offset({x = 2, y = 3}, 4, 5)
    assert(p.x == 6 and p.y == 8)
    local ok, err = pcall(offset, p, 1)
    assert(not ok and string.find(err, "game.Stats.offset expects 3 arguments", 1, true))
    assert(not pcall(offset, p, false, 1))
    local e = ecs.spawn()
    local s = Stats.set(e)
    assert(s.health == 0 and Stats.set(e, nil).health == 0)
    assert(not pcall(function() return s.offset end))
    Stats.remove(e)
    assert(offset(p, 1, 2).y == 10)
    assert(not pcall(offset, s, 1, 2))
    assert(Texture.supports(64) and not Texture.supports(0))
    assert(Texture.width == nil and Texture.get == nil)
    assert(select("#", Texture.check(1)) == 0)
    ok, err = pcall(Texture.check, 0)
    assert(not ok and string.find(err, "native method Texture.check failed", 1, true))
`;

const String RESULTS = `
    local Stats = Component.find("game.Stats")
    local point = Stats.lookup(3)
    assert(point.x == 3 and point.y == 0)
    assert(select("#", Stats.lookup(0)) == 1 and Stats.lookup(0) == nil)
    local ok, err = pcall(Stats.lookup, -1)
    assert(not ok and string.find(err, "game.Stats.lookup", 1, true) and string.find(err, "INVALID_INDEX", 1, true))
    assert(not pcall(Stats.lookup, false))

    local s = Stats.set(ecs.spawn())
    assert(s.available == nil)
    ok, err = pcall(s.requireHealth, s)
    assert(not ok and string.find(err, "game.Stats.requireHealth", 1, true) and string.find(err, "meta::NIL", 1, true))
    s.health = 7
    assert(s.available == 7 and s:requireHealth() == 7)
    s.health = -1
    ok, err = pcall(function() return s.available end)
    assert(not ok and string.find(err, "game.Stats.available", 1, true) and string.find(err, "INVALID_HEALTH", 1, true))
`;

const String FIELDS = `
    local Stats = Component.find("game.Stats")
    local e = ecs.spawn()
    assert(not Stats.has(e) and not pcall(Stats.get, e))
    assert(not pcall(Component.find, "Owned"))
    assert(not pcall(Component.find, "missing"))
    assert(not pcall(Component.find, "game.Stats\0suffix"))
    local s = Stats.set(e, {
        health = -20, points = 4294967295, level = 255, bonus = -32768,
        score = 9007199254740991, multiplier = 1.5, active = true,
        mode = "repeating", position = {x = 2, y = 3},
    })
    assert(Stats.has(e) and Stats.get(e).health == -20)
    assert(s.points == 4294967295 and s.level == 255 and s.bonus == -32768)
    assert(s.score == 9007199254740991 and s.multiplier == 1.5 and s.active)
    assert(s.mode == "repeating" and s.revision == 0)
    local p = s.position
    p.x = 8
    assert(s.position.x == 2)
    s.position = {x = 6}
    assert(s.position.x == 6 and s.position.y == 3)
    assert(not pcall(function() s.position = {x = 0, y = false} end))
    assert(s.position.x == 6 and s.position.y == 3)
    assert(not pcall(function() s.revision = 1 end))
    assert(not pcall(function() return s.hidden end))
    assert(not pcall(function() return s.current end))
    assert(not pcall(function() return s["health\0suffix"] end))
    assert(not pcall(function() s.level = 256 end))
    assert(not pcall(function() s.points = -1 end))
    assert(not pcall(function() s.score = 9007199254740992 end))
    assert(not pcall(function() s.health = 1.5 end))
    assert(not pcall(function() s.health = "42" end))
    assert(not pcall(function() s.health = 0/0 end))
    assert(not pcall(function() s.mode = "unknown" end))
    assert(not pcall(Stats.set, e, {health = 0, revision = 1}))
    assert(not pcall(Stats.set, e, {health = 0, extra = 1}))
    assert(s.health == -20 and s.mode == "repeating")
    local t = setmetatable({health = 5}, {__index = function() error("unexpected lookup") end})
    Stats.set(e, t)
    assert(s.health == 5 and s.mode == "once" and not s.active)
`;

const String METHODS = `
    local Stats = Component.find("game.Stats")
    local s = Stats.set(ecs.spawn())
    s.total = 7
    assert(s.health == 7 and s.total == 7)
    assert(s:add(3):add(-2) == s and s.total == 8)
    assert(not pcall(function() s:add() end))
    assert(not pcall(function() s:add(1, 2) end))
    assert(not pcall(function() s:add(false) end))
    assert(s.total == 8 and s.positive)
    assert(not pcall(function() s.positive = false end))
    local p = s:move({x = 3, y = 2}, 2)
    assert(p.x == 6 and p.y == 4 and s.position.x == 6)
    assert(not pcall(function() s:move({x = 1}, "2") end))
    assert(s.position.x == 6)
    local other = Component.find("Other").set(ecs.spawn())
    assert(not pcall(s.add, other, 5))
    assert(not pcall(Stats.set, ecs.spawn(), other))
    assert(select("#", s:reset()) == 0 and not s.positive)
`;

const String LIFETIME = `
    local Stats = Component.find("game.Stats")
    local first, e = ecs.spawn(), ecs.spawn()
    Stats.set(first)
    local old = Stats.set(e, {health = 20})
    local add = old.add
    assert(add == Stats.get(e).add)
    Stats.remove(first)
    for i = 1, 40 do assert(Stats.set(ecs.spawn(), old).health == 20) end
    Stats.set(e, {health = 30})
    assert(old.health == 30 and add(old, 1).health == 31)
    Stats.remove(e)
    local fresh = Stats.set(e)
    local ok, err = pcall(function() return old.health end)
    assert(not ok and string.find(err, "game.Stats component no longer exists", 1, true))
    assert(not pcall(function() old.health = 42 end))
    assert(not pcall(add, old, 1))
    assert(not pcall(Stats.set, e, old))
    assert(fresh.health == 0)
    e:destroy()
    Stats.set(ecs.spawn())
    assert(not pcall(function() return fresh.total end))
    assert(not pcall(Stats.set, e))
    assert(not pcall(Stats.get, e))
    assert(not pcall(Stats.has, e))
    assert(not pcall(Stats.remove, e))
`;

const String DETACHED = `
    assert(snapshot.health == 14 and snapshot.revision == 7)
    assert(snapshot:add(1) == snapshot and snapshot.total == 15)
    local ok, err = pcall(Owned.new, 1)
    assert(not ok and string.find(err, "requires native lifetime management", 1, true))
    ok, err = pcall(Owned.new)
    assert(not ok and string.find(err, "requires native lifetime management", 1, true))
    ok, err = pcall(copyOwned)
    assert(not ok and string.find(err, "requires native lifetime management", 1, true))
    local find = Component.find("game.Stats")
    assert(find.new().available == nil and not pcall(find.new, 1))
    local s = find.new(2, 3, 4, -5, 6, 1.5, true, "repeating", {x = 7, y = 8}, 9)
    assert(s.health == 2 and s.revision == 9 and s.mode == "repeating")
    s.position = {x = 10}
    assert(s.position.y == 8 and s:move({x = 1, y = 2}, 2).x == 12)
    assert(not pcall(function() s.revision = 3 end))
    assert(not pcall(function() s.positive = false end))
    assert(not pcall(function() s.health = false end))
    assert(not pcall(function() return s.hidden end))
    s.total = 20
    savedAdd = s.add
    assert(savedAdd(s, 1) == s and s.health == 21 and s.positive)

    local e = ecs.spawn()
    local attached = Stats.set(e, s)
    assert(attached ~= s and attached.add == savedAdd and attached.revision == 9)
    s.health = 0
    assert(savedAdd(attached, 2) == attached and find.get(e).total == 23 and not s.positive)
    local Other = Component.find("Other")
    local newOther = Other.new
    assert(not pcall(newOther) and not pcall(newOther, -1))
    assert(not pcall(e.set, e, Other) and not e:has(Other))
    local previous = e:set(Other, 7)
    assert(not pcall(e.set, e, Other, -1) and not pcall(Other.set, e, -1))
    assert(e:get(Other).count == 7 and previous.count == 7)
    local other = newOther(1)
    assert(other.add ~= savedAdd and not pcall(savedAdd, other, 2) and other.count == 1)
    assert(not pcall(Stats.set, e, other))
    assert(not pcall(savedAdd, e, 2) and attached.total == 23)
    Stats.remove(e)
    local fresh = find.set(e, s)
    assert(fresh.total == 0 and not pcall(savedAdd, attached, 1))
    assert(not pcall(function() attached.total = 4 end))
    assert(not pcall(Stats.set, e, attached))
    e:destroy()
    assert(not pcall(savedAdd, fresh, 1) and savedAdd(s, 1).health == 1)
    weak = setmetatable({s}, {__mode = "v"})
`;

const String AFTER_GC = `
    assert(weak[1] == nil)
    assert(savedAdd(snapshot, 2) == snapshot and snapshot.total == 17)
    local s = Stats.new(1, 0, 0, 0, 0, 1, false, "once", {x = 0, y = 0}, 2)
    assert(savedAdd(s, 1).health == 2 and s.revision == 2)
    local e = ecs.spawn()
    local attached = Stats.set(e, snapshot)
    assert(savedAdd(attached, 3).health == 20 and snapshot.health == 17)
`;

macro Stats.statics(Stats* $unused = null) => meta::@statics(offset_point, lookup_point);

fn Point offset_point(Point p, float x, float y) meta::@Name("offset") => { p.x + x, p.y + y };

faultdef NOT_FOUND, INVALID_INDEX, INVALID_HEALTH;

fn Point? lookup_point(int index) meta::@Name("lookup") meta::@NilOn(NOT_FOUND)
{
    if (!index)
    {
        return NOT_FOUND~;
    }
    if (index < 0)
    {
        return INVALID_INDEX~;
    }

    return { (float)index, 0 };
}

fn int? Stats.available(self) meta::@Get("available") meta::@NilOn(meta::NIL) => self.require_health();

fn int? Stats.require_health(self) meta::@Method meta::@Name("requireHealth")
{
    if (!self.current)
    {
        return meta::NIL~;
    }
    if (self.current < 0)
    {
        return INVALID_HEALTH~;
    }

    return self.current;
}

macro Texture.statics(Texture* $unused = null) => meta::@statics(supports, check);
fn bool supports(int width) => width > 0;
faultdef INVALID_WIDTH;
fn void? check(int width)
{
    if (!supports(width)) return INVALID_WIDTH~;
}

fn int Stats.read(self) meta::@Get("total") => self.current;
fn void Stats.write(&self, int n) meta::@Set("total") { self.current = n; }
fn bool Stats.positive(self) meta::@Get("positive") => self.current > 0;
fn void Stats.reset(&self) meta::@Method { self.current = 0; }

fn Stats* Stats.increment(&self, int n) meta::@Method meta::@Name("add")
{
    self.current += n;
    return self;
}

fn Point Stats.move(&self, Point offset, float scale) meta::@Method
{
    self.position.x += offset.x * scale;
    self.position.y += offset.y * scale;
    return self.position;
}

fn void? Other.init(&self, int n) meta::@Constructor
{
    if (n < 0)
    {
        return NEGATIVE~;
    }

    self.count = n;
}

fn void Other.add(&self, int n) meta::@Method
{
    self.count += n;
}

fn void Owned.init(&self) meta::@DefaultConstructor
{
    owned_initialized = true;
}

fn int copy_owned(Lua* lua) @local
{
    Owned value = { 1 };
    script::push_detached_component(lua, { meta::describe(Owned), &value, Owned::size, null });
    return 1;
}

fn void release_owned(void* data) @local {}
