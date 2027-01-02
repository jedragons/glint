module glint::tests::timers;
import glint, glint::core, glint::ecs, glint::meta, glint::runtime;
import glint::modules::time, glint::modules::script, glint::tests::scripts;
import glint::platform::log;

fn int run_bindings(int argc, char** argv) @export("gtest_time_bindings_run")
{
    if (argc != 2 || !@ok(bindings()) || !@ok(example((ZString)argv[1])))
    {
        return 1;
    }
    return 0;
}

fn void? bindings() @local
{
    Allocator* mem = core::malloc_allocator();
    World* world = ecs::new_world(mem);
    check(world != null, "create world")!;
    defer world.free();
    Modules* modules = runtime::new_modules(world);
    check(modules != null, "create module manager")!;
    defer runtime::free_modules(mem, modules);
    check(runtime::import_module(mem, modules, script::script_module()) &&
        runtime::import_module(mem, modules, time::descriptor()) &&
        runtime::import_module(mem, modules, time::descriptor()), "import script and time")!;
    check(runtime::load(mem, modules), "load reflected time without a window")!;
    check(!world.find_context("glint.window"), "time needs no window service")!;
    script::Service* service = world.get_context(world.find_context("gscript_Service"));
    check(service && service.rt, "script service available")!;
    Runtime* rt = service.rt;
    Entity entity = world.spawn();
    check(scripts::set_entity_global(rt, "e", entity), "publish timer entity")!;

    clocks(rt, world, entity)!;
    execute(rt, COMPONENTS)!;
    invoke(rt, entity)!;
}

fn void? example(ZString root) @local
{
    Allocator* mem = core::malloc_allocator();
    Config config = { .asset_root = root, .initial_script = "/game.luau", .headless = true };
    Game* game = glint::new_game(mem, &config);
    check(game != null, "load the basic example")!;
    defer glint::destroy(mem, game);
    World* world = glint::world(game);
    Component id = world.find_component(meta::component_name(Timer));
    check(id && world.component_count(id) == 1, "setup creates one timer")!;
    Entity entity = world.component_entity(id, 0);
    Timer* timer = entity.@get(Timer) ?? null;
    check(timer && timer.mode == REPEATING && timer.duration == 2, "setup creates a two-second repeating timer")!;
    check(glint::frame(mem, game, 2.1f), "run first frame")!;
    timer = entity.@get(Timer) ?? null;
    check(timer && timer.finished && timer.times_finished == 1, "frame delta completes one interval")!;

    Runtime* rt = glint::script(game);
    check(scripts::set_entity_global(rt, "game_entity", entity), "publish example entity")!;
    int destroy_calls;
    log::Level previous = log::get_level();
    log::set_level(INFO);
    defer log::set_level(previous);
    log::set_callback(&count_messages, &destroy_calls);
    defer log::set_callback(null, null);
    execute(rt, `
        local timer = Timer.get(game_entity)
        game_entity:destroy()
        assert(not game_entity:valid())
        assert(not pcall(function() timer:tick() end))
    `)!;
    check(destroy_calls == 1, "destroy logs once")!;
    check(glint::frame(mem, game, 0.1f), "run frame after destruction")!;
    check(destroy_calls == 1, "next frame does not repeat destroy")!;
}

fn void count_messages(log::Level level, ZString format, log::VaList args, void* user) @local
{
    int* count = user;
    if (level == INFO) (*count)++;
}

fn void? clocks(Runtime* rt, World* world, Entity entity) @local
{
    FrameTime frame = { 0.25f };
    Component clock = world.register_context("gtime_FrameTime", FrameTime::size, null);
    check(clock && world.set_context(clock, &frame), "provide frame delta")!;
    execute(rt, `
        detached = Timer.new(10, "once")
        attached = Stopwatch.set(e, Stopwatch.new())
        assert(detached:tick().elapsed == 0.25 and attached:tick().elapsed == 0.25)
        assert(detached:tick(0).elapsed == 0.25 and attached:tick(0).elapsed == 0.25)
    `)!;

    float delta = 0.5f;
    time::Host host = { &read_delta, &delta };
    Component id = world.register_context("gtime_Host", time::Host::size, null);
    check(id && world.set_context(id, &host), "override the frame clock")!;
    defer world.remove_context(id);
    execute(rt, `
        assert(detached:tick(nil).elapsed == 0.75 and attached:tick().elapsed == 0.75)
        assert(Timer.set(e, detached):tick(1).elapsed == 1.75 and detached.elapsed == 0.75)
        assert(attached:pause():tick(2):is_paused() and attached.elapsed == 0.75)
        assert(attached:unpause():tick(0.25).elapsed == 1)
    `)!;

    World* other = ecs::new_world(world.mem());
    check(other != null, "create second world")!;
    defer other.free();
    check(!script::bind_world(rt, other), "reject rebinding a live runtime to another world")!;
    check(scripts::set_entity_global(rt, "foreign", other.spawn()), "publish foreign entity")!;
    delta = 0.125f;
    execute(rt, `
        assert(not pcall(function() Timer.set(foreign, detached) end))
        assert(not pcall(function() Stopwatch.get(foreign) end))
        assert(not pcall(function() foreign:try_get(Timer) end))
        assert(not pcall(function() foreign:has(Timer) end))
        assert(not pcall(function() foreign:set(Timer, 2, "once") end))
        foreign = nil
        assert(Timer.get(e):tick().elapsed == 1.875 and attached:tick().elapsed == 1.125)
    `)!;
    check(entity.@has(Timer) && entity.@has(Stopwatch), "clock remains bound to the first world")!;
}

