return {
    setup = function(entity)
        entity.name = "child"
    end,
    destroy = function(entity)
        spawn().name = "finished"
    end,
}
