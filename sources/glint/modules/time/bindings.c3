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
fn bool install(State* l, World* world, FrameTimeFn clock, void* user) @export("gtime_bindings_install")
{
    if (!l || !world) return false;
    Bindings args = { .world = world, .clock = { clock, user } };
    return @ok(l.protect(&install_protected, &args));
}

fn int install_protected(State* l) @local
{
    Bindings* args = l.context();
    if (!bind(l, args.world, args.clock.frame_time, args.clock.user)) l.raise("could not register time components");
    return 0;
}

<* Bind constructors to this world. Instance methods resolve the receiver's original world. *>
fn bool bind(State* l, World* world, FrameTimeFn clock, void* user) @export("gtime_bindings_bind")
{
    if (!l || !world) return false;
    Component timer = world.register_component("gtime_Timer", Timer::size, null);
    Component stopwatch = world.register_component("gtime_Stopwatch", Stopwatch::size, null);
    if (!timer || !stopwatch) return false;

    Bindings* ctx = l.new_userdata(Bindings);
    *ctx = { world, { clock, user }, timer, stopwatch };
    int context = l.top();

    l.register_type(TimerRef, {
        { "__index", &timer_index }, { "__newindex", &timer_newindex }, { "tick", &timer_tick },
        { "reset", chain(TimerRef, &reset_timer) }, { "pause", chain(TimerRef, &pause_timer) },
        { "unpause", chain(TimerRef, &unpause_timer) }, { "finish", chain(TimerRef, &finish) },
        { "almost_finish", chain(TimerRef, &almost_finish) },
    });
    l.namespace("Timer", {
        { "new", &timer_new }, { "set", &timer_set }, { "get", &timer_get },
        { "has", &timer_has }, { "remove", &timer_remove },
    }, context);

    l.register_type(StopwatchRef, {
        { "__index", &stopwatch_index }, { "__newindex", &stopwatch_newindex }, { "tick", &stopwatch_tick },
        { "reset", chain(StopwatchRef, &reset_stopwatch) }, { "pause", chain(StopwatchRef, &pause_stopwatch) },
        { "unpause", chain(StopwatchRef, &unpause_stopwatch) }, { "is_paused", &stopwatch_paused },
    });
    l.namespace("Stopwatch", {
        { "new", &stopwatch_new }, { "set", &stopwatch_set }, { "get", &stopwatch_get },
        { "has", &stopwatch_has }, { "remove", &stopwatch_remove },
    }, context);
    l.pop();

    l.new_table(2);
    l.field("once", (int)Mode.ONCE);
    l.field("repeating", (int)Mode.REPEATING);
    l.set_global("TimerMode");
    return true;
}

<* Mutating methods return the original receiver to support chaining. *>
macro CFunction chain($Ref, $action) @local
{
    return fn int(State* l)
    {
        $action(l.check_userdata($Ref, 1).resolve(l));
        l.set_top(1);
        return 1;
    };
}

fn Timer* TimerRef.resolve(&self, State* l)
{
    if (!self.entity.world) return &self.value;
    Timer* timer = self.entity.get(self.component);
    if (!timer) l.raise("Timer component no longer exists");
    return timer;
}

fn Stopwatch* StopwatchRef.resolve(&self, State* l)
{
    if (!self.entity.world) return &self.value;
    Stopwatch* stopwatch = self.entity.get(self.component);
    if (!stopwatch) l.raise("Stopwatch component no longer exists");
    return stopwatch;
}

fn Mode check_mode(State* l, int index) @local
{
    int mode = l.check_int(index);
    if (mode != (int)Mode.ONCE && mode != (int)Mode.REPEATING) l.arg_error(index, "invalid timer mode");
    return (Mode)mode;
}

fn float Clock.delta(self, State* l)
{
    if (!l.absent(2)) return l.check_float(2);
    return self.frame_time ? self.frame_time(self.user) : 0;
}

fn int timer_new(State* l) @local
{
    Bindings* ctx = l.capture();
    Timer value = new_timer(l.check_float(1), check_mode(l, 2));
    TimerRef* ref = l.new_userdata(TimerRef);
    ref.clock = ctx.clock;
    ref.value = value;
    return 1;
}

fn int stopwatch_new(State* l) @local
{
    Bindings* ctx = l.capture();
    StopwatchRef* ref = l.new_userdata(StopwatchRef);
    ref.clock = ctx.clock;
    ref.value = new_stopwatch();
    return 1;
}

fn int timer_set(State* l) @local
{
    Bindings* ctx = l.capture();
    Entity entity = script::check_live_entity(l, ctx.world);
    Timer value = l.is_userdata(2) ? *l.check_userdata(TimerRef, 2).resolve(l)
                                    : new_timer(l.check_float(2), check_mode(l, 3));
    TimerRef* ref = l.new_userdata(TimerRef);
    if (!entity.set(ctx.timer, &value)) l.raise("could not allocate Timer component");
    *ref = { .entity = entity, .component = ctx.timer, .clock = ctx.clock };
    return 1;
}

