module glint::modules::time;
import glint::meta;

struct Stopwatch @Component("glint.time.Stopwatch") @DefaultConstructor
{
    float elapsed;
    bool paused @Ignore;
}

fn Stopwatch* Stopwatch.tick_frame(&self, CallContext context, OptionalArg{float} dt) @Method @Name("tick")
{
    return self.tick(dt.present ? dt.value : frame_delta(context.world));
}

fn Stopwatch* Stopwatch.tick(&self, float dt)
{
    if (!self.paused)
    {
        self.elapsed += dt;
    }
    return self;
}

fn Stopwatch* Stopwatch.reset(&self) @Method
{
    self.elapsed = 0.0f;
    return self;
}

fn Stopwatch* Stopwatch.pause(&self) @Method
{
    self.paused = true;
    return self;
}

fn Stopwatch* Stopwatch.unpause(&self) @Method
{
    self.paused = false;
    return self;
}

fn bool Stopwatch.is_paused(&self) @Method => self.paused;
