module glint::modules::time;
import glint::meta, luau;

// Keep the existing Luau adapter and reflected fields on the same public name.
attrmacro @ReadOnlyField(name) @local = meta::@ReadOnly, meta::@Name(name), luau::@ReadOnlyAs(name);

struct FrameTime
{
    float delta;
}

struct Stopwatch meta::@Component("gtime_Stopwatch")
{
    float elapsed luau::@Field;
    bool paused meta::@Ignore;
}

enum Mode : int
{
    ONCE,
    REPEATING,
}

struct Timer meta::@Component("gtime_Timer")
{
    Stopwatch stopwatch meta::@Ignore;
    float duration luau::@Field;
    uint times_finished @ReadOnlyField("times_finished_this_tick");
    Mode mode luau::@Field;
    bool finished @ReadOnlyField("is_finished");
}

extern fn Stopwatch new_stopwatch() @cname("gtime_Stopwatch_new");
extern fn Stopwatch* reset_stopwatch(Stopwatch* value) @cname("gtime_Stopwatch_reset");
extern fn Stopwatch* set_stopwatch_elapsed(Stopwatch* value, float elapsed) @cname("gtime_Stopwatch_set_elapsed");
extern fn Stopwatch* pause_stopwatch(Stopwatch* value) @cname("gtime_Stopwatch_pause");
extern fn Stopwatch* unpause_stopwatch(Stopwatch* value) @cname("gtime_Stopwatch_unpause");
extern fn Stopwatch* tick_stopwatch(Stopwatch* value, float dt) @cname("gtime_Stopwatch_tick");
extern fn Timer new_timer(float duration, Mode mode) @cname("gtime_Timer_new");
extern fn Timer* reset_timer(Timer* value) @cname("gtime_Timer_reset");
extern fn Timer* set_timer_duration(Timer* value, float duration) @cname("gtime_Timer_set_duration");
extern fn Timer* set_timer_mode(Timer* value, Mode mode) @cname("gtime_Timer_set_mode");
extern fn Timer* set_timer_elapsed(Timer* value, float elapsed) @cname("gtime_Timer_set_elapsed");
extern fn Timer* pause_timer(Timer* value) @cname("gtime_Timer_pause");
extern fn Timer* unpause_timer(Timer* value) @cname("gtime_Timer_unpause");
extern fn Timer* finish(Timer* value) @cname("gtime_Timer_finish");
extern fn Timer* almost_finish(Timer* value) @cname("gtime_Timer_almost_finish");
extern fn Timer* tick_timer(Timer* value, float dt) @cname("gtime_Timer_tick");
extern fn float remaining(Timer* value) @cname("gtime_Timer_remaining");
extern fn float fraction(Timer* value) @cname("gtime_Timer_fraction");
extern fn bool just_finished(Timer* value) @cname("gtime_Timer_just_finished");
extern fn bool is_paused(Timer* value) @cname("gtime_Timer_is_paused");
