module glint::tests::javascript;
import glint::ecs, glint::modules::script::bridge, glint::modules::script::quickjs, glint::tests::allocator;

fn bool test_vm()
{
    Allocations counters;
    Allocator* memory = allocator::new_test_allocator(&counters);
    bool ok = exercise_vm(memory);
    return allocator::free_test_allocator(memory) == 0 && ok;
}

fn bool exercise_vm(Allocator* memory) @local
{
    World* world = ecs::new_world(memory);
    if (!world)
    {
        return false;
    }
    defer world.free();
    Host host = { .world = world };
    if (!host.prepare(null))
    {
        return false;
    }
    defer host.registry.free();
    Vm* vm = quickjs::create(memory, &host);
    if (!vm)
    {
        return false;
    }
    defer quickjs::destroy(vm);
    if (!quickjs::install(vm) || !quickjs::install(vm))
    {
        return false;
    }
    const String SCRIPT = `
        function rejects(fn, message) {
            try { fn(); } catch (e) {
                if (e instanceof TypeError && e.message.includes(message)) return;
                throw e;
            }
            throw Error("expected TypeError: " + message);
        }
        const actor = ecs.spawn();
        const valid = actor.valid;
        actor.state = { n: 7 };
        actor.read = () => actor.state.n;
        if (!valid() || actor.read() !== 7) throw Error("detached method");
        const sym = Symbol();
        if (actor[sym] !== undefined) throw Error("unexpected symbol value");
        rejects(() => actor[sym] = 1, "symbol properties");
        rejects(() => actor["state\0extra"], "cannot contain NUL");
        rejects(() => actor["state\0extra"] = 2, "cannot contain NUL");
        rejects(() => ecs.spawn({}), "unsupported argument 1 to spawn");
        rejects(() => ecs.spawn(null), "spawn expects 0 arguments");
        rejects(() => ecs.spawn(undefined), "spawn expects 0 arguments");
        rejects(() => ecs.spawn("actor.js"), "spawn expects 0 arguments");
        rejects(() => log_fatal("handle:", actor, 42, true), "handle: [object Glint] 42 true");
        rejects(() => log_debug("first", { toString() { throw TypeError("conversion"); } }), "conversion");
        actor.destroy();
        if (valid()) throw Error("stale handle");
    `;
    if (!quickjs::run(vm, SCRIPT, "handles.js") || quickjs::run(vm, "ecs.spawn('ok', {})", "bad.js") ||
        !quickjs::error(vm).str_view().contains("TypeError: unsupported argument 2 to spawn"))
    {
        return false;
    }
    if (quickjs::load(vm, "import '@glint/time/Timer'; export default {}", "missing.js") ||
        !quickjs::error(vm).str_view().contains("@glint/time/Timer") ||
        quickjs::load(vm, "import './unavailable.js'; export default {}", "file.js") ||
        !quickjs::error(vm).str_view().contains("unavailable.js") ||
        quickjs::load(vm, "export default 3", "bad.js") ||
        quickjs::load(vm, "throw Error('load failed')", "bad.js") ||
        !quickjs::error(vm).str_view().contains("load failed"))
    {
        return false;
    }

    const String BEHAVIOR =
        "export default { count: 0,"
        " start(e) { this.count++; e.read = () => this.count; },"
        " update(e) { if (e.read() !== 1 || !e.valid()) throw Error('lost state'); },"
        " reset(e) { if (e.read !== undefined) throw Error('stale state'); },"
        " fail(e) { throw Error('callback failed'); } };";
    int ref = quickjs::load(vm, BEHAVIOR, "actor.js");
    Entity entity = world.spawn();
    if (!ref || !quickjs::call(vm, ref, "start", entity) || quickjs::call(vm, ref, "fail", entity) ||
        !quickjs::error(vm).str_view().contains("callback failed") ||
        !quickjs::call(vm, ref, "update", entity) || !quickjs::call(vm, ref, "missing", entity))
    {
        return false;
    }
    Entity other = world.spawn();
    int second = quickjs::load(vm, BEHAVIOR, "actor.js");
    if (!second || !quickjs::call(vm, second, "start", other))
    {
        return false;
    }
    quickjs::forget(vm, (Id)ulong::max);
    if (!quickjs::call(vm, ref, "update", entity))
    {
        return false;
    }
    quickjs::forget(vm, entity.id);
    quickjs::forget(vm, entity.id);
    if (!quickjs::call(vm, ref, "reset", entity) || !quickjs::call(vm, second, "update", other))
    {
        return false;
    }
    quickjs::release(vm, second);
    quickjs::release(vm, ref);
    return !quickjs::call(vm, ref, "update", entity);
}
