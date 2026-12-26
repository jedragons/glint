module glint::modules::time;
import glint::ecs, glint::modules::script, luau;

// C ABI from time.h.
struct Stopwatch
{
    float elapsed;
    bool paused;
}

enum Mode : int { ONCE, REPEATING }

struct Timer
{
    Stopwatch stopwatch;
    float duration;
    uint times_finished;
    Mode mode;
    bool finished;
}

extern fn Stopwatch new_stopwatch() @local @cname("gtime_Stopwatch_new");
extern fn Stopwatch* reset_stopwatch(Stopwatch* value) @local @cname("gtime_Stopwatch_reset");
extern fn Stopwatch* pause_stopwatch(Stopwatch* value) @local @cname("gtime_Stopwatch_pause");
extern fn Stopwatch* unpause_stopwatch(Stopwatch* value) @local @cname("gtime_Stopwatch_unpause");
extern fn Stopwatch* tick_stopwatch(Stopwatch* value, float dt) @local @cname("gtime_Stopwatch_tick");
extern fn Timer new_timer(float duration, Mode mode) @local @cname("gtime_Timer_new");
extern fn Timer* reset_timer(Timer* value) @local @cname("gtime_Timer_reset");
extern fn Timer* pause_timer(Timer* value) @local @cname("gtime_Timer_pause");
extern fn Timer* unpause_timer(Timer* value) @local @cname("gtime_Timer_unpause");
extern fn Timer* finish(Timer* value) @local @cname("gtime_Timer_finish");
extern fn Timer* almost_finish(Timer* value) @local @cname("gtime_Timer_almost_finish");
extern fn Timer* tick_timer(Timer* value, float dt) @local @cname("gtime_Timer_tick");
extern fn float remaining(Timer* value) @local @cname("gtime_Timer_remaining");
extern fn float fraction(Timer* value) @local @cname("gtime_Timer_fraction");
extern fn bool just_finished(Timer* value) @local @cname("gtime_Timer_just_finished");
extern fn bool is_paused(Timer* value) @local @cname("gtime_Timer_is_paused");

alias FrameTimeFn = fn float(void* user);

struct Clock @local
{
    FrameTimeFn frame_time;
    void* user;
}

struct Bindings @local
{
    World* world;
    Clock clock;
    Component timer, stopwatch;
}

<* Each handle remembers its own clock and component ID across rebinding. *>
struct TimerRef @local @tag("luau", "glint.Timer")
{
    Entity entity;
    Component component;
    Clock clock;
    Timer value;
}

struct StopwatchRef @local @tag("luau", "glint.Stopwatch")
{
    Entity entity;
    Component component;
    Clock clock;
    Stopwatch value;
}

<* Register in a protected frame. World and clock data must outlive the VM. *>
fn bool install(Lua* lua, World* world, FrameTimeFn clock, void* user) @export("gtime_bindings_install")
{
    if (!lua || !world) return false;
    Bindings args = { .world = world, .clock = { clock, user } };
    return @ok(lua.exec_raw(&install_protected, &args));
}

fn int install_protected(Lua* lua) @local
{
    Bindings* args = lua.context();
    if (!bind(lua, args.world, args.clock.frame_time, args.clock.user)) lua.raise("could not register time components");
    return 0;
}

