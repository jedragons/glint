module glint::modules::time;
import glint::ecs, glint::modules::script, luau;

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
struct TimerRef @local luau::@Type("glint.Timer")
{
    Entity entity;
    Component component;
    Clock clock;
    Timer value;
}

struct StopwatchRef @local luau::@Type("glint.Stopwatch")
{
    Entity entity;
    Component component;
    Clock clock;
    Stopwatch value;
}

<* Register in a protected frame. World and clock data must outlive the VM. *>
fn bool install(Lua* lua, World* world, FrameTimeFn clock, void* user) @export("gtime_bindings_install")
{
    if (!lua || !world)
    {
        return false;
    }
    Bindings args = { .world = world, .clock = { clock, user } };
    return @ok(lua.exec_raw(&install_protected, &args));
}

fn int install_protected(Lua* lua) @local
{
    Bindings* args = lua.context();
    if (!bind(lua, args.world, args.clock.frame_time, args.clock.user))
    {
        lua.raise("could not register time components");
    }
    return 0;
}

<* Bind constructors to this world. Instance methods resolve the receiver's original world. *>
fn bool bind(Lua* lua, World* world, FrameTimeFn clock, void* user) @export("gtime_bindings_bind")
{
    if (!lua || !world)
    {
        return false;
    }
    Component timer = world.register_component("gtime_Timer", Timer::size, null);
    Component stopwatch = world.register_component("gtime_Stopwatch", Stopwatch::size, null);
    if (!timer || !stopwatch)
    {
        return false;
    }

    Bindings* ctx = lua.create_userdata(Bindings);
    *ctx = { world, { clock, user }, timer, stopwatch };
    int context = lua.top();

    lua.register_type(TimerRef);
    lua.set_global_table("Timer", {
        { "new", luau::wrap(&timer_new) },
        { "set", &timer_set },
        { "get", luau::wrap(&timer_get) },
        { "has", luau::wrap(&timer_has) },
        { "remove", luau::wrap(&timer_remove) },
    }, context);

    lua.register_type(StopwatchRef);
    lua.set_global_table("Stopwatch", {
        { "new", luau::wrap(&stopwatch_new) },
        { "set", &stopwatch_set },
        { "get", luau::wrap(&stopwatch_get) },
        { "has", luau::wrap(&stopwatch_has) },
        { "remove", luau::wrap(&stopwatch_remove) },
    }, context);
    lua.pop();
    return true;
}

fn float Clock.delta(self) => self.frame_time ? self.frame_time(self.user) : 0;

fn Timer* TimerRef.resolve(&self, Lua* lua)
{
    if (!self.entity.world)
    {
        return &self.value;
    }
    Timer* timer = self.entity.get(self.component);
    if (!timer)
    {
        lua.raise("Timer component no longer exists");
    }
    return timer;
}

fn Stopwatch* StopwatchRef.resolve(&self, Lua* lua)
{
    if (!self.entity.world)
    {
        return &self.value;
    }
    Stopwatch* stopwatch = self.entity.get(self.component);
    if (!stopwatch)
    {
        lua.raise("Stopwatch component no longer exists");
    }
    return stopwatch;
}

fn TimerRef* TimerRef.tick(&self, Lua* lua, Opt{float} dt) luau::@Method
{
    float delta = dt.present ? dt.value : self.clock.delta();
    tick_timer(self.resolve(lua), delta);
    return self;
}

fn StopwatchRef* StopwatchRef.tick(&self, Lua* lua, Opt{float} dt) luau::@Method
{
    float delta = dt.present ? dt.value : self.clock.delta();
    tick_stopwatch(self.resolve(lua), delta);
    return self;
}

fn float Timer.get_elapsed(&self) luau::@Get("elapsed") => self.stopwatch.elapsed;

fn void Timer.set_elapsed(&self, float value) luau::@Set("elapsed")
{
    self.stopwatch.elapsed = value;
}

fn float Timer.get_remaining(&self) luau::@Get("remaining") => remaining(self);
fn float Timer.get_fraction(&self) luau::@Get("fraction") => fraction(self);
fn bool Timer.get_just_finished(&self) luau::@Get("just_finished") => just_finished(self);
fn bool Timer.get_is_paused(&self) luau::@Get("is_paused") => is_paused(self);

