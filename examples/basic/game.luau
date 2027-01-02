local tickMessage = require("@game/tickMessage")
local gameWindow = require("@glint/window")
local logger = require("@glint/log")
local Timer = require("@glint/time/Timer")

local game: BehaviorScript = {}

function game.setup(entity: Entity)
	logger.info("Hello from Luau!")
	entity:set(Timer, 2, "repeating")
end

function game.update(entity: Entity)
	local timer: Timer = entity:get(Timer)
	timer:tick(gameWindow.dt)

	if timer.just_finished then
		logger.info(tickMessage(timer.duration))
	end
end

function game.destroy(_entity: Entity)
	logger.info("Destroying game!")
end

return game
