---@meta

---@class ParticleEmitter
ParticleEmitter = {}

---@param e Entity
---@param atlas string
---@param sprite string
---@param options table|nil
function ParticleEmitter.set(e, atlas, sprite, options) end

---@param e Entity
---@return boolean
function ParticleEmitter.has(e) end

---@param e Entity
function ParticleEmitter.remove(e) end