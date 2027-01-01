module glint::tests::timers;
import glint::modules::time;
import std::io;

fn int run(int argc, char** argv) @export("gtest_time_run")
{
    if (!@ok(stopwatch_tests()) || !@ok(once_tests()) || !@ok(repeating_tests()))
    {
        return 1;
    }
    return 0;
}

fn void? stopwatch_tests() @local
{
    Stopwatch watch;
    check(watch.elapsed == 0 && !watch.paused, "stopwatch starts unpaused at zero")!;
    watch.tick(0.5f).pause().tick(3);
    check(watch.elapsed == 0.5f && watch.paused, "paused stopwatch ignores ticks")!;
    watch.reset();
    check(watch.elapsed == 0 && watch.paused, "stopwatch reset preserves pause")!;
    watch.unpause();
    watch.elapsed = 2;
    check(watch.tick(0.25f).elapsed == 2.25f, "stopwatch advances from assigned elapsed time")!;
}

fn void? once_tests() @local
{
    Timer timer;
    timer.init(2, ONCE);
    timer.tick(0.5f);
    check(timer.get_elapsed() == 0.5f && timer.remaining() == 1.5f && timer.fraction() == 0.25f,
        "progress tracks elapsed time")!;
    timer.pause().tick(3);
    check(!timer.finished && !timer.just_finished(), "paused timer cannot finish")!;
    timer.unpause().tick(3);
    check(timer.finished && timer.times_finished == 1 && timer.get_elapsed() == 2,
        "one-shot timer clamps at its deadline")!;
    timer.tick(1);
    check(timer.finished && !timer.just_finished(), "only the first completion raises the edge")!;
    timer.pause().reset();
    check(!timer.finished && timer.is_paused() && timer.get_elapsed() == 0, "timer reset preserves pause")!;
    timer.unpause().almost_finish();
    check(!timer.finished && timer.get_elapsed() < timer.duration, "almost_finish stops before the deadline")!;
    check(timer.finish().finished && timer.just_finished(), "finish advances to the deadline")!;
    timer.reset().set_elapsed(1);
    timer.duration = 1;
    check(!timer.finished && timer.tick(0).finished, "duration change takes effect on the next tick")!;
}

fn void? repeating_tests() @local
{
    Timer timer;
    timer.init(2, REPEATING);
    timer.tick(4.5f);
    check(timer.finished && timer.times_finished == 2 && timer.get_elapsed() == 0.5f,
        "repeating timer counts every completion")!;
    timer.pause().tick(1);
    check(!timer.finished && !timer.just_finished() && timer.get_elapsed() == 0.5f,
        "paused tick clears the completion edge without advancing")!;
    timer.unpause().tick(1);
    check(!timer.finished && timer.get_elapsed() == 1.5f, "resume from partial progress")!;
    timer.tick(0.5f);
    check(timer.finished && timer.times_finished == 1 && timer.get_elapsed() == 0, "wrap at the deadline")!;
    timer.tick(8589934592.0f);
    check(timer.times_finished == uint::max, "completion count saturates at the uint boundary")!;
    timer.duration = 0;
    timer.tick(0.1f);
    check(timer.finished && timer.times_finished == uint::max && timer.fraction() == 0,
        "zero duration has defined fraction and saturated count")!;
    timer.mode = ONCE;
    timer.reset().tick(0);
    check(timer.finished && timer.times_finished == 1, "zero duration in once mode finishes once")!;
}

faultdef FAILED;

fn void? check(bool ok, String message) @private
{
    if (!ok)
    {
        io::eprintfn("time: %s", message);
        return FAILED~;
    }
}