fn Timer* Timer.reset(&self) luau::@Method => reset_timer(self);
fn Timer* Timer.pause(&self) luau::@Method => pause_timer(self);
fn Timer* Timer.unpause(&self) luau::@Method => unpause_timer(self);
fn Timer* Timer.finish(&self) luau::@Method => finish(self);
fn Timer* Timer.almost_finish(&self) luau::@Method => almost_finish(self);

fn bool Stopwatch.is_paused(&self) luau::@Method => self.paused;

fn Stopwatch* Stopwatch.reset(&self) luau::@Method => reset_stopwatch(self);
fn Stopwatch* Stopwatch.pause(&self) luau::@Method => pause_stopwatch(self);
fn Stopwatch* Stopwatch.unpause(&self) luau::@Method => unpause_stopwatch(self);

fn TimerRef timer_new(Ctx{Bindings} ctx, float duration, Mode mode) @local
{
    return { .clock = ctx.ptr.clock, .value = new_timer(duration, mode) };
}

fn StopwatchRef stopwatch_new(Ctx{Bindings} ctx) @local
{
    return { .clock = ctx.ptr.clock, .value = new_stopwatch() };
}

fn TimerRef timer_get(Lua* lua, Ctx{Bindings} ctx) @local
{
    Entity entity = script::check_live_entity(lua, ctx.ptr.world);
    if (!entity.get(ctx.ptr.timer))
    {
        lua.raise("Timer component does not exist");
    }
    return { .entity = entity, .component = ctx.ptr.timer, .clock = ctx.ptr.clock };
}

fn StopwatchRef stopwatch_get(Lua* lua, Ctx{Bindings} ctx) @local
{
    Entity entity = script::check_live_entity(lua, ctx.ptr.world);
    if (!entity.get(ctx.ptr.stopwatch))
    {
        lua.raise("Stopwatch component does not exist");
    }
    return { .entity = entity, .component = ctx.ptr.stopwatch, .clock = ctx.ptr.clock };
}

fn bool timer_has(Lua* lua, Ctx{Bindings} ctx) @local
{
    return script::check_live_entity(lua, ctx.ptr.world).get(ctx.ptr.timer) != null;
}

fn bool stopwatch_has(Lua* lua, Ctx{Bindings} ctx) @local
{
    return script::check_live_entity(lua, ctx.ptr.world).get(ctx.ptr.stopwatch) != null;
}

fn void timer_remove(Lua* lua, Ctx{Bindings} ctx) @local
{
    script::check_live_entity(lua, ctx.ptr.world).remove(ctx.ptr.timer);
}

fn void stopwatch_remove(Lua* lua, Ctx{Bindings} ctx) @local
{
    script::check_live_entity(lua, ctx.ptr.world).remove(ctx.ptr.stopwatch);
}

fn int timer_set(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Entity entity = script::check_live_entity(lua, ctx.world);
    Timer value = lua.is_userdata(2) ? *lua.borrow_userdata(TimerRef, 2).resolve(lua)
                                    : new_timer(lua.check_float(2), lua.unpack(Mode, 3));
    TimerRef* ref = lua.create_userdata(TimerRef);
    if (!entity.set(ctx.timer, &value))
    {
        lua.raise("could not allocate Timer component");
    }
    *ref = { .entity = entity, .component = ctx.timer, .clock = ctx.clock };
    return 1;
}

fn int stopwatch_set(Lua* lua) @local
{
    Bindings* ctx = lua.capture();
    Entity entity = script::check_live_entity(lua, ctx.world);
    Stopwatch value = lua.is_none_or_nil(2) ? new_stopwatch() : *lua.borrow_userdata(StopwatchRef, 2).resolve(lua);
    StopwatchRef* ref = lua.create_userdata(StopwatchRef);
    if (!entity.set(ctx.stopwatch, &value))
    {
        lua.raise("could not allocate Stopwatch component");
    }
    *ref = { .entity = entity, .component = ctx.stopwatch, .clock = ctx.clock };
    return 1;
}
