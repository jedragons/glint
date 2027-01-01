--!strict
local tint: Tint = Tint.new(1, 2) + Tint.black
local normalized: Tint? = Tint.new():normalize()
local shape: Shape = Shape.set(ecs.spawn(), normalized or tint)
local mode: FixtureMode = shape.mode
local ticks: number = shape:tick() + shape:tick(0)
local atlas: Atlas = Atlas.load("image")
local ticket: Ticket = Atlas.duplicate(Atlas.ticket())
assert(ticket:valid() and ticket:number() == 7)
local sprite: Sprite = atlas:sprite("frame")
assert(sprite.id == 7 and Atlas.inspect(atlas) == "image")
assert(mode == "once" and ticks < utility.answer())

local dial: Dial = mixer.dial
dial.level = 3
assert(dial:adjust(1) == 4)

local mixed: Tint = (tint - tint:sub(tint)) * tint / tint
local divided: Tint = mixed["divide-by"](mixed, tint)
local description: string = utility.describe(mode, shape:echo("test"))
assert(divided.x == mixed.x and description == "test" and utility.describe("repeating") == "")

local settings: Settings = { scale = 1, ["end"] = true, mode = "once" }
local defaults = Settings["from-scale"]()
local scaled: Settings = Settings["from-scale"](nil, true)
local selected: Settings? = Settings.lookup()
local panel: Panel = Panel.new(selected or settings):refresh()
panel.multiplier = nil
panel.multiplier = 1
panel.enabled = settings["end"]
local enabled: boolean? = panel.enabled
panel["display-brightness"] = 42
panel.reset = true
panel:apply(Settings.new(2, false, "repeating"))
panel.options = Settings['a"b\\c']
assert(enabled and panel:scale() == 1 and scaled.scale == 0 and defaults.mode == utility["default-mode"])
assert(panel["display-brightness"] == utility.answer())

local entity = ecs.spawn()
local attached: Panel = entity:set(Panel, Panel.new())
assert(entity:has(Panel) and attached.options.scale == entity:get(Panel):scale())
entity:remove(Panel)
local missing: Panel? = entity:try_get(Panel)
assert(missing == nil)
