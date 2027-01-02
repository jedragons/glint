module glint::tests::core_modules;
import glint::core, glint::ecs, glint::runtime, glint::tests::scripts, std::io;
import glint::modules::core, glint::modules::dim2, glint::modules::input, glint::modules::math, glint::modules::names;
import glint::modules::render, glint::modules::script, glint::modules::time, glint::modules::window;

faultdef FAILED;

fn int run(int argc, char** argv) @export("gtest_core_modules_run")
{
    Allocator* mem = glint::core::malloc_allocator();
    return @ok(headless(mem)) && @ok(host_vm(mem)) && @ok(missing_host(mem, false)) &&
        @ok(missing_host(mem, true)) ? 0 : 1;
}

fn void? headless(Allocator* mem) @local
{
    World* world = ecs::new_world(mem);
    check(world != null, "create world")!;
    defer world.free();
    Modules* modules = runtime::new_modules(world);
    check(modules != null, "create module manager")!;
    defer runtime::free_modules(mem, modules);

    Config config = { .headless = true };
    Component settings = world.register_context("glint_Config", Config::size, null);
    check(world.set_context(settings, &config) != null, "set headless configuration")!;
    float delta = 0.25f;
    time::Host host = { &read_delta, &delta };
    Component clock = world.register_context("gtime_Host", time::Host::size, null);
    check(world.set_context(clock, &host) != null, "provide host clock")!;
    check(runtime::import_module(mem, modules, glint::modules::core::descriptor()), "import core")!;
    check(runtime::load(mem, modules), "load core")!;
    window::Window* window = world.@singleton(window::Window) ?? null;
    check(window && !window.open, "headless window")!;
    Input* devices = world.@singleton(Input) ?? null;
    check(devices && devices.get_mouse().get_scale_x() == 1, "input starts at unit scale")!;
    script::Service* service = world.get_context(world.find_context("gscript_Service"));
    render::Service* renderer = world.get_context(world.find_context("grender_Service"));
    check(service && service.rt, "script service available")!;
    check(renderer && renderer.draw_texture && renderer.clear_background, "render service available")!;
    check(scripts::run_chunk(service.rt, `
        local w = require('@glint/window')
        assert(w == window and w.dt == 0.25 and type(Window) == 'table')
        assert(not pcall(function() w.dt = 2 end))
        assert(require('@glint/window/Window') == Window)
        local vector = require('@glint/math/Vec2')
        local timer = require('@glint/time/Timer')
        assert(vector == Vec2 and timer == Timer)
        assert(require('@GLINT/math/Vec2') == vector and vector.new(3, 4):length() == 5)
        assert(timer.new() ~= nil and require('@glint/time/Stopwatch') == Stopwatch)
        assert(not pcall(require, '@glint/time/TimerMode'))
        assert(not pcall(require, '@glint/input/Mouse'))
    `, "=core"), "core globals and read-only window")!;
    check(scripts::run_chunk(service.rt, `
        local mouse = require('@glint/input').mouse
        mouse.offset_x, mouse.offset_y = 5, -2
        mouse.scale_x, mouse.scale_y = 2, 0.5
        local ok, err = pcall(function() mouse.scale_y = 0 end)
        assert(not ok and string.find(err, "INVALID_MOUSE_SCALE", 1, true))
        assert(not pcall(function() mouse:set_scale(0, 3) end))
        assert(mouse.scale_x == 2 and mouse.scale_y == 0.5)
        mouse.x = 40
        mouse.y = mouse.y + 3
        assert(input.mouse.x == 40 and input.mouse.y == 2)
    `, "=input"), "checked mouse properties and shared state")!;
    check(devices.mouse.get_x() == 40 && devices.mouse.get_y() == 2, "native mouse sees script writes")!;
    delta = 1.0f;
    check(window.get_dt() == delta, "read the latest host time")!;

    Entity hero = world.spawn();
    check(hero.id && names::set(hero, "hero") && names::find(world, "hero").id == hero.id, "name entity")!;
    check(runtime::unload(mem, modules), "unload core")!;
    check(!@ok(world.@singleton(window::Window)), "remove window")!;
    check(!@ok(world.@singleton(Input)), "remove input")!;
    check(!world.get_context(world.find_context("grender_Service")), "remove renderer")!;
    check(!world.get_context(world.find_context("gscript_Service")), "remove runtime")!;
    check(world.get_context(clock) != null && names::find(world, "hero").id == hero.id,
        "preserve host clock and entity names")!;
}

fn void? host_vm(Allocator* mem) @local
{
    World* world = ecs::new_world(mem);
    check(world != null, "create world")!;
    defer world.free();
    Modules* modules = runtime::new_modules(world);
    check(modules != null, "create module manager")!;
    defer runtime::free_modules(mem, modules);
    Runtime* rt = script::new_runtime(mem);
    check(rt != null, "create host VM")!;
    defer script::destroy_runtime(mem, rt);
    check(runtime::import_module(mem, modules, math::descriptor()) && runtime::load(mem, modules), "load math")!;
    check(script::install_modules(rt, modules), "install math in host VM")!;
    check(scripts::run_chunk(rt, `
        local vector = Vec2
        Vec2 = nil
        assert(require('@glint/math/Vec2') == vector and vector.new(3, 4):length() == 5)
        for _, name in {'@glint/time/Timer', '@glint/time/Vec2', '@glint/math/vec2',
                        '@glint/math//Vec2', '@glint/math/../math/Vec2'} do
            local ok, err = pcall(require, name)
            assert(not ok and string.find(err, name, 1, true))
        end
    `, "=math"), "import only published namespaces in a standalone VM")!;
    check(!world.find_context("glint.window") && !world.find_context("gscript_Service"),
        "math needs neither a window nor a managed VM")!;
}

fn void? missing_host(Allocator* mem, bool incomplete_script) @local
{
    World* world = ecs::new_world(mem);
    check(world != null, "create world")!;
    defer world.free();
    Modules* modules = runtime::new_modules(world);
    check(modules != null, "create module manager")!;
    defer runtime::free_modules(mem, modules);
    if (incomplete_script)
    {
        Component id = world.register_context("gscript_Service", script::Service::size, null);
        check(world.set_context(id, null) != null, "install incomplete script service")!;
    }
    check(runtime::import_module(mem, modules, dim2::descriptor()), "import 2D")!;
    check(!runtime::load(mem, modules), "reject missing 2D host or incomplete script service")!;
    check(!world.get_context(world.find_context("gdim2_Service")) && !@ok(world.@singleton(window::Window)),
        "roll back 2D and window")!;
}

fn float read_delta(void* user) @local => *(float*)user;

fn void? check(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("core modules: %s", message);
        return FAILED~;
    }
}
