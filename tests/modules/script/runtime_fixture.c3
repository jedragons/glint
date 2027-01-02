module glint::tests::runtime_fixture;
import glint::ecs, glint::modules::script, glint::tests::allocator, std::io;

faultdef FAILED;

struct Fixture
{
    Allocations allocations;
    Allocator* alloc;
    World* world;
    Runtime* rt;
}

alias Test = fn void?(Fixture* fixture);

struct Case
{
    String name;
    Test test;
    bool unbound;
}

fn int run_cases(Case[] cases)
{
    int status;
    foreach (entry : cases)
    {
        Fixture fixture;
        fixture.alloc = allocator::new_test_allocator(&fixture.allocations);
        bool passed = @ok(fixture.init(entry.unbound)) && @ok(entry.test(&fixture));
        if (fixture.rt != null)
        {
            script::destroy_runtime(fixture.alloc, fixture.rt);
        }
        if (fixture.world != null)
        {
            fixture.world.free();
        }
        if (allocator::free_test_allocator(fixture.alloc) != 0 || !passed)
        {
            io::eprintfn("Failed: %s", entry.name);
            status = 1;
        }
    }
    return status;
}

fn void? check(bool ok, String message)
{
    if (!ok)
    {
        io::eprintfn("Script test failed: %s", message);
        return FAILED~;
    }
}

fn String diagnostic(Runtime* rt)
{
    ZString message = script::error(rt);
    return message != null ? message.str_view() : "";
}

fn void? execute(Allocator* alloc, Runtime* rt, String source, ZString name)
{
    if (!script::run(alloc, rt, source.ptr, (usz)source.len, name))
    {
        io::eprintfn("%s: %s\n%s", name, diagnostic(rt), source);
        return FAILED~;
    }
}

fn void? Fixture.eval(&self, String source, ZString name = "test")
{
    execute(self.alloc, self.rt, source, name)!;
}

fn void? Fixture.init(&self, bool unbound)
{
    self.rt = script::new_runtime(self.alloc);
    check(self.rt != null, "create runtime")!;
    if (!unbound)
    {
        self.world = ecs::new_world(self.alloc);
        check(self.world != null, "create world")!;
        check(script::bind_world(self.rt, self.world), "bind world")!;
    }
}
