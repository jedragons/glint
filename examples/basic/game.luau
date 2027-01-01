local tickMessage = require("@game/tickMessage")
local gameWindow = require("@glint/window")
local Timer = require("@glint/time/Timer")

local game: BehaviorScript = {}

function game.setup(entity: Entity)
	log_info("Hello from Luau!")
	Timer.set(entity, Timer.new(2, "repeating"))
end

function game.update(entity: Entity)
	local timer: Timer = Timer.get(entity)
	timer:tick(gameWindow.dt)

	if timer.just_finished then
		log_info(tickMessage(timer.duration))
	end
end

function game.destroy(_entity: Entity)
	log_info("Destroying game!")
end

return game
