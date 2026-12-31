---@meta

-- Handles to one live entity share script fields. Reusing its slot starts with fresh fields.
---@class Entity
---@field name string?
---@field valid fun(self: Entity): boolean
---@field destroy fun(self: Entity) Runs the destroy hook once.
---@field attach_module fun(self: Entity, path: string) Replaces the behavior and runs setup.
---@field [string] any

---@class Behavior
---@field setup? fun(entity: Entity)
---@field update? fun(entity: Entity)
---@field destroy? fun(entity: Entity)

Entity = {}

---Raises an error when no entity has this name.
---@param name string
---@return Entity
function Entity.find(name) end

---@param name string
---@return Entity?
function Entity.try_find(name) end

---Failed behavior attachment destroys the new entity and raises an error.
---@param scriptPath? string
---@return Entity
function spawn(scriptPath) end

-- Logging converts arguments to strings and separates them with spaces.
---@param ... any
function log_trace(...) end

---@param ... any
function log_debug(...) end

---@param ... any
function log_info(...) end

---@param ... any
function log_warn(...) end

---@param ... any
function log_error(...) end

---Logs at error level and raises a Lua error.
---@param ... any
function log_fatal(...) end
