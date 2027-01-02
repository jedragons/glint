local ecs = require("@glint/ecs")
local game: BehaviorScript = {}

local function spawnAt(position: Vec2): Entity
	local entity = ecs.spawn()
	local transform: Transform2D = Transform2D.set(entity)
	transform.position = position
	return entity
end

function game.setup(_entity: Entity)
	local atlas: Atlas = Atlas.load("/atlas.json")

	local still = spawnAt(Vec2.new(96, 64))
	Sprite.set(still, atlas:sprite("frame0"))

	local animated = spawnAt(Vec2.new(224, 64))
	AnimatedSprite.set(animated, atlas:animation("walk"))
end

return game
