module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::modules::script::bridge, glint::modules::script::quickjs;
import std::io;

fn void? exercise_javascript(World* world, runtime::Modules* imported, ModuleBinding[] modules, Owner* owner)
{
    bridge::Host host = { .world = world };
    if (!host.prepare(modules, imported)) return FAILED~;
    defer host.registry.free();
    Vm* vm = quickjs::create(world.mem(), &host);
    if (!vm) return FAILED~;
    defer quickjs::destroy(vm);
    defer owner.alive = true;
    if (!quickjs::install(vm) || !quickjs::run(vm, INITIAL, "fixture.js") || owner.references != 2)
    {
        io::eprintfn("JavaScript fixture: %s (%d references)", quickjs::error(vm), owner.references);
        return FAILED~;
    }
    owner.alive = false;
    if (!quickjs::run(vm, STALE, "stale.js"))
    {
        io::eprintfn("JavaScript stale handles: %s", quickjs::error(vm));
        return FAILED~;
    }
}

const String INITIAL @local = `
    function check(ok) { if (!ok) throw Error("failed check"); }
    function rejects(fn) {
        try { fn(); } catch (_) { return; }
        throw Error("expected exception");
    }
    const actor = spawn();
    check(utility.answer() === 42);
    const shape = Shape.set(actor, Shape.new(Tint.new(2, 3)));
    check(shape.tick() === 4 && shape.tick(null) === 4 && shape.tick(0) === 0);
    rejects(() => shape.tick(1.5));
    check(Tint.new().normalize() == null && Tint.black.normalize().y === 1);
    check(shape.mode === "once" && shape.echo("a\0b") === "a\0b");
    const view = shape.tint;
    view.x = 7;
    check(Shape.get(actor).tint.x === 7 && Tint.black.add(view).x === 7);
    rejects(() => view.x = 1.5);
    const tick = shape.tick;
    Shape.remove(actor);
    Shape.set(actor, Shape.new(Tint.black));
    rejects(() => view.x);
    rejects(tick);
    const atlas = Atlas.load("asset");
    const saved = atlas.sprite;
    const sprite = saved("frame");
    check(Sprite.set(actor, sprite).id === 7);
    Sprite.remove(actor);
    actor.destroy();
    rejects(() => actor.name);
`;

const String STALE @local = `
    rejects(() => saved("frame"));
    rejects(() => Atlas.inspect(atlas));
    rejects(() => sprite.id);
`;