fn int stopwatch_set(State* l) @local
{
    Bindings* ctx = l.capture();
    Entity entity = script::check_live_entity(l, ctx.world);
    Stopwatch value = l.absent(2) ? new_stopwatch() : *l.check_userdata(StopwatchRef, 2).resolve(l);
    StopwatchRef* ref = l.new_userdata(StopwatchRef);
    if (!entity.set(ctx.stopwatch, &value)) l.raise("could not allocate Stopwatch component");
    *ref = { .entity = entity, .component = ctx.stopwatch, .clock = ctx.clock };
    return 1;
}

fn int timer_get(State* l) @local
{
    Bindings* ctx = l.capture();
    Entity entity = script::check_live_entity(l, ctx.world);
    if (!entity.get(ctx.timer)) l.raise("Timer component does not exist");
    TimerRef* ref = l.new_userdata(TimerRef);
    *ref = { .entity = entity, .component = ctx.timer, .clock = ctx.clock };
    return 1;
}

fn int stopwatch_get(State* l) @local
{
    Bindings* ctx = l.capture();
    Entity entity = script::check_live_entity(l, ctx.world);
    if (!entity.get(ctx.stopwatch)) l.raise("Stopwatch component does not exist");
    StopwatchRef* ref = l.new_userdata(StopwatchRef);
    *ref = { .entity = entity, .component = ctx.stopwatch, .clock = ctx.clock };
    return 1;
}

fn int timer_has(State* l) @local
{
    Bindings* ctx = l.capture();
    l.push(script::check_live_entity(l, ctx.world).get(ctx.timer) != null);
    return 1;
}

fn int stopwatch_has(State* l) @local
{
    Bindings* ctx = l.capture();
    l.push(script::check_live_entity(l, ctx.world).get(ctx.stopwatch) != null);
    return 1;
}

fn int timer_remove(State* l) @local
{
    Bindings* ctx = l.capture();
    script::check_live_entity(l, ctx.world).remove(ctx.timer);
    return 0;
}

fn int stopwatch_remove(State* l) @local
{
    Bindings* ctx = l.capture();
    script::check_live_entity(l, ctx.world).remove(ctx.stopwatch);
    return 0;
}

fn int timer_index(State* l) @local
{
    Timer* timer = l.check_userdata(TimerRef, 1).resolve(l);
    switch (l.check_string(2))
    {
        case "duration": l.push(timer.duration);
        case "mode": l.push((int)timer.mode);
        case "elapsed": l.push(timer.stopwatch.elapsed);
        case "times_finished_this_tick": l.push((int)timer.times_finished);
        case "is_finished": l.push(timer.finished);
        case "just_finished": l.push(just_finished(timer));
        case "is_paused": l.push(is_paused(timer));
        case "remaining": l.push(remaining(timer));
        case "fraction": l.push(fraction(timer));
        default:
            l.get_metatable(TimerRef::get_tag("luau"));
            l.get_field(-1, l.check_zstring(2));
    }
    return 1;
}

fn int timer_newindex(State* l) @local
{
    Timer* timer = l.check_userdata(TimerRef, 1).resolve(l);
    switch (l.check_string(2))
    {
        case "duration": timer.duration = l.check_float(3);
        case "mode": timer.mode = check_mode(l, 3);
        case "elapsed": timer.stopwatch.elapsed = l.check_float(3);
        default: l.raisef("Timer field '%s' is read-only or unknown", l.check_zstring(2));
    }
    return 0;
}

fn int stopwatch_index(State* l) @local
{
    Stopwatch* watch = l.check_userdata(StopwatchRef, 1).resolve(l);
    if (l.check_string(2) == "elapsed")
    {
        l.push(watch.elapsed);
    }
    else
    {
        l.get_metatable(StopwatchRef::get_tag("luau"));
        l.get_field(-1, l.check_zstring(2));
    }
    return 1;
}

fn int stopwatch_newindex(State* l) @local
{
    Stopwatch* watch = l.check_userdata(StopwatchRef, 1).resolve(l);
    if (l.check_string(2) != "elapsed") l.raisef("unknown Stopwatch field '%s'", l.check_zstring(2));
    watch.elapsed = l.check_float(3);
    return 0;
}

fn int timer_tick(State* l) @local
{
    TimerRef* ref = l.check_userdata(TimerRef, 1);
    float dt = ref.clock.delta(l);
    tick_timer(ref.resolve(l), dt);
    l.set_top(1);
    return 1;
}

fn int stopwatch_tick(State* l) @local
{
    StopwatchRef* ref = l.check_userdata(StopwatchRef, 1);
    float dt = ref.clock.delta(l);
    tick_stopwatch(ref.resolve(l), dt);
    l.set_top(1);
    return 1;
}

fn int stopwatch_paused(State* l) @local
{
    l.push(l.check_userdata(StopwatchRef, 1).resolve(l).paused);
    return 1;
}
