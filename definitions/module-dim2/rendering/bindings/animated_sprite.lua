---@meta

---An animation snapshot retains its playback time and frame while the frame remains available.
---@class AnimatedSprite
AnimatedSprite = {}

---@param atlas string
---@param name string
---@return AnimatedSprite
function AnimatedSprite.load(atlas, name) end

---@overload fun(e: Entity, atlas: string, name: string)
---@param e Entity
---@param animation AnimatedSprite
function AnimatedSprite.set(e, animation) end

---@param e Entity
---@return AnimatedSprite
function AnimatedSprite.get(e) end

---@param e Entity
---@return boolean
function AnimatedSprite.has(e) end

---@param e Entity
function AnimatedSprite.remove(e) end
