module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::modules::script, glint::tests::scripts;
import std::io;

fn void? exercise_javascript(World* world, runtime::Modules* imported, Owner* owner)
{
    script::Runtime* rt = script::new_runtime(world.mem(), script::Language.QUICKJS);
    if (!rt)
    {
        return FAILED~;
    }
    defer script::destroy_runtime(world.mem(), rt);
    defer owner.alive = true;
    if (!script::bind_world(rt, world) || !script::install_modules(rt, imported) ||
        !scripts::run_chunk(rt, INITIAL, "fixture.js") || owner.references != 2)
    {
        io::eprintfn("JavaScript fixture: %s (%d references)", script::error(rt), owner.references);
        return FAILED~;
    }
    owner.alive = false;
    if (!world.remove_context(world.find_context("fixture.mixer")) || !scripts::run_chunk(rt, STALE, "stale.js"))
    {
        io::eprintfn("JavaScript stale handles: %s", script::error(rt));
        return FAILED~;
    }
}

const String INITIAL @local = `
    function check(ok) { if (!ok) throw Error("failed check"); }
    function rejects(fn) {
        try { fn(); } catch (_) { return; }
        throw Error("expected exception");
    }
    const actor = ecs.spawn();
    const timer = Component.find("glint.time.Timer");
    check(!actor.has(timer) && actor.try_get(timer) === null);
    check(actor.set(timer, 2, "once").duration === 2 && Timer.has(actor));
    check(actor.get(Component.find("glint.time.Timer")).duration === 2);
    actor.remove(timer);
    check(!timer.has(actor));
    for (const name of ["Timer", "other.Transform", "glint.time.Timer\0more", "", 123]) {
        rejects(() => Component.find(name));
    }
    rejects(() => Component.find());
    rejects(() => Component.find("glint.time.Timer", 1));
    const T = Panel;
    check(!actor.has(T) && actor.try_get(T) === null);
    rejects(() => actor.get(T));
    rejects(() => actor.has(Tint));
    rejects(() => actor.try_get("Panel"));
    rejects(() => actor.has({get: T.get}));
    const panel = actor.set(T);
    check(panel.enabled === null && actor.has(T));
    rejects(() => actor.has(panel));
    check(actor.set(T, Settings.new(1, true, "once")).enabled && panel.enabled);
    const detached = T.new(Settings.new(2, false, "once"));
    actor.set(T, detached).enabled = true;
    check(!detached.enabled && actor.get(T).enabled && actor.try_get(T).options.scale === 2);
    rejects(() => actor.remove(T, 1));
    rejects(() => actor.set(T, false));
    check(panel.enabled && actor.remove(T) === undefined && !T.has(actor));
    rejects(() => actor.set(T, panel));
    rejects(() => actor.set(Shape));
    check(utility.answer() === 42);
    check(typeof Ticket === "undefined");
    const badge = Badge.find(7);
    check(badge.valid() && Badge.try_find(7).valid() && Badge.try_find(0) == null);
    rejects(() => badge.code);
    rejects(() => Badge.new());
    const ticket = Atlas.ticket();
    const copy = Atlas.duplicate(ticket);
    const number = ticket.number;
    const valid = copy.valid;
    check(ticket.valid() && valid() && copy.number() === 7);
    rejects(() => ticket.owner);
    rejects(() => ticket.serial = 9);
    rejects(() => Atlas.duplicate({}));
    rejects(() => Atlas.duplicate(Tint.black));
    rejects(() => ticket.valid(true));
    check(typeof Dial === "undefined");
    const dial = mixer.dial;
    const adjust = dial.adjust;
    dial.level = 4;
    check(adjust(2) === 6 && mixer.dial.level === 6);
    rejects(() => mixer.dial = dial);
    rejects(() => dial.level = -1);
    mixer.select_dial(1);
    check(dial.level === 0 && dial.adjust(3) === 3);
    rejects(() => Shape.set(actor));
    const shape = Shape.set(actor, Tint.new(2, 3));
    check(shape.tick() === 4 && shape.tick(null) === 4 && shape.tick(0) === 0);
    rejects(() => shape.tick(1.5));
    check(Tint.new().normalize() == null && Tint.black.normalize().y === 1);
    check(shape.mode === "once" && shape.echo("a\0b") === "a\0b");
    const view = shape.tint;
    view.x = 7;
    check(Shape.get(actor).tint.x === 7 && Tint.black.add(view).x === 7);
    rejects(() => view.x = 1.5);
    const tick = shape.tick;
    actor.remove(Shape);
    actor.set(Shape, Tint.black);
    rejects(() => view.x);
    rejects(tick);
    const atlas = Atlas.load("asset");
    const saved = atlas.sprite;
    const sprite = saved("frame");
    check(Sprite.set(actor, sprite).id === 7);
    Sprite.remove(actor);
    const tryGet = actor.try_get, has = actor.has;
    actor.destroy();
    rejects(() => tryGet(T));
    rejects(() => has(T));
    rejects(() => actor.name);
`;

const String STALE @local = `
    check(!ticket.valid() && !valid());
    rejects(number);
    rejects(() => ticket.number);
    rejects(() => Atlas.duplicate(copy));
    rejects(() => Atlas.ticket());
    rejects(() => dial.level);
    rejects(() => dial.level = 2);
    rejects(() => adjust(1));
    rejects(() => saved("frame"));
    rejects(() => Atlas.inspect(atlas));
    rejects(() => sprite.id);
`;
