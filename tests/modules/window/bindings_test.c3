module glint::tests::window_bindings;
import glint::core, glint::ecs, glint::runtime, glint::vfs;
import glint::modules::assets, glint::modules::script, glint::modules::time, glint::modules::window;
import luau, std::io;

faultdef FAILED;

fn int run(ZString root) @export("gtest_window_bindings")
{
    return @ok(exercise(root)) ? 0 : 1;
}

fn void? exercise(ZString root) @local
{
    Allocator* mem = core::malloc_allocator();
    World* world = ecs::new_world(mem);
    check(world != null, "create world")!;
    defer world.free();
    Modules* modules = runtime::new_modules(world);
    check(modules != null, "create module manager")!;
    defer runtime::free_modules(mem, modules);
    check(runtime::import_module(mem, modules, window::descriptor()), "import window")!;
    check(!runtime::find_module(modules, "glint.script"), "native window needs no VM")!;

    Runtime* rt = script::new_runtime(mem);
    check(rt != null, "create host VM")!;
    defer script::destroy_runtime(mem, rt);
    execute(rt, "loggers = {log_trace, log_debug, log_info, log_warn, log_error, log_fatal}")!;
    check(script::bind_world(rt, world), "bind world")!;
    Vfs* files = vfs::create(mem);
    check(files != null, "create VFS")!;
    defer vfs::destroy(mem, files);
    check(vfs::mount(mem, files, "/glint", root), "mount fallback script")!;
    Cache* cache = assets::create(mem);
    check(cache != null, "create cache")!;
    defer assets::destroy(mem, cache);
    Behaviors* behaviors = script::new_behavior(rt, world, files, cache);
    check(behaviors != null, "create behavior runtime")!;
    defer script::behavior_destroy(mem, behaviors);
    execute(rt, "assert(require('@glint/window') == 42)")!;

    failed_open(mem, world, modules)!;
    // A native name stays reserved after a failed constructor, just as it does after unload.
    execute(rt, `
        local ok, err = pcall(require, '@glint/window')
        assert(not ok and string.find(err, 'glint.window singleton is unavailable', 1, true))
    `)!;
    check(runtime::load(mem, modules), "retry window load without configuration")!;
    window::Window* instance = world.@singleton(window::Window) ?? null;
    check(instance && !instance.open, "no native window without configuration")!;
    check(script::install_modules(rt, modules), "publish reflected window")!;
    check((world.@singleton(window::Window) ?? null) == instance, "publication reuses the loaded singleton")!;
    execute(rt, `
        local current = {log_trace, log_debug, log_info, log_warn, log_error, log_fatal}
        for i = 1, 6 do assert(current[i] == loggers[i]) end
        assert(require('@glint/window') == window and require('@game/glint/window') == 42)
        assert(type(Window) == 'table' and window.dt == 0.5)
        assert(window.width == 800 and window.height == 600 and window.time == 123.5)
        assert(not pcall(function() window.width = 1 end))
        assert(not pcall(function() return window.unknown end))
    `)!;

    check(time::set_frame_delta(world, 0.25f), "publish clock")!;
    execute(rt, "assert(window.dt == 0.25)")!;
    check(world.remove_context(world.find_context("gtime_FrameTime")), "remove clock")!;
    execute(rt, "assert(window.dt == 0.5)")!;
    check(time::set_frame_delta(world, 1.0f), "replace clock")!;
    execute(rt, "assert(window.dt == 1)")!;
    check(runtime::unload(mem, modules), "unload window")!;
    execute(rt, `
        assert(not pcall(require, '@glint/window'))
        local ok, err = pcall(function() return window.width end)
        assert(not ok and string.find(err, 'glint.window singleton is unavailable', 1, true))
    `)!;
}

fn void? failed_open(Allocator* mem, World* world, Modules* modules) @local
{
    Config config = {};
    Component settings = world.register_context("glint_Config", Config::size, null);
    check(world.set_context(settings, &config) != null, "configure native window")!;
    defer world.remove_context(settings);
    check(!runtime::load(mem, modules), "reject failed platform open")!;
    check(runtime::error(modules).str_view() == "could not open window", "report platform failure")!;
    check(!@ok(world.@singleton(window::Window)), "failed constructor leaves no singleton")!;
}

fn void? execute(Runtime* rt, String source) @local
{
    if (!script::run(rt.allocator, rt, source.ptr, (usz)source.len, "window bindings"))
    {
        check(false, rt.lua.error_message("Luau call failed").str_view())!;
    }
}

fn void? check(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("window: %s", message);
        return FAILED~;
    }
}