<* Bind constructors to this world. Instance methods resolve the receiver's original world. *>
fn bool bind(Lua* lua, World* world, FrameTimeFn clock, void* user) @export("gtime_bindings_bind")
{
    if (!lua || !world) return false;
    Component timer = world.register_component("gtime_Timer", Timer::size, null);
    Component stopwatch = world.register_component("gtime_Stopwatch", Stopwatch::size, null);
    if (!timer || !stopwatch) return false;

    Bindings* ctx = lua.create_userdata(Bindings);
    *ctx = { world, { clock, user }, timer, stopwatch };
    int context = lua.top();

    lua.register_userdata_type(TimerRef, {
        { "__index", &timer_index }, { "__newindex", &timer_newindex }, { "tick", &timer_tick },
        { "reset", chain(TimerRef, &reset_timer) }, { "pause", chain(TimerRef, &pause_timer) },
        { "unpause", chain(TimerRef, &unpause_timer) }, { "finish", chain(TimerRef, &finish) },
        { "almost_finish", chain(TimerRef, &almost_finish) },
    });
    lua.set_global_table("Timer", {
        { "new", &timer_new }, { "set", &timer_set }, { "get", &timer_get },
        { "has", &timer_has }, { "remove", &timer_remove },
    }, context);

    lua.register_userdata_type(StopwatchRef, {
        { "__index", &stopwatch_index }, { "__newindex", &stopwatch_newindex }, { "tick", &stopwatch_tick },
        { "reset", chain(StopwatchRef, &reset_stopwatch) }, { "pause", chain(StopwatchRef, &pause_stopwatch) },
        { "unpause", chain(StopwatchRef, &unpause_stopwatch) }, { "is_paused", &stopwatch_paused },
    });
    lua.set_global_table("Stopwatch", {
        { "new", &stopwatch_new }, { "set", &stopwatch_set }, { "get", &stopwatch_get },
        { "has", &stopwatch_has }, { "remove", &stopwatch_remove },
    }, context);
    lua.pop();

    lua.create_table(2);
    lua.set("once", (int)Mode.ONCE);
    lua.set("repeating", (int)Mode.REPEATING);
    lua.set_global("TimerMode");
    return true;
}

<* Mutating methods return the original receiver to support chaining. *>
macro CFunction chain($Ref, $action) @local
{
    return fn int(Lua* lua)
    {
        $action(lua.borrow_userdata($Ref, 1).resolve(lua));
        lua.set_top(1);
        return 1;
    };
}

fn Timer* TimerRef.resolve(&self, Lua* lua)
{
    if (!self.entity.world) return &self.value;
    Timer* timer = self.entity.get(self.component);
    if (!timer) lua.raise("Timer component no longer exists");
    return timer;
}

fn Stopwatch* StopwatchRef.resolve(&self, Lua* lua)
{
    if (!self.entity.world) return &self.value;
    Stopwatch* stopwatch = self.entity.get(self.component);
    if (!stopwatch) lua.raise("Stopwatch component no longer exists");
    return stopwatch;
}

fn Mode check_mode(Lua* lua, int index) @local
{
    int mode = lua.check_int(index);
    if (mode != (int)Mode.ONCE && mode != (int)Mode.REPEATING) lua.arg_error(index, "invalid timer mode");
    return (Mode)mode;
}

fn float Clock.delta(self, Lua* lua)
{
    if (!lua.is_none_or_nil(2)) return lua.check_float(2);
    return self.frame_time ? self.frame_time(self.user) : 0;
}

fn int timer_new(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Timer value = new_timer(lua.check_float(1), check_mode(lua, 2));
    TimerRef* ref = lua.create_userdata(TimerRef);
    ref.clock = ctx.clock;
    ref.value = value;
    return 1;
}

fn int stopwatch_new(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    StopwatchRef* ref = lua.create_userdata(StopwatchRef);
    ref.clock = ctx.clock;
    ref.value = new_stopwatch();
    return 1;
}

fn int timer_set(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Entity entity = script::check_live_entity(lua, ctx.world);
    Timer value = lua.is_userdata(2) ? *lua.borrow_userdata(TimerRef, 2).resolve(lua)
                                    : new_timer(lua.check_float(2), check_mode(lua, 3));
    TimerRef* ref = lua.create_userdata(TimerRef);
    if (!entity.set(ctx.timer, &value)) lua.raise("could not allocate Timer component");
    *ref = { .entity = entity, .component = ctx.timer, .clock = ctx.clock };
    return 1;
}

fn int stopwatch_set(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Entity entity = script::check_live_entity(lua, ctx.world);
    Stopwatch value = lua.is_none_or_nil(2) ? new_stopwatch() : *lua.borrow_userdata(StopwatchRef, 2).resolve(lua);
    StopwatchRef* ref = lua.create_userdata(StopwatchRef);
    if (!entity.set(ctx.stopwatch, &value)) lua.raise("could not allocate Stopwatch component");
    *ref = { .entity = entity, .component = ctx.stopwatch, .clock = ctx.clock };
    return 1;
}

