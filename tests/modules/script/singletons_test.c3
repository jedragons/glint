module glint::tests::singletons;
import glint::ecs, glint::meta, glint::tests::allocator, luau;

fn bool test_singletons(World* world, Lua* lua, Allocations* allocations) @export("gtest_script_singletons")
{
    TypeDesc* type = meta::describe(Counter);
    if (type.kind != SINGLETON || type.fields.len || type.methods.len != 6)
    {
        return false;
    }
    if (@ok(world.@singleton(Counter)) || world.find_context(type.name))
    {
        return false;
    }

    Counter* counter = world.@bind_singleton(Counter) ?? null;
    if (!counter || counter != (world.@singleton(Counter) ?? null))
    {
        return false;
    }
    if (!test_lifecycle(world, counter))
    {
        return false;
    }

    Component id = world.find_context(type.name);
    if (@ok(world.@bind_singleton(Counter)) || @ok(world.@bind_singleton(Replacement)))
    {
        return false;
    }
    if (world.set_context(id, null) || world.register_context(type.name, Counter::size, null))
    {
        return false;
    }
    if (catch world.@bind_singleton(Math))
    {
        return false;
    }
    if (catch lua.exec(ACCESS, "=access"))
    {
        return false;
    }
    if (counter.value != 12 || !world.remove_context(id))
    {
        return false;
    }
    if (catch lua.exec(UNLOADED, "=unloaded"))
    {
        return false;
    }

    // The slot already exists, so the next allocation is the replacement itself.
    allocations.fail_next = true;
    if (@ok(world.@bind_singleton(Replacement)) || allocations.fail_next || world.singleton_meta(id))
    {
        return false;
    }
    if (catch lua.exec(UNLOADED, "=allocation failure"))
    {
        return false;
    }
    if (catch world.@bind_singleton(Replacement))
    {
        return false;
    }
    if (@ok(world.@singleton(Counter)))
    {
        return false;
    }
    if (catch lua.exec(REPLACED, "=replaced"))
    {
        return false;
    }
    if (!world.remove_context(id) || !@ok(world.@bind_singleton(Incompatible)))
    {
        return false;
    }
    if (catch lua.exec(INCOMPATIBLE, "=incompatible"))
    {
        return false;
    }

    return lua.top() == 0;
}

fn bool test_lifecycle(World* world, Counter* original) @local
{
    World* other = ecs::new_world(world.mem());
    if (!other) return false;
    defer other.free();
    if (catch err = other.@bind_singleton(Broken))
    {
        if (err != INIT_FAILED) return false;
    }
    else { return false; }
    if (@ok(other.@singleton(Broken)) || other.get_context(other.find_context("glint.counter"))) return false;
    Counter* counter = other.@bind_singleton(Counter) ?? null;
    if (!counter || counter == original || counter.world != other) return false;
    counter.value = 99;
    int releases;
    counter.releases = &releases;
    other.clear();
    if (releases != 1 || @ok(other.@singleton(Counter))) return false;
    if ((world.@singleton(Counter) ?? null) != original || original.value != 2) return false;
    if (!other.register_context("glint.test.math", 1, null) || @ok(other.@bind_singleton(Math))) return false;
    other.freeze();
    return !@ok(other.@bind_singleton(Counter));
}

const String ACCESS = `
    counter = require("@glint/counter")
    assert(require("@GLINT/counter") == counter and counter.value == 2)
    local m = require("@glint/test/math")
    counter.value = m.multiply(3, 3)
    add = counter.add
    assert(add(3) == 12 and counter.value == 12)
    assert(counter.resetIf(false) == nil and counter.value == 12)
    assert(not pcall(counter.resetIf, true))
    savedRead = counter.current
    assert(savedRead() == 12)
    assert(not pcall(add, false) and not pcall(add) and not pcall(add, counter, 1))
    for _, key in {"world", "init", "destroy", "missing", "value\0suffix"} do
        assert(not pcall(function() return counter[key] end))
    end
    assert(not pcall(function() counter.world = 2 end))
    assert(not pcall(function() counter.value = "3" end))
    oldReset = counter.reset
    assert(oldReset() == counter and add(12) == 12)
    assert(not pcall(require, "@glint/../counter"))
`;

const String UNLOADED = `
    local ok, err = pcall(add, 1)
    assert(not ok and string.find(err, "glint.counter", 1, true))
    assert(not pcall(require, "@glint/counter"))
    assert(not pcall(function() return counter.value end))
    assert(not pcall(function() counter.value = 2 end))
`;

const String REPLACED = `
    assert(counter == require("@glint/counter"))
    assert(add(2) == 102 and counter.add(3) == 103)
    assert(not pcall(oldReset))
    local ok, err = pcall(savedRead)
    assert(not ok and string.find(err, "incompatible signature for glint.counter.current", 1, true))
    assert(counter.current() == nil)
`;

const String INCOMPATIBLE = `
    local ok, err = pcall(add, 1)
    assert(not ok and string.find(err, "incompatible", 1, true))
    assert(counter.add(1) == 0.5)
`;

struct Counter meta::@Singleton("glint.counter")
{
    World* world;
    int* releases;
    int value;
}

fn void? Counter.init(&self, World* world) meta::@Constructor
{
    if (@ok(world.@singleton(Counter)) || @ok(world.@bind_singleton(Replacement))) return INIT_FAILED~;
    self.world = world;
    self.value = 2;
}

fn void Counter.destroy(&self) meta::@Destructor
{
    if (self.releases) (*self.releases)++;
    assert(!@ok(self.world.@singleton(Counter)));
}

fn int Counter.read(&self) meta::@Get("value") => self.value;
fn void Counter.write(&self, int n) meta::@Set("value") { self.value = n; }
fn int Counter.add(&self, int n) meta::@Method => self.value += n;

fn int? Counter.current(&self) meta::@Method => self.value;

fn Counter* Counter.reset(&self) meta::@Method { self.value = 0; return self; }
fn void? Counter.reset_if(&self, bool fail) meta::@Method meta::@Name("resetIf")
{
    if (fail) return INIT_FAILED~;
}

faultdef INIT_FAILED;
struct Broken meta::@Singleton("glint.counter") { int x; }
fn void? Broken.init(&self, World* world) meta::@Constructor => INIT_FAILED~;
fn void Broken.destroy(&self) meta::@Destructor { unreachable(); }

typedef Math meta::@Singleton("glint.test.math") = meta::Stateless;
fn int Math.multiply(&self, int a, int b) meta::@Method => a * b;

typedef Replacement meta::@Singleton("glint.counter") = meta::Stateless;
fn int Replacement.add(&self, int n) meta::@Method => n + 100;

fn int? Replacement.current(&self) meta::@Method meta::@NilOn(meta::NIL) => meta::NIL~;

typedef Incompatible meta::@Singleton("glint.counter") = meta::Stateless;
fn double Incompatible.add(&self, int n) meta::@Method => n * 0.5;
