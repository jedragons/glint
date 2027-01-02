module glint::tests::lua_vm;
import glint::ecs, glint::meta, glint::runtime, glint::tests::allocator;
import glint::modules::script, glint::modules::script::bridge, glint::modules::script::lua;
import std::io;

struct Scalar meta::@Value("Scalar") meta::@FieldConstructor
{
    double value;
}

typedef Utility meta::@Singleton("lua_utility") = meta::Stateless;

fn int run(int argc, char** argv) @export("gtest_lua_vm_run")
{
    Allocations counts;
    Allocator* tracking = allocator::new_test_allocator(&counts);
    bool ok = exercise(tracking, &counts);
    usz live = allocator::free_test_allocator(tracking);
    if (!ok || live != 0)
    {
        io::eprintfn("Lua VM checks failed; %d allocations remaining", live);
        return 1;
    }
    return 0;
}

fn bool exercise(Allocator* tracking, Allocations* counts) @local
{
    World* world = ecs::new_world(tracking);
    defer world.free();
    bridge::Host host = { .world = world };
    defer host.registry.free();
    Module[] modules = {
        script::script_module(),
        { .abi_version = runtime::ABI_VERSION, .struct_size = runtime::Module::size,
            .name = "lua_fixture", .bind = &bind_fixture },
    };
    if (!host.prepare(null, modules))
    {
        io::eprintfn("Lua fixture: %s", bridge::error(&host));
        return false;
    }

    counts.fail_from = counts.calls + 2;
    lua::Vm* failed = lua::create(tracking, &host);
    counts.fail_from = 0;
    if (failed)
    {
        lua::destroy(failed);
        io::eprintfn("Expected failure allocating the Lua state");
        return false;
    }
    lua::Vm* vm = lua::create(tracking, &host);
    defer lua::destroy(vm);
    if (!lua::install(vm) || !lua::run(vm, SCRIPT, "=lua_script") ||
        !lua::install(vm) || !lua::run(vm, "assert(old_answer() == 42 and entity:valid())", "=rebind"))
    {
        io::eprintfn("Lua globals: %s", lua::error(vm));
        return false;
    }

    counts.fail_all = true;
    bool ran = lua::run(vm, "return {}", "=oom");
    counts.fail_all = false;
    if (ran || !lua::error(vm).str_view().contains("memory") ||
        lua::run(vm, "return )", "=syntax") || !lua::error(vm).str_view().contains("syntax") ||
        lua::run(vm, "error({})", "=runtime") || lua::load(vm, "return 3", "=bad") != 0 ||
        !lua::error(vm).str_view().contains("table"))
    {
        io::eprintfn("Lua errors: %s", lua::error(vm));
        return false;
    }

    Entity entity = world.spawn();
    int ref = lua::load(vm, BEHAVIOR, "=behavior");
    if (ref <= 0 || !lua::call(vm, ref, "missing", entity) || lua::call(vm, ref, "bad", entity) ||
        lua::call(vm, ref, "fail", entity) || !lua::error(vm).str_view().contains("callback failed") ||
        !lua::call(vm, ref, "start", entity) || !lua::call(vm, ref, "update", entity))
    {
        io::eprintfn("Lua behavior: %s", lua::error(vm));
        return false;
    }
    lua::forget(vm, entity.id);
    lua::forget(vm, entity.id);
    if (!lua::call(vm, ref, "reset", entity))
    {
        io::eprintfn("Lua dynamic state: %s", lua::error(vm));
        return false;
    }
    lua::release(vm, ref);
    if (lua::call(vm, ref, "start", entity))
    {
        io::eprintfn("Lua behavior reference survived release");
        return false;
    }
    return true;
}

fn void bind_fixture(Binder* binder, void* user) @local
{
    binder.@declare(Scalar);
    binder.@declare(Utility, "Utility", "utility");
}

fn int Utility.answer(self) meta::@Method => 42;

fn Scalar Scalar.add(self, Scalar other) meta::@Add => { self.value + other.value };

fn Scalar Scalar.sub(self, Scalar other) meta::@Sub => { self.value - other.value };

fn Scalar Scalar.mul(self, Scalar other) meta::@Mul => { self.value * other.value };

fn Scalar Scalar.div(self, Scalar other) meta::@Div => { self.value / other.value };

const String SCRIPT @local = `
    assert(_VERSION == "Lua 5.5" and io == nil and os == nil and debug == nil)
    assert(package == nil and load == nil and loadfile == nil and dofile == nil)
    local scalar = require("@glint/lua_fixture/Scalar")
    assert(scalar == Scalar and require("@GLINT/lua_fixture/Utility") == Utility)
    Scalar = nil
    assert(require("@glint/lua_fixture/Scalar") == scalar)
    Scalar = scalar
    local ok, err = pcall(require, "@glint/missing/Scalar")
    assert(not ok and err:find("@glint/missing/Scalar", 1, true))
    assert(not pcall(require, "./file") and not pcall(require, 2))
    assert(not pcall(require, "@glint/lua_fixture/Scalar\0more"))
    assert(math.sqrt(4) == 2 and utf8.len("abc") == 3 and table.concat({"a", "b"}) == "ab")
    assert(not pcall(ecs.spawn, {}) and not pcall(ecs.spawn, function() end))
    assert(not pcall(ecs.spawn, nil) and not pcall(ecs.spawn, "new.lua"))
    old_answer = utility.answer
    assert(old_answer() == 42)
    local make = Scalar.new
    local a, b = make(6), make(2)
    assert((a + b).value == 8 and (a - b).value == 4 and (a * b).value == 12 and (a / b).value == 3)
    a.value = 42
    assert(a.value == 42 and not pcall(function() a.value = {} end))
    entity = ecs.spawn()
    entity.name = "test"
    local find = Entity.find
    assert(entity.name == "test" and find("test"):valid() and Entity.try_find("unknown") == nil)
    entity.data = "original"
    local other = ecs.spawn()
    other.data = "other"
    assert(find("test").data == "original")
    -- This standalone VM has bindings but no behavior manager.
    assert(type(Behavior.set) == "function" and not pcall(Behavior.set, entity, "new.lua"))
    assert(entity:valid() and entity.data == "original" and other.data == "other")
    assert(not pcall(entity.valid) and not pcall(function() return entity["name\0more"] end))
    assert(not pcall(function() return entity[1] end))
    assert(not pcall(function() entity.name = {} end))
    local ok, message = pcall(log_fatal, "hello", true, 123, nil)
    assert(not ok and message:find("hello true 123 nil", 1, true))
    collectgarbage("collect")
`;

const String BEHAVIOR @local = `
    local first
    return {
        bad = false,
        fail = function() error("callback failed") end,
        start = function(e)
            first = e
            e.data = { value = 5 }
            e.f = function(x) return x * 2 end
        end,
        update = function(e)
            assert(e:valid() and e.f(e.data.value) == 10)
            e.f = nil
            assert(first.f == nil)
        end,
        reset = function(e) assert(e.data == nil and first.data == nil) end,
    }
`;
