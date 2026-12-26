local function spawnAt(position: Vec2): Entity
	local entity = spawn()
	local transform: Transform2D = Transform2D.set(entity)
	transform.position = position
	return entity
end

local function setup(_entity: Entity)
	local atlas: Atlas = Atlas.load("/atlas.json")

	local still = spawnAt(Vec2.new(96, 64))
	Sprite.set(still, atlas:sprite("frame0"))

	local animated = spawnAt(Vec2.new(224, 64))
	AnimatedSprite.set(animated, atlas:animation("walk"))
end

local game: Behavior = { setup = setup }
return game
