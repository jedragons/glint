module glint::tests::vm_imports;
import glint::ecs, glint::modules::script::bridge, glint::modules::script::lua;
import glint::modules::script::quickjs, glint::tests::allocator, std::io;

struct Fixture @local
{
    Host host;
    lua::Vm* native;
    quickjs::Vm* js;
    String source;
    int ref;
    int requests;
}

fn int run(int argc, char** argv) @export("gtest_vm_imports_run")
{
    Allocations counts;
    Allocator* memory = allocator::new_test_allocator(&counts);
    bool ok = exercise(memory);
    usz live = allocator::free_test_allocator(memory);
    if (!ok || live != 0)
    {
        io::eprintfn("Adapter import checks failed; %d allocations remaining", live);
        return 1;
    }
    return 0;
}

fn bool exercise(Allocator* memory) @local
{
    World* world = ecs::new_world(memory);
    defer world.free();
    Fixture fixture;
    fixture.host = { .world = world, .loader = &fixture, .import_script = &load_dependency };
    if (!fixture.host.prepare(null))
    {
        return false;
    }
    defer fixture.host.registry.free();
    fixture.native = lua::create(memory, &fixture.host);
    defer lua::destroy(fixture.native);
    if (!lua::install(fixture.native) || !check_lua(&fixture, world.spawn()))
    {
        io::eprintfn("Lua imports: %s", lua::error(fixture.native));
        return false;
    }
    fixture.js = quickjs::create(memory, &fixture.host);
    defer quickjs::destroy(fixture.js);
    if (!fixture.js || !quickjs::install(fixture.js) || !check_js(&fixture, world.spawn()))
    {
        io::eprintfn("JavaScript imports: %s", fixture.js ? quickjs::error(fixture.js).str_view() : "no VM");
        return false;
    }
    return true;
}

// Stand in for the shared loader: reject a back edge and reuse the selected
// reference until a test switches generations.
fn int load_dependency(void* user, String from, String name) @local
{
    Fixture* fixture = user;
    ZString path = fixture.js ? "/dep.js" : "/dep.lua";
    if (from == path.str_view())
    {
        fixture.host.fail("cyclic import");
        return 0;
    }
    if (from != (fixture.js ? "/game/main.js" : "/game/main.lua") || name != "../dep")
    {
        fixture.host.fail("unexpected import %s from %s", name, from);
        return 0;
    }
    fixture.requests += 1;
    if (fixture.ref == 0)
    {
        bool callable;
        fixture.ref = fixture.js ? quickjs::load_export(fixture.js, fixture.source, path, false, &callable)
                                 : lua::load_export(fixture.native, fixture.source, path, false, &callable);
        if (fixture.ref == 0)
        {
            fixture.host.fail("%s", fixture.js ? quickjs::error(fixture.js) : lua::error(fixture.native));
        }
        else if (callable)
        {
            fixture.host.fail("unexpected behavior");
            return 0;
        }
    }
    return fixture.ref;
}

fn bool check_lua(Fixture* fixture, Entity entity) @local
{
    lua::Vm* vm = fixture.native;
    const ZString PATH = "/game/main.lua";
    const String MAIN = `
        assert(require("@glint/ecs/Entity") == Entity)
        local read = coroutine.wrap(function() return require("../dep") end)
        local first = read()
        return { check = function() assert(first == require("../dep") and first() == 42) end }
    `;
    fixture.source = `return require("./game/main")`;
    if (lua::load(vm, MAIN, PATH) || !lua::error(vm).str_view().contains("cyclic import"))
    {
        return false;
    }
    fixture.source = "return function() return 42 end";
    fixture.requests = 0;
    int ref = lua::load(vm, MAIN, PATH);
    if (!ref || !lua::call(vm, ref, "check", entity) || fixture.requests != 2)
    {
        return false;
    }
    lua::release(vm, ref);
    lua::release(vm, fixture.ref);
    fixture.ref = 0;
    bool callable;
    return !lua::load_export(vm, "return nil", PATH, false, &callable) &&
        lua::error(vm).str_view().contains("non-nil");
}

fn bool check_js(Fixture* fixture, Entity entity) @local
{
    quickjs::Vm* vm = fixture.js;
    const ZString PATH = "/game/main.js";
    const String MAIN = `
        import EntityType from "@glint/ecs/Entity";
        import { count, next } from "../dep";
        if (EntityType !== Entity) throw Error("missing native export");
        export default {
            bump() { next(); },
            check() { if (next() !== count || count !== 42) throw Error("stale module"); }
        };
    `;
    fixture.source = `import "./game/main";`;
    if (quickjs::load(vm, MAIN, PATH) || !quickjs::error(vm).str_view().contains("cyclic import"))
    {
        return false;
    }
    fixture.source = "export let count = 40; export function next() { return ++count; }";
    fixture.requests = 0;
    int old = quickjs::load(vm, MAIN, PATH);
    int other = quickjs::load(vm, MAIN, PATH);
    if (!old || !other || fixture.requests != 2 || !quickjs::call(vm, other, "bump", entity))
    {
        return false;
    }
    quickjs::release(vm, other);
    quickjs::release(vm, fixture.ref);
    fixture.ref = 0;
    fixture.source = "export let count = 41; export function next() { return ++count; }";
    int current = quickjs::load(vm, MAIN, PATH);
    if (!current || !quickjs::call(vm, current, "check", entity) || !quickjs::call(vm, old, "check", entity))
    {
        return false;
    }
    quickjs::release(vm, current);
    quickjs::release(vm, old);
    quickjs::release(vm, fixture.ref);
    return true;
}
