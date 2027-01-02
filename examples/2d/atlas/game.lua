local ecs = require("@glint/ecs")
local Atlas = require("@glint/dim2/Atlas")
local Transform2D = require("@glint/dim2/Transform2D")
local Sprite = require("@glint/dim2/Sprite")
local AnimatedSprite = require("@glint/dim2/AnimatedSprite")

local function spawnAt(x, y)
    local entity = ecs.spawn()
    Transform2D.set(entity).position = Vec2.new(x, y)
    return entity
end

return {
    setup = function()
        local atlas = Atlas.load("/atlas.json")
        Sprite.set(spawnAt(96, 64), atlas:sprite("frame0"))
        AnimatedSprite.set(spawnAt(224, 64), atlas:animation("walk"))
    end,
}
