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
            if entity.payload.destroys == 2 then spawn().name = "detached" end
            return
        end
        spawn().name = "finished"
    end,
}
