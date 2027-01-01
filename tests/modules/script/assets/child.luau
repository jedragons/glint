return {
    setup = function(entity)
        if entity.name == "native" then
            assert(Behavior.has(entity))
            assert(not pcall(Behavior.set, entity, Behavior.new("/child.luau")))
            Behavior.remove(entity)
            entity:destroy()
            assert(entity:valid() and Behavior.has(entity))
            assert(entity.payload.destroys == entity.payload.setups)
            entity.payload.setups = entity.payload.setups + 1
            return
        end
        entity.name = "child"
    end,
    destroy = function(entity)
        if entity.name == "native" then
            entity.payload.destroys = entity.payload.destroys + 1
            if entity.payload.destroys == 3 then spawn().name = "detached" end
            return
        end
        spawn().name = "finished"
    end,
}
