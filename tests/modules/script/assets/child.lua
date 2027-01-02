return {
    setup = function(entity)
        if entity.name == "native" then
            entity.payload.setups = entity.payload.setups + 1
            return
        end
        entity.name = "child"
    end,
    destroy = function(entity)
        if entity.name == "native" then
            entity.payload.destroys = entity.payload.destroys + 1
            if entity.payload.destroys == 2 then ecs.spawn().name = "detached" end
            return
        end
        ecs.spawn().name = "finished"
    end,
}
