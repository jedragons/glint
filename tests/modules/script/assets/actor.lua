local score = require("@glint/game/play/Score")
assert(require("@glint/ecs") == ecs and require("@glint/ecs/Entity") == Entity)
assert(require("@glint/ecs/Component") == Component and require("@glint/script/Behavior") == Behavior)
assert(score == Score and score.new(42).points == 42)
assert(require("@glint/time/Timer") == Timer and require("@glint/math/Vec2") == Vec2)
assert(require("@glint/window") == window and require("@glint/input") == input)

return {
    setup = function(entity)
        local mouse = input.mouse
        assert(input.key:down("a") and mouse:down("right"))
        local pad, touch, cursor = input.gamepad, input.touch, input.cursor
        assert(pad:available(0) and pad:name(0) == "Test pad")
        assert(pad:down(0, "right_face_down") and pad.last_button == "right_face_down")
        assert(pad:axis_movement(0, "right_trigger") == 0.75)
        assert(not pcall(function() pad:name(-1) end))
        assert(touch.count == 2 and touch:id(1) == 93 and touch:position(1).y == 17.5)
        assert(touch.gesture == "pinch_out" and touch:detected("pinch_out"))
        assert(not pcall(function() touch:position(2) end))
        assert(not cursor.on_screen and not pcall(function() cursor:set_shape("arrow") end))
        mouse:set_offset(-3, 4)
        mouse:set_scale(0.5, -2)
        mouse:set_position(10, -42)
        mouse.x = mouse.x + 1
        mouse.y = mouse.y + 2
        assert(input.mouse:position().x == 11 and mouse.y == -40)
        assert(not pcall(function() mouse.delta_x = 1 end))
        assert(not pcall(function() mouse.delta_y = 1 end))
        entity.name = "actor"
        Timer.set(entity, Timer.new(0.1, "repeating"))
        Stopwatch.set(entity, Stopwatch.new())
        local child = Behavior.new("/child.lua")
        entity.child = ecs.spawn()
        entity.child:set(Behavior, "/child.lua")
        local target = ecs.spawn()
        target.name = "native"
        local payload = { setups = 0, destroys = 0 }
        target.payload = payload
        Behavior.set(target, child)
        Behavior.set(target, Behavior.get(target))
        assert(Entity.find("native").payload == payload and payload.setups == 2 and payload.destroys == 1)
        entity.target = target
        entity.weak = setmetatable({ payload }, { __mode = "v" })
    end,
    update = function(entity)
        collectgarbage("collect")
        assert(not entity.target:valid() and entity.weak[1] == nil)
        assert(not pcall(function() return entity.target.payload end))
        assert(not pcall(function() entity.target.payload = {} end))
        local timer = Timer.get(entity):tick()
        assert(window.dt == timer.duration)
        assert(timer.just_finished and timer.times_finished_this_tick == 1)
        assert(Stopwatch.get(entity):tick().elapsed == timer.duration)
        entity.child:destroy()
        entity.name = "updated"
    end,
}
