local m = {}

function m.setup(e)
	local sprite = spawn()
	log_info("Log from Lua!")
	Timer.set(e, 2, TimerMode.repeating)
	Transform2D.set(sprite, Vec2.new(96, 64), Vec2.new(1, 1), Vec2.new(), rot)	
	Sprite.set(sprite, "/atlas.json", "frame0")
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
