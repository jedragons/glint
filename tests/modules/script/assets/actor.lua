return {
    setup = function(entity)
        entity.name = "actor"
        entity.child = spawn("/child.lua")
    end,
    update = function(entity)
        entity.child:destroy()
        entity.name = "updated"
    end,
}
