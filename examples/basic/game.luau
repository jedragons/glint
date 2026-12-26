local game: Behavior = {}

function game.setup(entity: Entity)
	log_info("Hello from Luau!")
	Timer.set(entity, 2, TimerMode.repeating)
end

function game.update(entity: Entity)
	local timer: Timer = Timer.get(entity)
	timer:tick()

	if timer.just_finished then
		log_info(`Game timer tick after {timer.duration} seconds!`)
	end
end

function game.destroy(_entity: Entity)
	log_info("Destroying game!")
end

return game
