local m = {}
local sprite = spawn()
local emitter = spawn()
local rot = 0

function m.setup(e)
	log_info("Log from Lua!")
	Timer.set(e, 2, TimerMode.repeating)
	Transform2D.set(sprite, Vec2.new(96, 64), Vec2.new(1, 1), Vec2.new(), rot)	
	Sprite.set(sprite, "/atlas.json", "frame0")

	Transform2D.set(emitter, Vec2.new(200, 150), Vec2.new(1, 1), Vec2.new(), 0)
	ParticleEmitter.set(emitter, "/atlas.json", "frame0", { rate = 500, lifetime = 2.0, limit = 1000 })

end

function m.update(e)
	if Timer.get(e):tick().is_finished then
		log_info("Game timer tick!")
	end
end

function m.destroy(e)
	log_info("Destroing game!")
end

return m
