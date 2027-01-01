module glint::modules::time;
import glint::meta;

enum Mode : int
{
    ONCE,
    REPEATING,
}

struct Timer @Component("glint.time.Timer") @DefaultConstructor
{
    Stopwatch stopwatch @Ignore;
    float duration;
    uint times_finished @ReadOnly @Name("times_finished_this_tick");
    Mode mode;
    bool finished @ReadOnly @Name("is_finished");
}

fn void Timer.init(&self, float duration, Mode mode) @Constructor
{
    *self = { .duration = duration, .mode = mode };
}

<* Omit dt to advance by the current world's frame delta, in seconds. *>
fn Timer* Timer.tick_frame(&self, CallContext context, OptionalArg{float} dt) @Method @Name("tick")
{
    return self.tick(dt.present ? dt.value : frame_delta(context.world));
}

fn Timer* Timer.tick(&self, float dt)
{
    self.times_finished = 0;
    if (self.mode == REPEATING)
    {
        self.finished = false;
    }
    if (self.finished || self.is_paused())
    {
        return self;
    }

    self.stopwatch.tick(dt);
    self.finished = self.stopwatch.elapsed >= self.duration;
    if (!self.finished)
    {
        return self;
    }

    if (self.mode == ONCE)
    {
        self.times_finished = 1;
        self.stopwatch.elapsed = self.duration;
    }
    else if (self.duration == 0.0f)
    {
        self.times_finished = uint::max;
        self.stopwatch.elapsed = 0.0f;
    }
    else
    {
        self.times_finished = completion_count(self.stopwatch.elapsed / self.duration);
        self.stopwatch.elapsed = remainderf(self.stopwatch.elapsed, self.duration);
    }
    return self;
}

fn Timer* Timer.reset(&self) @Method
{
    self.stopwatch.reset();
    self.finished = false;
    self.times_finished = 0;
    return self;
}

fn Timer* Timer.pause(&self) @Method
{
    self.stopwatch.pause();
    return self;
}

fn Timer* Timer.unpause(&self) @Method
{
    self.stopwatch.unpause();
    return self;
}

fn Timer* Timer.finish(&self) @Method => self.tick(self.remaining());

fn Timer* Timer.almost_finish(&self) @Method => self.tick(nextafterf(self.remaining(), -float::inf));

fn float Timer.remaining(&self) @Get("remaining") => self.duration - self.stopwatch.elapsed;

fn float Timer.fraction(&self) @Get("fraction")
{
    return self.duration == 0.0f ? 0.0f : self.stopwatch.elapsed / self.duration;
}

fn bool Timer.just_finished(&self) @Get("just_finished") => self.times_finished > 0;

fn bool Timer.is_paused(&self) @Get("is_paused") => self.stopwatch.paused;

fn float Timer.get_elapsed(&self) @Get("elapsed") => self.stopwatch.elapsed;

fn void Timer.set_elapsed(&self, float elapsed) @Set("elapsed")
{
    self.stopwatch.elapsed = elapsed;
}

fn uint completion_count(float count) @local
{
    // The first float outside the uint range is 2^32. Guard the conversion.
    if (count >= 4294967296.0f)
    {
        return uint::max;
    }
    return count > 0.0f ? (uint)count : 0;
}

extern fn float nextafterf(float value, float toward) @cname("nextafterf");
extern fn float remainderf(float value, float divisor) @cname("remainderf");