fn int timer_get(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Entity entity = script::check_live_entity(lua, ctx.world);
    if (!entity.get(ctx.timer)) lua.raise("Timer component does not exist");
    TimerRef* ref = lua.create_userdata(TimerRef);
    *ref = { .entity = entity, .component = ctx.timer, .clock = ctx.clock };
    return 1;
}

fn int stopwatch_get(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Entity entity = script::check_live_entity(lua, ctx.world);
    if (!entity.get(ctx.stopwatch)) lua.raise("Stopwatch component does not exist");
    StopwatchRef* ref = lua.create_userdata(StopwatchRef);
    *ref = { .entity = entity, .component = ctx.stopwatch, .clock = ctx.clock };
    return 1;
}

fn int timer_has(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    lua.pack(script::check_live_entity(lua, ctx.world).get(ctx.timer) != null);
    return 1;
}

fn int stopwatch_has(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    lua.pack(script::check_live_entity(lua, ctx.world).get(ctx.stopwatch) != null);
    return 1;
}

fn int timer_remove(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    script::check_live_entity(lua, ctx.world).remove(ctx.timer);
    return 0;
}

fn int stopwatch_remove(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    script::check_live_entity(lua, ctx.world).remove(ctx.stopwatch);
    return 0;
}

fn int timer_index(Lua* lua) @local
{
    Timer* timer = lua.borrow_userdata(TimerRef, 1).resolve(lua);
    switch (lua.check_string(2))
    {
        case "duration": lua.pack(timer.duration);
        case "mode": lua.pack((int)timer.mode);
        case "elapsed": lua.pack(timer.stopwatch.elapsed);
        case "times_finished_this_tick": lua.pack((int)timer.times_finished);
        case "is_finished": lua.pack(timer.finished);
        case "just_finished": lua.pack(just_finished(timer));
        case "is_paused": lua.pack(is_paused(timer));
        case "remaining": lua.pack(remaining(timer));
        case "fraction": lua.pack(fraction(timer));
        default:
            lua.get_metatable(TimerRef::get_tag("luau"));
            lua.get_field(-1, lua.check_zstring(2));
    }
    return 1;
}

fn int timer_newindex(Lua* lua) @local
{
    Timer* timer = lua.borrow_userdata(TimerRef, 1).resolve(lua);
    switch (lua.check_string(2))
    {
        case "duration": timer.duration = lua.check_float(3);
        case "mode": timer.mode = check_mode(lua, 3);
        case "elapsed": timer.stopwatch.elapsed = lua.check_float(3);
        default: lua.raisef("Timer field '%s' is read-only or unknown", lua.check_zstring(2));
    }
    return 0;
}

fn int stopwatch_index(Lua* lua) @local
{
    Stopwatch* watch = lua.borrow_userdata(StopwatchRef, 1).resolve(lua);
    if (lua.check_string(2) == "elapsed")
    {
        lua.pack(watch.elapsed);
    }
    else
    {
        lua.get_metatable(StopwatchRef::get_tag("luau"));
        lua.get_field(-1, lua.check_zstring(2));
    }
    return 1;
}

fn int stopwatch_newindex(Lua* lua) @local
{
    Stopwatch* watch = lua.borrow_userdata(StopwatchRef, 1).resolve(lua);
    if (lua.check_string(2) != "elapsed") lua.raisef("unknown Stopwatch field '%s'", lua.check_zstring(2));
    watch.elapsed = lua.check_float(3);
    return 0;
}

fn int timer_tick(Lua* lua) @local
{
    TimerRef* ref = lua.borrow_userdata(TimerRef, 1);
    float dt = ref.clock.delta(lua);
    tick_timer(ref.resolve(lua), dt);
    lua.set_top(1);
    return 1;
}

fn int stopwatch_tick(Lua* lua) @local
{
    StopwatchRef* ref = lua.borrow_userdata(StopwatchRef, 1);
    float dt = ref.clock.delta(lua);
    tick_stopwatch(ref.resolve(lua), dt);
    lua.set_top(1);
    return 1;
}

fn int stopwatch_paused(Lua* lua) @local
{
    lua.pack(lua.borrow_userdata(StopwatchRef, 1).resolve(lua).paused);
    return 1;
}
