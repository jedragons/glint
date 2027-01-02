import score, { Score as namedScore } from "@glint/game/play/Score";
import timerType from "@glint/time/Timer";
import { Vec2 as vector } from "@glint/math/Vec2";
import devices from "@glint/input";
import { window as display } from "@glint/window";
import entities from "@glint/ecs";
import entityType from "@glint/ecs/Entity";
import components from "@glint/ecs/Component";
import behaviorType from "@glint/script/Behavior";

if (ecs !== entities || entityType !== Entity || components !== Component || behaviorType !== Behavior) {
    throw new Error("Missing ECS imports");
}

if (score !== Score || namedScore !== Score || score.new(42).points !== 42) throw new Error("Missing game binding");
if (timerType !== Timer || vector !== Vec2 || devices !== input || display !== window) {
    throw new Error("Native import differs from global");
}

export default {
    setup(entity) {
        const mouse = input.mouse;
        if (!input.key.down("a") || !mouse.down("right")) throw new Error("Missing input");
        const { gamepad: pad, touch, cursor } = input;
        if (!pad.available(0) || pad.name(0) !== "Test pad" || !pad.down(0, "right_face_down") ||
            pad.last_button !== "right_face_down" || pad.axis_movement(0, "right_trigger") !== 0.75) {
            throw new Error("Gamepad state");
        }
        if (touch.count !== 2 || touch.id(1) !== 93 || touch.position(1).y !== 17.5 ||
            touch.gesture !== "pinch_out" || !touch.detected("pinch_out")) throw new Error("Touch state");
        if (cursor.on_screen) throw new Error("Headless cursor");
        for (const call of [() => pad.name(-1), () => touch.position(2), () => cursor.set_shape("arrow")]) {
            try { call(); } catch { continue; }
            throw new Error("Expected input error");
        }
        mouse.set_offset(-3, 4);
        mouse.set_scale(0.5, -2);
        mouse.set_position(10, -42);
        mouse.x += 1;
        mouse.y += 2;
        if (input.mouse.position().x !== 11 || mouse.y !== -40) throw new Error("Mouse position");
        for (const axis of ["delta_x", "delta_y"]) {
            try { mouse[axis] = 1; } catch { continue; }
            throw new Error(`Writable ${axis}`);
        }
        entity.name = "actor";
        Timer.set(entity, Timer.new(0.1, "repeating"));
        Stopwatch.set(entity, Stopwatch.new());
        const child = Behavior.new("/child.js");
        entity.child = ecs.spawn();
        entity.child.set(Behavior, "/child.js");
        const target = ecs.spawn();
        target.name = "native";
        const payload = { setups: 0, destroys: 0 };
        target.payload = payload;
        Behavior.set(target, child);
        Behavior.set(target, Behavior.get(target));
        if (Entity.find("native").payload !== payload || payload.setups !== 2 || payload.destroys !== 1) {
            throw Error("Lost entity fields during attachment");
        }
        entity.target = target;
        entity.weak = new WeakRef(payload);
    },
    update(entity) {
        if (entity.target.valid() || entity.weak.deref() !== undefined) throw Error("Native destroy retained fields");
        for (const access of [() => entity.target.payload, () => entity.target.payload = {}]) {
            try { access(); } catch { continue; }
            throw Error("Accessed a destroyed entity");
        }
        const timer = Timer.get(entity).tick();
        if (window.dt !== timer.duration) throw new Error("Window clock differs from Timer");
        if (!timer.just_finished || timer.times_finished_this_tick !== 1 ||
            Stopwatch.get(entity).tick().elapsed !== timer.duration) throw new Error("Incorrect frame delta");
        entity.child.destroy();
        entity.name = "updated";
    },
};
