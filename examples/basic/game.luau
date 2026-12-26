local function setup(entity: Entity)
	log_info("Hello from Luau!")
	Timer.set(entity, 2, TimerMode.repeating)
end

local function update(entity: Entity)
	local timer: Timer = Timer.get(entity)
	timer:tick()

	if timer.just_finished then
		log_info(`Game timer tick after {timer.duration} seconds!`)
	end
end

local function destroy(_entity: Entity)
	log_info("Destroying game!")
end

local game: Behavior = {
	setup = setup,
	update = update,
	destroy = destroy,
}

return game