fn void? invoke(Runtime* rt, Entity entity) @local
{
    TypeDesc* type = meta::describe(Timer);
    Method* get = type.method("elapsed", GETTER);
    Method* set = type.method("elapsed", SETTER);
    Method* pause = type.method("pause", METHOD);
    Method* wrong = meta::describe(Stopwatch).method("pause", METHOD);
    check(get && set && pause && wrong && pause.returns_self && pause.result == type, "reflected timer operations")!;
    ComponentRef ref = entity.@ref(Timer).raw;
    float elapsed = 3;
    CallSlot value = { get.result, &elapsed, float::size, null };
    check(ref.invoke(set, &value, 1, null) == OK && ref.invoke(pause, null, 0, null) == OK, "native calls")!;
    execute(rt, "local t = Timer.get(e); assert(t.is_paused and t.elapsed == 3); t.elapsed = 4")!;
    check(ref.invoke(get, null, 0, &value) == OK && elapsed == 4, "observe script writes from native code")!;
    check(ref.invoke(wrong, null, 0, null) == INVALID_RECEIVER, "reject stopwatch method on timer")!;
    check(ref.invoke(null, null, 0, null) == INVALID_METHOD, "reject missing method")!;
    execute(rt, "Timer.remove(e); fresh = Timer.set(e, Timer.new())")!;
    check(ref.invoke(pause, null, 0, null) == STALE_RECEIVER, "reject old attachment")!;
    ref = entity.@ref(Timer).raw;
    execute(rt, "assert(not fresh.is_paused)")!;
    check(ref.invoke(pause, null, 0, null) == OK, "new attachment is live")!;
    entity.destroy();
    check(ref.invoke(get, null, 0, &value) == STALE_RECEIVER, "dead entity invalidates native reference")!;
    execute(rt, "assert(not pcall(function() fresh:tick() end))")!;
}

fn float read_delta(void* user) @local => *(float*)user;

fn void? execute(Runtime* rt, String source) @local
{
    if (!scripts::run_chunk(rt, source, "time bindings"))
    {
        check(false, script::error(rt).str_view())!;
    }
}

const String COMPONENTS @local = `
    local T = Component.find("glint.time.Timer")
    assert(e:has(T) and not pcall(e.has, e, table.clone(Timer)))
    assert(e:set(Timer, 3, "once").duration == 3 and e:get(T).duration == 3)
    assert(not pcall(e.set, e, Timer, 2, "bad") and e:try_get(Timer).duration == 3)
    assert(Timer.set(e).duration == 0)
    local timer = Timer.set(e, 2, "repeating")
    assert(not pcall(Timer.set, e, 3, "invalid") and timer.duration == 2)
    assert(Timer.has(e) and timer:tick().elapsed == 0.25)
    assert(timer:tick(1.75).is_finished and timer.times_finished_this_tick == 1)
    assert(timer:tick(0.5).elapsed == 0.5 and not timer.just_finished)
    assert(timer:pause():tick(3) == timer and timer.is_paused and timer.elapsed == 0.5)
    local other = T.get(e)
    other:unpause()
    other.elapsed = 1
    timer.duration = 4
    timer.mode = "once"
    assert(other.mode == "once" and timer.remaining == 3 and timer.fraction == 0.25)
    assert(not pcall(function() timer.mode = "invalid" end) and timer.mode == "once")
    assert(not pcall(function() Timer.new(1, "invalid") end) and TimerMode == nil)
    assert(not pcall(function() timer.is_finished = true end))
    assert(not pcall(function() timer.times_finished_this_tick = 1 end))
    assert(not pcall(function() return timer.stopwatch end))
    assert(not timer:reset():almost_finish().is_finished)
    assert(timer:finish().just_finished)
    T.remove(e)
    assert(not Timer.has(e))
    local current = Timer.set(e, Timer.new(10, "once"))
    local ok, err = pcall(function() timer:pause() end)
    assert(not ok and string.find(err, "no longer exists") and not current.is_paused)
    assert(not pcall(function() return other.elapsed end))
    Timer.remove(e)
    T.set(e, {duration = 5, mode = "once"})
    assert(not pcall(function() current.duration = 0 end) and Timer.get(e).duration == 5)

    local watch = Stopwatch.new()
    watch.elapsed = 7
    local copy = Stopwatch.set(e, watch)
    watch:reset()
    assert(copy.elapsed == 7 and Stopwatch.get(e).elapsed == 7)
    Stopwatch.remove(e)
    assert(not Stopwatch.has(e))
    Stopwatch.set(e, Stopwatch.new())
    assert(not pcall(function() copy.elapsed = 1 end))
    assert(not pcall(function() return copy.elapsed end) and Stopwatch.get(e).elapsed == 0)
`;
