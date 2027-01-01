module glint::modules::time;
import glint::ecs, glint::runtime;

struct FrameTime
{
    float delta;
}

alias FrameTimeFn = fn float(void* user);
alias FallbackClock = fn float();

struct Host
{
    FrameTimeFn frame_time;
    void* user;
}

fn Module descriptor() @export("gtime_module")
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = Module::size,
        .name = "glint.time",
        .bind = &bind,
    };
}

<* The game drives the world clock. Hosts may override reads with a Host callback. *>
fn bool set_frame_delta(World* world, float delta)
{
    FrameTime* clock = frame_clock(world);
    if (!clock)
    {
        Component id = world.register_context("gtime_FrameTime", FrameTime::size, null);
        clock = world.set_context(id, null);
        if (!clock)
        {
            return false;
        }
    }
    clock.delta = delta;
    return true;
}

fn float frame_delta(World* world, FallbackClock fallback = null)
{
    if (!world)
    {
        return 0.0f;
    }
    Host* host = world.get_context(world.find_context("gtime_Host"));
    if (host)
    {
        return host.frame_time ? host.frame_time(host.user) : 0.0f;
    }
    FrameTime* clock = frame_clock(world);
    if (clock)
    {
        return clock.delta;
    }
    return fallback ? fallback() : 0.0f;
}

fn FrameTime* frame_clock(World* world) @local => world.get_context(world.find_context("gtime_FrameTime"));

fn void bind(Binder* binder, void* user) @local
{
    binder.@declare(Mode, "TimerMode");
    binder.@declare(Stopwatch);
    binder.@declare(Timer);
}
