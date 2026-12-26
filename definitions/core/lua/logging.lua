---@meta

---Logging functions convert arguments to strings and separate them with spaces.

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

---Logs the arguments at error level and raises a Luau error.
---@param ... any
function log_fatal(...) end
