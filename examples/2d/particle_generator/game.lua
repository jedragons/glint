local m = {}
local generator_1 = spawn()
local generator_2 = spawn()
local generator_3 = spawn()
local generator_4 = spawn()
local frame = 0

function m.setup(e)
	Timer.set(e, 1, TimerMode.repeating)

	log_info("2D particle generator example running!")

	Transform2D.set(generator_1, Vec2.new(100, 300), Vec2.new(1, 1), Vec2.new(), 0)
	ParticleEmitter.set(generator_1, "/atlas.json", "frame0", { rate = 10, lifetime = 3, limit = 10 })

	Transform2D.set(generator_2, Vec2.new(366, 300), Vec2.new(1, 1), Vec2.new(), 0)
	ParticleEmitter.set(generator_2, "/atlas.json", "frame1", { rate = 3, lifetime = 3, limit = 10 })

	Transform2D.set(generator_3, Vec2.new(632, 300), Vec2.new(1, 1), Vec2.new(), 0)
	ParticleEmitter.set(generator_3, "/atlas.json", "frame2", { rate = 10, lifetime = 3, limit = 100 })

	-- Transform2D.set(generator_4, Vec2.new(366, 100), Vec2.new(1, 1), Vec2.new(), 0)
	-- ParticleEmitter.set(generator_4, "/atlas.json", "frame2", { rate = 10, lifetime = 3, limit = 100 })
end

-- function m.update(e)
-- 	if Timer.get(e):tick().is_finished then
-- 		frame = frame + 1
-- 		if frame % 3 == 0 then
-- 			ParticleEmitter.set(generator_4, "/atlas.json", "frame0", { rate = 10, lifetime = 3, limit = 100 })
-- 		end
-- 		if frame % 3 == 1 then
-- 			ParticleEmitter.set(generator_4, "/atlas.json", "frame1", { rate = 10, lifetime = 3, limit = 100 })
-- 		end
-- 		if frame % 3 == 2 then
-- 			ParticleEmitter.set(generator_4, "/atlas.json", "frame2", { rate = 10, lifetime = 3, limit = 100 })
-- 		end
-- 	end
-- end

return m
