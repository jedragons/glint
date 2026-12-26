<*
 C3 interface to Luau. Lua is the VM's own opaque thread, so callbacks
 and borrowed states cross the C boundary without a wrapper allocation.

 Use exec, exec_raw or call to catch VM errors. Stack operations (including
 argument checks) can longjmp. Keep native cleanup outside the protected callback.
*>
module luau;
import luau::raw, libc;

alias Lua = raw::State;

<* A registry key is local to one VM. Release it with remove_registry_value. *>
alias RegistryKey = int;

faultdef MEMORY_ERROR, LOAD_ERROR, RUNTIME_ERROR, ERROR_HANDLER_FAILED;
const RegistryKey NO_REF = raw::LUA_NOREF;

<* Close the returned main thread once, after releasing its borrowers. *>
fn Lua*? new(Alloc allocator = null, void* context = null)
{
    Lua* lua = allocator ? raw::lua_newstate(allocator, context) : raw::luaL_newstate();
    if (!lua) return MEMORY_ERROR~;
    return lua;
}

fn void Lua.close(&self) => raw::lua_close(self);
fn Lua* Lua.main_thread(&self) => raw::lua_mainthread(self);

<*
 Run a native function with context at slot 1. Success preserves the caller's
 stack. Failure leaves one error value above the original top.
 @require callback != null : "A protected call needs a callback."
*>
fn void? Lua.exec_raw(&self, CFunction callback, void* context = null)
{
    return check_status(raw::lua_cpcall(self, callback, context));
}

<* Call under VM protection. Replace the function and arguments with results or one error. *>
fn void? Lua.call(&self, int args = 0, int results = 0, int handler = 0)
{
    return check_status(raw::lua_pcall(self, args, results, handler));
}

fn void? check_status(int status) @local
{
    switch (status)
    {
        case raw::LUA_OK: return;
        case raw::LUA_ERRMEM: return MEMORY_ERROR~;
        case raw::LUA_ERRSYNTAX: return LOAD_ERROR~;
        case raw::LUA_ERRERR: return ERROR_HANDLER_FAILED~;
        default: return RUNTIME_ERROR~;
    }
}

<* Propagate errors to the enclosing protected call. *>
fn void Lua.call_unprotected(&self, int args = 0, int results = 0) => raw::lua_call(self, args, results);
fn void Lua.rethrow(&self) @noreturn => raw::lua_error(self);
fn void Lua.raise(&self, ZString message) @noreturn => raw::luaL_error(self, "%s", message);
macro void Lua.raisef(&self, ZString format, ...) => raw::luaL_error(self, format, ...$vaarg);
fn void Lua.arg_error(&self, int index, ZString message) @noreturn => raw::luaL_argerror(self, index, message);

<* Borrow a string without coercion or allocation, even while handling an out-of-memory error. *>
fn ZString Lua.error_message(&self, ZString fallback, int previous_top = 0)
{
    if (self.top() <= previous_top) return fallback;
    ZString message = raw::lua_tostringatom(self, -1, null);
    return message ? message : fallback;
}

<* Owned compiler output. Syntax errors are encoded in the bytes and reported by load. *>
struct Bytecode
{
    char* bytes;
    usz size;
}

fn Bytecode? compile(String source, CompileOptions* options = null)
{
    Bytecode code;
    code.bytes = raw::luau_compile(source.ptr, (usz)source.len, options, &code.size);
    if (!code.bytes) return MEMORY_ERROR~;
    return code;
}

<* Free outside the protected frame that loads the bytecode. *>
fn void Bytecode.free(&self)
{
    libc::free(self.bytes);
    *self = {};
}

<* Push a function or, on failure, a diagnostic. The caller retains the bytecode. *>
fn void? Lua.load(&self, Bytecode code, ZString name, int environment = 0)
{
    if (raw::luau_load(self, name, code.bytes, code.size, environment) != 0) return LOAD_ERROR~;
}

enum StdLib : (ZString label, CFunction open)
{
    BASE { "", &raw::luaopen_base },
    STRING { raw::LUA_STRLIBNAME, &raw::luaopen_string },
    MATH { raw::LUA_MATHLIBNAME, &raw::luaopen_math },
    TABLE { raw::LUA_TABLIBNAME, &raw::luaopen_table },
    DEBUG { raw::LUA_DBLIBNAME, &raw::luaopen_debug },
    COROUTINE { raw::LUA_COLIBNAME, &raw::luaopen_coroutine },
    OS { raw::LUA_OSLIBNAME, &raw::luaopen_os },
    BIT { raw::LUA_BITLIBNAME, &raw::luaopen_bit32 },
    BUFFER { raw::LUA_BUFFERLIBNAME, &raw::luaopen_buffer },
    UTF8 { raw::LUA_UTF8LIBNAME, &raw::luaopen_utf8 },
    VECTOR { raw::LUA_VECLIBNAME, &raw::luaopen_vector },
    CLASS { raw::LUA_CLASSLIBNAME, &raw::luaopen_class },
}

<* Install only the requested libraries in order. Call inside exec_raw. *>
fn void Lua.load_std_libs(&self, StdLib[] libraries)
{
    foreach (library : libraries)
    {
        self.create_c_function(library.label, library.open);
        self.pack(library.label);
        self.call_unprotected(1);
    }
}

<* Read the chunk's single result at -1 inside the protected frame. *>
alias ResultFn = fn void(Lua* lua, void* context);

struct Chunk @local
{
    Bytecode code;
    ZString name;
    ResultFn result;
    void* context;
    bool load_failed;
}

<*
 Compile and execute a chunk. A result callback can inspect or pin the return
 value before the frame unwinds. Success preserves the stack, failure adds
 one error. Bytecode cleanup runs outside Luau's longjmp boundary.
*>
fn void? Lua.exec(&self, String source, ZString name = "script", ResultFn result = null, void* context = null)
{
    Bytecode? code = compile(source);
    if (catch code)
    {
        self.push_error("could not allocate Luau bytecode");
        return MEMORY_ERROR~;
    }
    defer code.free();
    Chunk chunk = { .code = code, .name = name, .result = result, .context = context };
    if (catch err = self.exec_raw(&execute, &chunk))
    {
        if (chunk.load_failed) return LOAD_ERROR~;
        return err~;
    }
}

fn int execute(Lua* lua) @local
{
    Chunk* chunk = lua.context();
    if (catch lua.load(chunk.code, chunk.name))
    {
        chunk.load_failed = true;
        lua.rethrow();
    }
    lua.call_unprotected(0, chunk.result ? 1 : 0);
    if (chunk.result) chunk.result(lua, chunk.context);
    return 0;
}

<* Leave a diagnostic on the caller's stack even if allocating the message fails. *>
fn void Lua.push_error(&self, ZString message)
{
    (void)@ok(self.exec_raw(&raise_message, message));
}

fn int raise_message(Lua* lua) @local
{
    lua.pack((ZString)lua.context());
    lua.rethrow();
}
