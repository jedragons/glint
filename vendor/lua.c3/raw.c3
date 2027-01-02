<*
 Lua 5.5.0 embedding API (see ../lua/LICENSE.txt). The vendored build uses
 64-bit integers, doubles and a private symbol prefix. Lua errors longjmp
 to the nearest protected call, skipping any intervening C3 defers.
*>
module lua::raw;

typedef State = void;
alias CFunction = fn int(State* l);
alias KFunction = fn int(State* l, int status, sz context);
alias Alloc = fn void*(void* ud, void* ptr, usz old_size, usz size);

const int LUA_MULTRET = -1;
const int LUA_REGISTRYINDEX = -(int::max / 2 + 1000);
const int LUA_RIDX_GLOBALS = 2;
const int LUA_NOREF = -2;
const int LUA_REFNIL = -1;

const int LUA_OK = 0;
const int LUA_YIELD = 1;
const int LUA_ERRRUN = 2;
const int LUA_ERRSYNTAX = 3;
const int LUA_ERRMEM = 4;
const int LUA_ERRERR = 5;

const int LUA_TNONE = -1;
const int LUA_TNIL = 0;
const int LUA_TBOOLEAN = 1;
const int LUA_TLIGHTUSERDATA = 2;
const int LUA_TNUMBER = 3;
const int LUA_TSTRING = 4;
const int LUA_TTABLE = 5;
const int LUA_TFUNCTION = 6;
const int LUA_TUSERDATA = 7;
const int LUA_TTHREAD = 8;

<* The allocator and its user data must stay live until lua_close returns. *>
extern fn State* lua_newstate(Alloc allocator, void* ud, uint seed) @cname("glint_lua_newstate");

extern fn State* luaL_newstate() @cname("glint_luaL_newstate");

extern fn uint luaL_makeseed(State* l) @cname("glint_luaL_makeseed");

extern fn Alloc lua_getallocf(State* l, void** ud) @cname("glint_lua_getallocf");

extern fn void lua_close(State* l) @cname("glint_lua_close");

fn int lua_upvalueindex(int i) @inline => LUA_REGISTRYINDEX - i;

extern fn int lua_gettop(State* l) @cname("glint_lua_gettop");

extern fn void lua_settop(State* l, int idx) @cname("glint_lua_settop");

fn void lua_pop(State* l, int count) @inline => lua_settop(l, -count - 1);

extern fn int lua_absindex(State* l, int idx) @cname("glint_lua_absindex");

extern fn int lua_checkstack(State* l, int extra) @cname("glint_lua_checkstack");

extern fn void luaL_checkstack(State* l, int extra, ZString message) @cname("glint_luaL_checkstack");

extern fn void lua_pushvalue(State* l, int idx) @cname("glint_lua_pushvalue");

extern fn int lua_type(State* l, int idx) @cname("glint_lua_type");

extern fn int lua_toboolean(State* l, int idx) @cname("glint_lua_toboolean");

extern fn double lua_tonumberx(State* l, int idx, int* valid) @cname("glint_lua_tonumberx");

extern fn long lua_tointegerx(State* l, int idx, int* valid) @cname("glint_lua_tointegerx");

<* Borrow a string while the slot is live. Numbers are converted in place. *>
extern fn ZString lua_tolstring(State* l, int idx, usz* len) @cname("glint_lua_tolstring");

<* Push the string representation, invoking __tostring when available. *>
extern fn ZString luaL_tolstring(State* l, int idx, usz* len) @cname("glint_luaL_tolstring");

extern fn void* lua_touserdata(State* l, int idx) @cname("glint_lua_touserdata");

extern fn void lua_pushnil(State* l) @cname("glint_lua_pushnil");

extern fn void lua_pushnumber(State* l, double number) @cname("glint_lua_pushnumber");

extern fn void lua_pushinteger(State* l, long number) @cname("glint_lua_pushinteger");

extern fn void lua_pushboolean(State* l, int value) @cname("glint_lua_pushboolean");

