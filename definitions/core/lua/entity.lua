---@meta

---Handles to the same live entity share script fields. Reusing its slot starts with fresh fields.
---@class Entity
---@field name string|nil
Entity = {}

---@param name string
---@return Entity # Raises an error if no entity has this name.
function Entity.find(name) end

---@param name string
---@return Entity|nil
function Entity.try_find(name) end

---@return boolean # False after the entity has been destroyed.
function Entity:valid() end

---Runs the destroy hook once. A rejected destroy raises an error and leaves the entity alive.
function Entity:destroy() end

---Replaces the current behavior with a fresh state table and runs setup.
---@param path string
function Entity:attach_module(path) end
