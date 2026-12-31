--!strict
local tint: Tint = Tint.new(1, 2) + Tint.black
local normalized: Tint? = Tint.new():normalize()
local shape = Shape.set(spawn(), Shape.new(normalized or tint))
local mode: FixtureMode = shape.mode
local ticks: number = shape:tick() + shape:tick(0)
local atlas: Atlas = Atlas.load("image")
local sprite: Sprite = atlas:sprite("frame")
assert(sprite.id == 7 and Atlas.inspect(atlas) == "image")
assert(mode == "once" and ticks == utility.answer())