extern fn ZString lua_pushstring(State* l, ZString text) @cname("glint_lua_pushstring");

extern fn ZString lua_pushlstring(State* l, char* text, usz len) @cname("glint_lua_pushlstring");

extern fn void lua_pushlightuserdata(State* l, void* ptr) @cname("glint_lua_pushlightuserdata");

extern fn void lua_pushcclosure(State* l, CFunction callback, int upvalues) @cname("glint_lua_pushcclosure");

fn void lua_pushcfunction(State* l, CFunction callback) @inline => lua_pushcclosure(l, callback, 0);

extern fn void lua_concat(State* l, int count) @cname("glint_lua_concat");

extern fn void lua_createtable(State* l, int array_size, int fields) @cname("glint_lua_createtable");

extern fn int lua_getglobal(State* l, ZString name) @cname("glint_lua_getglobal");

extern fn void lua_setglobal(State* l, ZString name) @cname("glint_lua_setglobal");

extern fn int lua_getfield(State* l, int idx, ZString key) @cname("glint_lua_getfield");

extern fn void lua_setfield(State* l, int idx, ZString key) @cname("glint_lua_setfield");

extern fn int lua_setmetatable(State* l, int idx) @cname("glint_lua_setmetatable");

extern fn ZString lua_setupvalue(State* l, int func, int n) @cname("glint_lua_setupvalue");

extern fn int lua_rawgeti(State* l, int idx, long key) @cname("glint_lua_rawgeti");

extern fn void lua_rawseti(State* l, int idx, long key) @cname("glint_lua_rawseti");

extern fn int lua_rawget(State* l, int idx) @cname("glint_lua_rawget");

extern fn void lua_rawset(State* l, int idx) @cname("glint_lua_rawset");

extern fn void* lua_newuserdatauv(State* l, usz size, int values) @cname("glint_lua_newuserdatauv");

extern fn int luaL_newmetatable(State* l, ZString name) @cname("glint_luaL_newmetatable");

extern fn void luaL_setmetatable(State* l, ZString name) @cname("glint_luaL_setmetatable");

extern fn void* luaL_testudata(State* l, int idx, ZString name) @cname("glint_luaL_testudata");

extern fn void* luaL_checkudata(State* l, int idx, ZString name) @cname("glint_luaL_checkudata");

extern fn int luaL_ref(State* l, int idx) @cname("glint_luaL_ref");

extern fn void luaL_unref(State* l, int idx, int ref) @cname("glint_luaL_unref");

extern fn int luaL_loadbufferx(State* l, char* data, usz size, ZString name, ZString mode)
    @cname("glint_luaL_loadbufferx");

extern fn void lua_callk(State* l, int nargs, int results, sz context, KFunction k) @cname("glint_lua_callk");

fn void lua_call(State* l, int nargs, int results) @inline => lua_callk(l, nargs, results, 0, null);

extern fn int lua_pcallk(State* l, int nargs, int results, int handler, sz context, KFunction k)
    @cname("glint_lua_pcallk");

<* Replace the function and arguments with the requested results or one error object. *>
fn int lua_pcall(State* l, int nargs, int results, int handler) @inline
    => lua_pcallk(l, nargs, results, handler, 0, null);

extern fn int lua_error(State* l) @cname("glint_lua_error");

extern fn int luaL_error(State* l, ZString format, ...) @cname("glint_luaL_error");

extern fn void luaL_requiref(State* l, ZString name, CFunction open, int global) @cname("glint_luaL_requiref");

extern fn int luaopen_base(State* l) @cname("glint_luaopen_base");

extern fn int luaopen_coroutine(State* l) @cname("glint_luaopen_coroutine");

extern fn int luaopen_math(State* l) @cname("glint_luaopen_math");

extern fn int luaopen_string(State* l) @cname("glint_luaopen_string");

extern fn int luaopen_table(State* l) @cname("glint_luaopen_table");

extern fn int luaopen_utf8(State* l) @cname("glint_luaopen_utf8");
