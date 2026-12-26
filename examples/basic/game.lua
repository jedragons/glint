local m = {}

function m.setup(e: Entity)
	log_info("Hello from Luau!")
	Timer.set(e, 2, TimerMode.repeating)
end

function m.update(e: Entity)
	if Timer.get(e):tick().is_finished then
		log_info("Game timer tick!")
	end
end

function m.destroy(_e: Entity)
	log_info("Destroying game!")
end

return m
