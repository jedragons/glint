// Raw bindings for Luau 0.751. See ../luau/LICENSE.txt and ../luau/lua_LICENSE.txt.
// Copyright (c) 2019-2026 Roblox Corporation
// Copyright (c) 1994-2019 Lua.org, PUC-Rio.

<*
 Luau's C ABI, including the public helpers from lua.h and lualib.h.
 Function names and argument order match the C headers. All stack indices are
 relative to the current call frame unless they are pseudo-indices.

 This build uses longjmp. A VM error can skip C3 defers between the error and
 its protected call. Keep cleanup outside that region. Pointers into the VM
 are borrowed, and their lifetime depends on the referenced value staying live.
*>
module luau::raw;

// luaconf.h — these values must agree with the linked VM.
const int LUA_USE_LONGJMP = 1;
const int LUA_IDSIZE = 256;
const int LUA_MINSTACK = 20;
const int LUAI_MAXCSTACK = 8000;
const int LUAI_MAXCALLS = 20000;
const int LUAI_MAXCCALLS = 200;
const int LUA_BUFFERSIZE = 512;
const int LUA_UTAG_LIMIT = 128;
const int LUA_LUTAG_LIMIT = 128;
const int LUA_SIZECLASSES = 40;
const int LUA_MEMORY_CATEGORIES = 256;
const int LUA_EXECUTION_CALLBACK_STORAGE = 512;
const int LUA_MINSTRTABSIZE = 32;
const int LUA_MAXCAPTURES = 32;
const int LUA_VECTOR_SIZE = 3;
const int LUA_VECTOR_DOUBLE = 0;
const int LUA_EXTRA_SIZE = LUA_VECTOR_SIZE - 2;
alias VectorType = float;

// lua.h
const int LUA_MULTRET = -1;
const int LUA_REGISTRYINDEX = -LUAI_MAXCSTACK - 2000;
const int LUA_ENVIRONINDEX = -LUAI_MAXCSTACK - 2001;
const int LUA_GLOBALSINDEX = -LUAI_MAXCSTACK - 2002;

fn int lua_upvalueindex(int i) @inline => LUA_GLOBALSINDEX - i;
fn bool lua_ispseudo(int i) @inline => i <= LUA_REGISTRYINDEX;

// Luau passes status codes, value tags and GC operations as C ints.
alias Status = int;
const Status LUA_OK = 0;
const Status LUA_YIELD = 1;
const Status LUA_ERRRUN = 2;
const Status LUA_ERRSYNTAX = 3;
const Status LUA_ERRMEM = 4;
const Status LUA_ERRERR = 5;
const Status LUA_BREAK = 6;

alias CoStatus = int;
const CoStatus LUA_CORUN = 0;
const CoStatus LUA_COSUS = 1;
const CoStatus LUA_CONOR = 2;
const CoStatus LUA_COFIN = 3;
const CoStatus LUA_COERR = 4;

<* Opaque VM thread. Only the main thread owns the VM. *>
typedef State = void;

<* A native function leaves its results on the stack and returns their count. *>
alias CFunction = fn int(State* l);
alias Continuation = fn int(State* l, int status);

<*
 Resize ptr, allocating when ptr is null and freeing when new_size is zero.
 A failed resize must leave the original block intact.
*>
alias Alloc = fn void*(void* ud, void* ptr, usz old_size, usz new_size);

<* Like Alloc, with an opaque VM allocation kind for the caged heap. *>
alias CageAlloc = fn void*(void* ud, void* ptr, usz old_size, usz new_size, int kind);

alias Type = int;
const Type LUA_TNONE = -1;
const Type LUA_TNIL = 0;
const Type LUA_TBOOLEAN = 1;
const Type LUA_TLIGHTUSERDATA = 2;
const Type LUA_TNUMBER = 3;
const Type LUA_TVECTOR = 4;
const Type LUA_TSTRING = 5;
const Type LUA_TTABLE = 6;
const Type LUA_TFUNCTION = 7;
const Type LUA_TUSERDATA = 8;
const Type LUA_TTHREAD = 9;
const Type LUA_TBUFFER = 10;
const Type LUA_TCLASS = 11;
const Type LUA_TOBJECT = 12;
// Internal GC tags follow the public value types.
const Type LUA_TDEADKEY = 13;
const Type LUA_TPROTO = 14;
const Type LUA_TUPVAL = 15;
const Type LUA_T_ALL = 16;
const Type LUA_T_COUNT = LUA_TDEADKEY;

alias Number = double;
alias Integer = int;
alias Unsigned = uint;

alias GCOp = int;
const GCOp LUA_GCSTOP = 0;
const GCOp LUA_GCRESTART = 1;
const GCOp LUA_GCCOLLECT = 2;
const GCOp LUA_GCCOUNT = 3;
const GCOp LUA_GCCOUNTB = 4;
const GCOp LUA_GCISRUNNING = 5;
const GCOp LUA_GCSTEP = 6;
const GCOp LUA_GCSETGOAL = 7;
const GCOp LUA_GCSETSTEPMUL = 8;
const GCOp LUA_GCSETSTEPSIZE = 9;
const GCOp LUA_GCISPAUSED = 10;

const int LUA_NOREF = -1;
const int LUA_REFNIL = 0;

// State and stack

<*
 Create a VM. The allocator and its user data must remain valid until lua_close returns.
 @return "The main thread, or null if initialization failed."
*>
extern fn State* lua_newstate(Alloc allocator, void* ud) @cname("lua_newstate");

<* Close the entire VM, invalidating all its threads, references and borrowed pointers. *>
extern fn void lua_close(State* l) @cname("lua_close");

<* Push a new coroutine and return its borrowed state. Keep a Lua reference to prevent collection. *>
extern fn State* lua_newthread(State* l) @cname("lua_newthread");

<* Return the main thread of the same VM without changing the stack. *>
extern fn State* lua_mainthread(State* l) @cname("lua_mainthread");

<* Close open upvalues and discard the thread's execution stack so it can be reused. *>
extern fn void lua_resetthread(State* l) @cname("lua_resetthread");

extern fn int lua_isthreadreset(State* l) @cname("lua_isthreadreset");

<* Convert a relative stack index to an absolute index, preserving pseudo-indices. *>
extern fn int lua_absindex(State* l, int idx) @cname("lua_absindex");

extern fn int lua_gettop(State* l) @cname("lua_gettop");

<* Set the stack top, filling new slots with nil. A negative index is relative to the current top. *>
extern fn void lua_settop(State* l, int idx) @cname("lua_settop");

<* Push a copy of the value at idx. *>
extern fn void lua_pushvalue(State* l, int idx) @cname("lua_pushvalue");

<* Remove a stack slot and shift higher slots down by one. *>
extern fn void lua_remove(State* l, int idx) @cname("lua_remove");

<* Move the top value to idx, shifting the intervening values up by one. *>
extern fn void lua_insert(State* l, int idx) @cname("lua_insert");

<* Pop the top value into the specified slot. *>
extern fn void lua_replace(State* l, int idx) @cname("lua_replace");

<* Reserve size additional slots. Return zero on stack limit or allocation failure. *>
extern fn int lua_checkstack(State* l, int size) @cname("lua_checkstack");

<* Grow the stack without the normal C frame limit. Allocation failure can raise a VM error. *>
extern fn void lua_rawcheckstack(State* l, int size) @cname("lua_rawcheckstack");

<* Move the top n values between threads of the same VM, preserving order. *>
extern fn void lua_xmove(State* from, State* to, int n) @cname("lua_xmove");

<* Push a copy of the value at idx on another thread of the same VM. *>
extern fn void lua_xpush(State* from, State* to, int idx) @cname("lua_xpush");

// Value inspection and conversion

<* Accept numbers and strings convertible to numbers. *>
extern fn int lua_isnumber(State* l, int idx) @cname("lua_isnumber");

<* Accept strings and numbers. Use lua_type for an exact string check. *>
extern fn int lua_isstring(State* l, int idx) @cname("lua_isstring");

extern fn int lua_iscfunction(State* l, int idx) @cname("lua_iscfunction");
extern fn int lua_isLfunction(State* l, int idx) @cname("lua_isLfunction");

<* Accept both full and light userdata. *>
extern fn int lua_isuserdata(State* l, int idx) @cname("lua_isuserdata");

<* Return a type tag, or LUA_TNONE for a missing slot. *>
extern fn int lua_type(State* l, int idx) @cname("lua_type");

extern fn ZString lua_typename(State* l, int tp) @cname("lua_typename");

<* Compare two values, invoking an equality metamethod when applicable. *>
extern fn int lua_equal(State* l, int idx1, int idx2) @cname("lua_equal");

<* Compare two values without invoking metamethods. *>
extern fn int lua_rawequal(State* l, int idx1, int idx2) @cname("lua_rawequal");

<* Perform a Luau less-than comparison. This can call a metamethod or raise an error. *>
extern fn int lua_lessthan(State* l, int idx1, int idx2) @cname("lua_lessthan");

<* For each numeric conversion, pass a non-null isnum to distinguish a conversion failure from zero. *>
extern fn double lua_tonumberx(State* l, int idx, int* isnum) @cname("lua_tonumberx");
extern fn int lua_tointegerx(State* l, int idx, int* isnum) @cname("lua_tointegerx");
extern fn uint lua_tounsignedx(State* l, int idx, int* isnum) @cname("lua_tounsignedx");

<* Borrow vector components or return null. Stack relocation can invalidate the pointer. *>
extern fn VectorType* lua_tovector(State* l, int idx) @cname("lua_tovector");

extern fn int lua_toboolean(State* l, int idx) @cname("lua_toboolean");

<*
 Borrow string bytes while the value is reachable. A number is converted in its stack slot.
 Pass len to obtain the byte length, including any embedded zeros. Failure returns null.
*>
extern fn ZString lua_tolstring(State* l, int idx, usz* len) @cname("lua_tolstring");

<* Borrow an existing string and optionally report its atom. Other types return null. *>
extern fn ZString lua_tostringatom(State* l, int idx, int* atom) @cname("lua_tostringatom");
extern fn ZString lua_tolstringatom(State* l, int idx, usz* len, int* atom) @cname("lua_tolstringatom");

<* Borrow the current namecall method name and optionally report its atom. *>
extern fn ZString lua_namecallatom(State* l, int* atom) @cname("lua_namecallatom");

<* Return the length of a string, table, full userdata or buffer, or zero for other types. *>
extern fn int lua_objlen(State* l, int idx) @cname("lua_objlen");

extern fn CFunction lua_tocfunction(State* l, int idx) @cname("lua_tocfunction");
extern fn void* lua_tolightuserdata(State* l, int idx) @cname("lua_tolightuserdata");
extern fn void* lua_tolightuserdatatagged(State* l, int idx, int tag) @cname("lua_tolightuserdatatagged");

<* Return full userdata storage or the pointer carried by light userdata. *>
extern fn void* lua_touserdata(State* l, int idx) @cname("lua_touserdata");

<* Borrow full userdata storage only when the tag matches. *>
extern fn void* lua_touserdatatagged(State* l, int idx, int tag) @cname("lua_touserdatatagged");

extern fn int lua_userdatatag(State* l, int idx) @cname("lua_userdatatag");
extern fn int lua_lightuserdatatag(State* l, int idx) @cname("lua_lightuserdatatag");
extern fn State* lua_tothread(State* l, int idx) @cname("lua_tothread");

<* Borrow a buffer's storage and optionally obtain its byte length. Other types return null. *>
extern fn void* lua_tobuffer(State* l, int idx, usz* len) @cname("lua_tobuffer");

<* Obtain a pointer for identity comparisons and diagnostics. Do not dereference it. *>
extern fn void* lua_topointer(State* l, int idx) @cname("lua_topointer");

// Pushing values

extern fn void lua_pushnil(State* l) @cname("lua_pushnil");
extern fn void lua_pushnumber(State* l, double n) @cname("lua_pushnumber");
extern fn void lua_pushinteger(State* l, int n) @cname("lua_pushinteger");
extern fn void lua_pushunsigned(State* l, uint n) @cname("lua_pushunsigned");
extern fn void lua_pushvector(State* l, VectorType x, VectorType y, VectorType z) @cname("lua_pushvector");

<* Copy exactly len bytes, preserving embedded zeros. The source must be non-null even for an empty string. *>
extern fn void lua_pushlstring(State* l, char* s, usz len) @cname("lua_pushlstring");

<* Copy a null-terminated string, or push nil for a null pointer. *>
extern fn void lua_pushstring(State* l, ZString s) @cname("lua_pushstring");

<* The platform C va_list parameter type. *>
alias VaList @feat(!AARCH64, WIN32, DARWIN) = CVaList;

<* Linux and Android AArch64 pass the AAPCS64 va_list record by value. *>
struct VaList @feat(AARCH64 & !WIN32 & !DARWIN)
{
    void* stack;
    void* gr_top;
    void* vr_top;
    int gr_offs;
    int vr_offs;
}

<* Push the formatted string and return a borrowed pointer to it. *>
extern fn ZString lua_pushvfstring(State* l, ZString fmt, VaList argp) @cname("lua_pushvfstring");
extern fn ZString lua_pushfstringL(State* l, ZString fmt, ...) @cname("lua_pushfstringL");

<* Consume nup values and push a native closure. Both the debug name and continuation may be null. *>
extern fn void lua_pushcclosurek(
    State* l, CFunction func, ZString debugname, int nup, Continuation cont
) @cname("lua_pushcclosurek");

extern fn void lua_pushboolean(State* l, int b) @cname("lua_pushboolean");

<* Push the running thread and return nonzero if it is the main thread. *>
extern fn int lua_pushthread(State* l) @cname("lua_pushthread");

<* Release native resources during collection. Avoid reentering the VM in this callback. *>
alias Destructor = fn void(State* l, void* userdata);

extern fn void lua_pushlightuserdatatagged(State* l, void* p, int tag) @cname("lua_pushlightuserdatatagged");

<* Push full userdata and return its VM-owned storage. *>
extern fn void* lua_newuserdatatagged(State* l, usz size, int tag) @cname("lua_newuserdatatagged");

<* Push userdata with the metatable registered for tag. *>
extern fn void* lua_newuserdatataggedwithmetatable(
    State* l, usz size, int tag
) @cname("lua_newuserdatataggedwithmetatable");

<* Push userdata with a per-instance destructor and return its VM-owned storage. *>
extern fn void* lua_newuserdatadtor(State* l, usz size, Destructor dtor) @cname("lua_newuserdatadtor");

<* Push a buffer and return its VM-owned storage. *>
extern fn void* lua_newbuffer(State* l, usz size) @cname("lua_newbuffer");

// Tables and environments

<* Replace the top key with its value, allowing __index. Return the resulting type tag. *>
extern fn int lua_gettable(State* l, int idx) @cname("lua_gettable");

<* Push the named field, allowing __index. Return the resulting type tag. *>
extern fn int lua_getfield(State* l, int idx, ZString key) @cname("lua_getfield");

<* Push the named field directly and return its type tag. *>
extern fn int lua_rawgetfield(State* l, int idx, ZString key) @cname("lua_rawgetfield");

<* Replace the top key with its value without invoking __index. Return the resulting type tag. *>
extern fn int lua_rawget(State* l, int idx) @cname("lua_rawget");

<* Push the indexed value directly and return its type tag. *>
extern fn int lua_rawgeti(State* l, int idx, int n) @cname("lua_rawgeti");
extern fn int lua_rawgetptagged(State* l, int idx, void* p, int tag) @cname("lua_rawgetptagged");

<* Push an empty table with space for narr array items and nrec hash entries. *>
extern fn void lua_createtable(State* l, int narr, int nrec) @cname("lua_createtable");

extern fn void lua_setreadonly(State* l, int idx, int enabled) @cname("lua_setreadonly");
extern fn int lua_getreadonly(State* l, int idx) @cname("lua_getreadonly");
extern fn void lua_setsafeenv(State* l, int idx, int enabled) @cname("lua_setsafeenv");

<* Push the object's metatable if present. Otherwise return zero with the stack unchanged. *>
extern fn int lua_getmetatable(State* l, int objindex) @cname("lua_getmetatable");

<* Push the environment of a function or thread, or nil for another type. *>
extern fn void lua_getfenv(State* l, int idx) @cname("lua_getfenv");

<* Pop a key and value and assign them, allowing __newindex. *>
extern fn void lua_settable(State* l, int idx) @cname("lua_settable");

<* Pop a value and assign the named field, allowing __newindex. *>
extern fn void lua_setfield(State* l, int idx, ZString key) @cname("lua_setfield");

<* Pop the value and write the named field directly. *>
extern fn void lua_rawsetfield(State* l, int idx, ZString key) @cname("lua_rawsetfield");

<* Pop a key and value and assign them without invoking __newindex. *>
extern fn void lua_rawset(State* l, int idx) @cname("lua_rawset");

<* Pop a value and write it directly under an integer or tagged light userdata key. *>
extern fn void lua_rawseti(State* l, int idx, int n) @cname("lua_rawseti");
extern fn void lua_rawsetptagged(State* l, int idx, void* p, int tag) @cname("lua_rawsetptagged");

<* Pop a table or nil and assign it as the object's metatable. *>
extern fn int lua_setmetatable(State* l, int objindex) @cname("lua_setmetatable");

<* Pop an environment table. Return zero if the target cannot have an environment. *>
extern fn int lua_setfenv(State* l, int idx) @cname("lua_setfenv");

// Loading and calls

<*
 Load bytecode into the environment at env, or the thread globals when env is zero.
 @return "Zero with a function pushed on success, or nonzero with an error on the stack."
*>
extern fn int luau_load(State* l, ZString chunkname, char* data, usz size, int env) @cname("luau_load");

alias BytecodeRelease = fn void(void* owner);

<*
 Load bytecode with nested functions built on demand. This takes ownership of owner.
 Keep data unchanged and alive until release(owner), which may run before luau_loadlazy returns.
 A null release callback leaves lifetime management to the caller.
*>
extern fn int luau_loadlazy(
    State* l, ZString chunkname, char* data, usz size, int env, void* owner, BytecodeRelease release
) @cname("luau_loadlazy");

<* Replace the function and nargs arguments with its results. Errors propagate to the enclosing protected call. *>
extern fn void lua_call(State* l, int nargs, int nresults) @cname("lua_call");

<*
 Call the function below nargs arguments. Pass zero for errfunc to omit the error handler.
 @return "A VM status. On a caught error the error object replaces the function and its arguments."
*>
extern fn int lua_pcall(State* l, int nargs, int nresults, int errfunc) @cname("lua_pcall");

<*
 Call func under VM protection with ud as its sole light userdata argument.
 Success discards results. Failure leaves an error object on the stack.
*>
extern fn int lua_cpcall(State* l, CFunction func, void* ud) @cname("lua_cpcall");

<* Call from a yieldable native closure with a registered continuation. *>
extern fn int lua_callyieldable(State* l, int nargs, int nresults) @cname("lua_callyieldable");
extern fn int lua_pcallyieldable(State* l, int nargs, int nresults, int errfunc) @cname("lua_pcallyieldable");

// Coroutines

extern fn int lua_yield(State* l, int nresults) @cname("lua_yield");
extern fn int lua_break(State* l) @cname("lua_break");
extern fn int lua_resume(State* l, State* from, int narg) @cname("lua_resume");

<* Resume a suspended thread with the error object at its stack top. *>
extern fn int lua_resumeerror(State* l, State* from) @cname("lua_resumeerror");

extern fn int lua_status(State* l) @cname("lua_status");
extern fn int lua_isyieldable(State* l) @cname("lua_isyieldable");
extern fn void* lua_getthreaddata(State* l) @cname("lua_getthreaddata");
extern fn void lua_setthreaddata(State* l, void* data) @cname("lua_setthreaddata");
extern fn int lua_costatus(State* l, State* co) @cname("lua_costatus");
extern fn int lua_hasfinalizers(State* l) @cname("lua_hasfinalizers");

<* Push a single-use function to run the coroutine's pending finalizers. A nonzero toclose cancels it. *>
extern fn void lua_pushfinalizerfunction(State* l, State* co, int toclose) @cname("lua_pushfinalizerfunction");

<* Register the value at idx as a finalizer on a live coroutine other than the main thread. *>
extern fn void lua_addfinalizer(State* l, State* co, int idx) @cname("lua_addfinalizer");

// Garbage collection and memory statistics

extern fn int lua_gc(State* l, int what, int data) @cname("lua_gc");

alias CategoryName = fn ZString(State* l, char memcat);

<* Write a JSON memory dump to a C FILE*. The category name callback is optional. *>
extern fn void lua_memorydump(State* l, void* file, CategoryName category_name) @cname("lua_memorydump");

extern fn void lua_setmemcat(State* l, int category) @cname("lua_setmemcat");

<* Report memory in bytes for one category or, with a negative category, for the whole VM. *>
extern fn usz lua_totalbytes(State* l, int category) @cname("lua_totalbytes");

<* Return allocated bytes per second or -1 when the rate cannot be measured. *>
extern fn long lua_allocationrate(State* l) @cname("lua_allocationrate");

// Errors, iteration and miscellaneous operations

<* Raise the top error object. A VM long jump bypasses pending C3 defers. *>
extern fn void lua_error(State* l) @noreturn @cname("lua_error");

<* Replace the top key with the next key and value, or pop the last key and return zero at the end. *>
extern fn int lua_next(State* l, int idx) @cname("lua_next");

<* Start with iter zero. Each step pushes a key and value and returns the next cursor, or -1 at the end. *>
extern fn int lua_rawiter(State* l, int idx, int iter) @cname("lua_rawiter");

<* Replace the top n values with their concatenation. *>
extern fn void lua_concat(State* l, int n) @cname("lua_concat");

extern fn void lua_setpointerencodekey(State* l, ulong a, ulong b, ulong c, ulong d) @cname("lua_setpointerencodekey");
extern fn uptr lua_encodepointer(State* l, uptr p) @cname("lua_encodepointer");
extern fn double lua_clock() @cname("lua_clock");

// Userdata and embedder GC integration

extern fn void lua_setuserdatatag(State* l, int idx, int tag) @cname("lua_setuserdatatag");
extern fn void lua_setuserdatadtor(State* l, int tag, Destructor dtor) @cname("lua_setuserdatadtor");
extern fn Destructor lua_getuserdatadtor(State* l, int tag) @cname("lua_getuserdatadtor");

<* GC callbacks must avoid reentry and any operation that could mutate the VM. *>
alias UserdataMark = fn void(State* l, void* ud);
alias EmbedderMark = fn void(State* l, int ref);

<* A null markref begins a cycle. Otherwise mark reachable weak references and return nonzero on progress. *>
alias EmbedderGc = fn int(State* l, EmbedderMark markref);

extern fn void lua_setuserdatamark(State* l, int tag, UserdataMark markfn) @cname("lua_setuserdatamark");
extern fn void lua_setembeddergc(State* l, EmbedderGc callback) @cname("lua_setembeddergc");

<* Create a weak reference. The embedder must mark it during collection to retain its target. *>
extern fn int lua_weakref(State* l, int idx) @cname("lua_weakref");
extern fn int lua_weakunref(State* l, int ref) @cname("lua_weakunref");

<* Push the weakly referenced value or nil and return the pushed type tag. *>
extern fn int lua_getweakref(State* l, int ref) @cname("lua_getweakref");

<* Pop and register the metatable for a tag. A tag's metatable can only be assigned once. *>
extern fn void lua_setuserdatametatable(State* l, int tag) @cname("lua_setuserdatametatable");

<* Push the registered metatable or nil. *>
extern fn void lua_getuserdatametatable(State* l, int tag) @cname("lua_getuserdatametatable");

extern fn ZString lua_getuserdataname(State* l, int tag) @cname("lua_getuserdataname");

<* A cached slot may have been set by another tag. Validate it before use. *>
alias UserdataDirectAccess = fn void(State* l, void* data, int atom, ushort* cachedslot, int utag);
alias UserdataDirectNamecall = fn int(State* l, void* data, int atom, ushort* cachedslot, int utag);

<* Register experimental direct access for existing __index, __newindex and __namecall metamethods. *>
extern fn int lua_registeruserdatadirectaccess(
    State* l, int tag, UserdataDirectAccess get, UserdataDirectAccess set, UserdataDirectNamecall namecall
) @cname("lua_registeruserdatadirectaccess");

<* Direct field handlers receive a VM result slot. Write it with a lua_userdatadirectfield_set function. *>
alias UserdataDirectFieldGet = fn void(void* ud, void* result);

extern fn void lua_registeruserdatadirectfieldget(
    State* l, int tag, ZString field, UserdataDirectFieldGet callback
) @cname("lua_registeruserdatadirectfieldget");

extern fn void lua_userdatadirectfield_setnumber(void* result, double n) @cname("lua_userdatadirectfield_setnumber");
extern fn void lua_userdatadirectfield_setvector(
    void* result, VectorType x, VectorType y, VectorType z
) @cname("lua_userdatadirectfield_setvector");
extern fn void lua_userdatadirectfield_setboolean(void* result, int b) @cname("lua_userdatadirectfield_setboolean");
extern fn void lua_userdatadirectfield_setnil(void* result) @cname("lua_userdatadirectfield_setnil");

extern fn void lua_setlightuserdataname(State* l, int tag, ZString name) @cname("lua_setlightuserdataname");
extern fn ZString lua_getlightuserdataname(State* l, int tag) @cname("lua_getlightuserdataname");

<* Push a copy of the Luau closure at idx. *>
extern fn void lua_clonefunction(State* l, int idx) @cname("lua_clonefunction");

extern fn int lua_usesexport(State* l, int idx) @cname("lua_usesexport");
extern fn void lua_cleartable(State* l, int idx) @cname("lua_cleartable");

<* Push a shallow copy of the table at idx. *>
extern fn void lua_clonetable(State* l, int idx) @cname("lua_clonetable");

<* Return the VM allocator and optionally write its user data to ud. *>
extern fn Alloc lua_getallocf(State* l, void** ud) @cname("lua_getallocf");

// Registry references

<* Pin the value at idx without popping it. Nil produces LUA_REFNIL. *>
extern fn int lua_ref(State* l, int idx) @cname("lua_ref");

<* Release a registry reference and return LUA_NOREF. *>
extern fn int lua_unref(State* l, int ref) @cname("lua_unref");

// Function-like macros in lua.h. These helpers introduce no new C symbols.

<* Push the value pinned by ref and return its type tag. *>
fn int lua_getref(State* l, int ref) @inline => lua_rawgeti(l, LUA_REGISTRYINDEX, ref);

fn double lua_tonumber(State* l, int i) @inline => lua_tonumberx(l, i, null);
fn int lua_tointeger(State* l, int i) @inline => lua_tointegerx(l, i, null);
fn uint lua_tounsigned(State* l, int i) @inline => lua_tounsignedx(l, i, null);

<* Remove n values from the top of the current stack frame. *>
fn void lua_pop(State* l, int n) @inline => lua_settop(l, -n - 1);

fn void lua_newtable(State* l) @inline => lua_createtable(l, 0, 0);
fn void* lua_newuserdata(State* l, usz size) @inline => lua_newuserdatatagged(l, size, 0);
fn int lua_strlen(State* l, int i) @inline => lua_objlen(l, i);

fn bool lua_isfunction(State* l, int n) @inline => lua_type(l, n) == LUA_TFUNCTION;
fn bool lua_istable(State* l, int n) @inline => lua_type(l, n) == LUA_TTABLE;
fn bool lua_islightuserdata(State* l, int n) @inline => lua_type(l, n) == LUA_TLIGHTUSERDATA;
fn bool lua_isnil(State* l, int n) @inline => lua_type(l, n) == LUA_TNIL;
fn bool lua_isboolean(State* l, int n) @inline => lua_type(l, n) == LUA_TBOOLEAN;
fn bool lua_isvector(State* l, int n) @inline => lua_type(l, n) == LUA_TVECTOR;
fn bool lua_isthread(State* l, int n) @inline => lua_type(l, n) == LUA_TTHREAD;
fn bool lua_isbuffer(State* l, int n) @inline => lua_type(l, n) == LUA_TBUFFER;
fn bool lua_isnone(State* l, int n) @inline => lua_type(l, n) == LUA_TNONE;
fn bool lua_isnoneornil(State* l, int n) @inline => lua_type(l, n) <= LUA_TNIL;
fn bool lua_isclass(State* l, int n) @inline => lua_type(l, n) == LUA_TCLASS;
fn bool lua_isobject(State* l, int n) @inline => lua_type(l, n) == LUA_TOBJECT;

<* Push all bytes of the literal, including embedded zero bytes. *>
fn void lua_pushliteral(State* l, String s) @inline => lua_pushlstring(l, s.ptr, (usz)s.len);

<* Push a native function. The VM interns the optional debug name. *>
fn void lua_pushcfunction(State* l, CFunction func, ZString debugname) @inline
{
    lua_pushcclosurek(l, func, debugname, 0, null);
}

<* Consume nup upvalues and push a closure. The VM interns the optional debug name. *>
fn void lua_pushcclosure(State* l, CFunction func, ZString debugname, int nup) @inline
{
    lua_pushcclosurek(l, func, debugname, nup, null);
}

fn void lua_pushlightuserdata(State* l, void* p) @inline => lua_pushlightuserdatatagged(l, p, 0);
fn int lua_rawgetp(State* l, int idx, void* p) @inline => lua_rawgetptagged(l, idx, p, 0);
fn void lua_rawsetp(State* l, int idx, void* p) @inline => lua_rawsetptagged(l, idx, p, 0);
fn void lua_setglobal(State* l, ZString s) @inline => lua_setfield(l, LUA_GLOBALSINDEX, s);
fn int lua_getglobal(State* l, ZString s) @inline => lua_getfield(l, LUA_GLOBALSINDEX, s);
fn ZString lua_tostring(State* l, int i) @inline => lua_tolstring(l, i, null);
alias lua_pushfstring = lua_pushfstringL;

// Debugging and profiling

<*
 Activation record populated by lua_getinfo. Only read the fields requested
 in what. short_src can point into ssbuf, so keep the record at a stable address.
*>
struct Debug
{
    ZString name;       // n
    ZString what;       // s
    ZString source;     // s
    ZString short_src;  // s
    int linedefined;    // s
    int currentline;    // l
    int protoid;        // p
    int bytecodeid;     // p
    char nupvals;       // u
    char nparams;       // a
    char isvararg;      // a
    void* userdata;     // only valid in lua_callhook
    char[LUA_IDSIZE] ssbuf;
}

alias Hook = fn void(State* l, Debug* ar);

<* Invoke a hook on a suspended thread. The hook receives userdata through its Debug record. *>
extern fn void lua_callhook(State* l, Hook hook, void* userdata) @cname("lua_callhook");
extern fn int lua_stackdepth(State* l) @cname("lua_stackdepth");

<* A negative level selects a function on the stack. The 'f' option also pushes the function. *>
extern fn int lua_getinfo(State* l, int level, ZString what, Debug* ar) @cname("lua_getinfo");

<* Push argument n if available and return the number of values pushed. *>
extern fn int lua_getargument(State* l, int level, int n) @cname("lua_getargument");

<* Push the local value and return its name, or return null if unavailable. *>
extern fn ZString lua_getlocal(State* l, int level, int n) @cname("lua_getlocal");
extern fn ZString lua_setlocal(State* l, int level, int n) @cname("lua_setlocal");

<* Push the upvalue and return its name, or return null for an invalid index. *>
extern fn ZString lua_getupvalue(State* l, int funcindex, int n) @cname("lua_getupvalue");

<* Pop the replacement value on success. Return null if the upvalue is absent. *>
extern fn ZString lua_setupvalue(State* l, int funcindex, int n) @cname("lua_setupvalue");
extern fn int lua_hascustomexecution(State* l, int level) @cname("lua_hascustomexecution");
extern fn int lua_incustomexecution(State* l, int level) @cname("lua_incustomexecution");
extern fn void lua_singlestep(State* l, int enabled) @cname("lua_singlestep");
extern fn int lua_breakpoint(State* l, int funcindex, int line, int enabled) @cname("lua_breakpoint");

<* Only call this from a debug callback. *>
extern fn int lua_atbreakpoint(State* l) @cname("lua_atbreakpoint");

<* The shared result buffer is overwritten by subsequent calls and is unsafe to use concurrently. *>
extern fn ZString lua_debugtrace(State* l) @cname("lua_debugtrace");

alias Coverage = fn void(void* context, ZString function, int linedefined, int depth, int* hits, usz size);
alias CounterFunction = fn void(void* context, ZString function, int linedefined);
alias CounterValue = fn void(void* context, int kind, int line, ulong hits);

<* Visit coverage for a Luau function and its nested functions. hits is borrowed during the callback. *>
extern fn void lua_getcoverage(State* l, int funcindex, void* context, Coverage callback) @cname("lua_getcoverage");

<* Visit each function before visiting its counters. *>
extern fn void lua_getcounters(
    State* l, int funcindex, void* context, CounterFunction functionvisit, CounterValue countervisit
) @cname("lua_getcounters");

alias Interrupt = fn void(State* l, int gc);
alias Panic = fn void(State* l, int errcode);
alias UserThread = fn void(State* parent, State* l);
alias UserAtom = fn short(State* l, char* s, usz len);
alias UserFinalizer = fn void(State* l, State* co);
alias ThreadCallback = fn void(State* l);
alias OnAllocate = fn void(State* l, void* block, usz old_size, usz new_size, char memcat, int tt, int tag);
alias OnFree = fn void(State* l, void* block);

<*
 All threads of a VM share this callback table. Only interrupt may be changed
 from another thread. Set the other callbacks while the VM is idle.
*>
struct Callbacks
{
    void* userdata;
    Interrupt interrupt;
    Panic panic;
    UserThread userthread; // parent is null when a thread is destroyed
    UserAtom useratom;
    UserFinalizer userfinalizer;
    Hook debugbreak;
    Hook debugstep;
    Hook debuginterrupt;
    ThreadCallback debugprotectederror;
    OnAllocate onallocate;
    ThreadCallback preresume;
    ThreadCallback postresume;
    OnFree onfree;
}

extern fn Callbacks* lua_callbacks(State* l) @cname("lua_callbacks");

<*
 Install the cage immediately after lua_newstate, before creating other objects.
 The embedder is responsible for freeing the cage when the main state closes.
*>
extern fn void lua_setmemorycage(State* l, CageAlloc allocator, void* ud) @cname("lua_setmemorycage");

// lualib.h

<* One named native function. Terminate a registration array with an entry whose name is null. *>
struct Reg
{
    ZString name;
    CFunction func;
}

<*
 Install the functions in regs. With a library name, find or create the library and push its table.
 With a null name, install the functions in the table already on top of the stack.
*>
extern fn void luaL_register(State* l, ZString libname, Reg* regs) @cname("luaL_register");

<* Push the metafield and return 1, or leave the stack unchanged and return 0 if absent. *>
extern fn int luaL_getmetafield(State* l, int obj, ZString event) @cname("luaL_getmetafield");

<* Call the metamethod with the object as its argument and push one result. Return 0 if absent. *>
extern fn int luaL_callmeta(State* l, int obj, ZString event) @cname("luaL_callmeta");

<* Raise a VM error describing the expected argument type. *>
extern fn void luaL_typeerrorL(State* l, int narg, ZString tname) @noreturn @cname("luaL_typeerrorL");

<* Raise a VM error describing an invalid argument. *>
extern fn void luaL_argerrorL(State* l, int narg, ZString extramsg) @noreturn @cname("luaL_argerrorL");

<*
 Borrow the string at narg, converting numbers in place. Raise a VM error if conversion fails.
 Pass a length pointer to retain embedded zero bytes.
*>
extern fn ZString luaL_checklstring(State* l, int narg, usz* len) @cname("luaL_checklstring");

<* For a missing or nil argument, return def and report its length, or zero for a null default. *>
extern fn ZString luaL_optlstring(State* l, int narg, ZString def, usz* len) @cname("luaL_optlstring");

<* Read a number or numeric string. Raise a VM error on failure. *>
extern fn double luaL_checknumber(State* l, int narg) @cname("luaL_checknumber");

<* Check a number, using def for a missing or nil argument. *>
extern fn double luaL_optnumber(State* l, int narg, double def) @cname("luaL_optnumber");

<* Require a boolean value and return 0 or 1. Other types raise a VM error. *>
extern fn int luaL_checkboolean(State* l, int narg) @cname("luaL_checkboolean");

<* Check a boolean, using def for a missing or nil argument. *>
extern fn int luaL_optboolean(State* l, int narg, int def) @cname("luaL_optboolean");

<* Convert a numeric argument to a signed integer. Raise a VM error for nonnumeric input. *>
extern fn int luaL_checkinteger(State* l, int narg) @cname("luaL_checkinteger");

<* Check a signed integer, using def for a missing or nil argument. *>
extern fn int luaL_optinteger(State* l, int narg, int def) @cname("luaL_optinteger");

<* Convert a numeric argument to an unsigned integer. Raise a VM error for nonnumeric input. *>
extern fn uint luaL_checkunsigned(State* l, int narg) @cname("luaL_checkunsigned");

<* Check an unsigned integer, using def for a missing or nil argument. *>
extern fn uint luaL_optunsigned(State* l, int narg, uint def) @cname("luaL_optunsigned");

<* Borrow the vector components at narg. Raise a VM error for other types. *>
extern fn VectorType* luaL_checkvector(State* l, int narg) @cname("luaL_checkvector");

<* Check a vector, borrowing def instead for a missing or nil argument. *>
extern fn VectorType* luaL_optvector(State* l, int narg, VectorType* def) @cname("luaL_optvector");

<* Reserve space for additional stack entries or raise a VM error. *>
extern fn void luaL_checkstack(State* l, int space, ZString msg) @cname("luaL_checkstack");

<* Raise a VM error unless the argument has the specified type tag. *>
extern fn void luaL_checktype(State* l, int narg, int t) @cname("luaL_checktype");

<* Raise a VM error for a missing argument. An explicit nil is accepted. *>
extern fn void luaL_checkany(State* l, int narg) @cname("luaL_checkany");

<* Push the named registry entry. Return 1 when a new metatable was created, otherwise 0. *>
extern fn int luaL_newmetatable(State* l, ZString tname) @cname("luaL_newmetatable");

<* Borrow userdata with the named metatable or raise a VM error. *>
extern fn void* luaL_checkudata(State* l, int ud, ZString tname) @cname("luaL_checkudata");

<* Borrow userdata with the supplied tag or raise a VM error. *>
extern fn void* luaL_checkudatatagged(State* l, int ud, int tag) @cname("luaL_checkudatatagged");

<* Borrow a Luau buffer's bytes and optionally read its length. Raise a VM error on a type mismatch. *>
extern fn void* luaL_checkbuffer(State* l, int narg, usz* len) @cname("luaL_checkbuffer");

<* Push a source location prefix or the empty string if no location is available. *>
extern fn void luaL_where(State* l, int level) @cname("luaL_where");

<* Format a message with a source location and raise a VM error. This can jump past C3 defers. *>
extern fn void luaL_errorL(State* l, ZString fmt, ...) @noreturn @cname("luaL_errorL");

<* Return the zero-based index in the null-terminated list of names. Invalid options raise a VM error. *>
extern fn int luaL_checkoption(State* l, int narg, ZString def, ZString* list) @cname("luaL_checkoption");

<* Push and borrow a string representation. This may invoke the value's __tostring metamethod. *>
extern fn ZString luaL_tolstring(State* l, int idx, usz* len) @cname("luaL_tolstring");

<* Create a VM with Luau's default allocator. Return null on failure. Release a successful result with lua_close. *>
extern fn State* luaL_newstate() @cname("luaL_newstate");

<* Follow a dotted path, creating missing tables. Push the table on success or return the conflicting suffix. *>
extern fn ZString luaL_findtable(State* l, int idx, ZString fname, int szhint) @cname("luaL_findtable");

<* Borrow the VM's descriptive type name for a stack value. *>
extern fn ZString luaL_typename(State* l, int idx) @cname("luaL_typename");

<* Push a traceback of source onto l, optionally prefixed by msg. The starting level must be nonnegative. *>
extern fn void luaL_traceback(State* l, State* source, ZString msg, int level) @cname("luaL_traceback");

alias luaL_error = luaL_errorL;
alias luaL_typeerror = luaL_typeerrorL;
alias luaL_argerror = luaL_argerrorL;

<* Raise an argument error only when the condition fails. *>
macro void luaL_argcheck(State* l, bool cond, int #arg, ZString #extramsg) @safemacro
{
    if (!cond) luaL_argerror(l, #arg, #extramsg);
}

<* Report the expected type only when the condition fails. *>
macro void luaL_argexpected(State* l, bool cond, int #arg, ZString #tname) @safemacro
{
    if (!cond) luaL_typeerror(l, #arg, #tname);
}

<* Check and borrow a string without requesting its byte length. *>
fn ZString luaL_checkstring(State* l, int narg) @inline => luaL_checklstring(l, narg, null);

<* Check a string, returning def for a missing or nil argument. *>
fn ZString luaL_optstring(State* l, int narg, ZString def) @inline => luaL_optlstring(l, narg, def, null);

<* Push the named registry entry and return its type tag. *>
fn int luaL_getmetatable(State* l, ZString name) @inline => lua_getfield(l, LUA_REGISTRYINDEX, name);

<* Evaluate the default only for a missing or nil argument. Otherwise call the supplied checker. *>
macro luaL_opt(State* l, #checker, int narg, #def) @safemacro
{
    return lua_isnoneornil(l, narg) ? #def : #checker(l, narg);
}

alias luaL_callyieldable = lua_callyieldable;
alias luaL_pcallyieldable = lua_pcallyieldable;

<* Opaque VM string storage used by Strbuf. *>
typedef TString = void;

<*
 Keep this structure at a stable address after initialization. The write pointer initially points into buffer.
 Larger strings use VM storage pinned on the stack. Keep it on top except when passing a value to luaL_addvalue.
*>
struct Strbuf
{
    char* p;
    char* end;
    State* l;
    TString* storage;
    char[LUA_BUFFERSIZE] buffer;
}

alias Buffer = Strbuf;

<* Initialize an empty string buffer in caller-owned storage. *>
extern fn void luaL_buffinit(State* l, Strbuf* b) @cname("luaL_buffinit");

<* Initialize a string buffer and return space for at least size bytes. *>
extern fn char* luaL_buffinitsize(State* l, Strbuf* b, usz size) @cname("luaL_buffinitsize");

<* Reserve space at the current write position. Growth can invalidate earlier pointers. *>
extern fn char* luaL_prepbuffsize(Buffer* b, usz size) @cname("luaL_prepbuffsize");

<* Append len bytes, including any embedded zero bytes. *>
extern fn void luaL_addlstring(Strbuf* b, char* s, usz len) @cname("luaL_addlstring");

<* Append and pop the top value if it converts to a string. Keep any VM buffer storage directly below it. *>
extern fn void luaL_addvalue(Strbuf* b) @cname("luaL_addvalue");

<* Append a value's string representation without removing it. May invoke __tostring. *>
extern fn void luaL_addvalueany(Strbuf* b, int idx) @cname("luaL_addvalueany");

<* Finish the buffer and leave its string on top of the stack. *>
extern fn void luaL_pushresult(Strbuf* b) @cname("luaL_pushresult");

<* Commit size bytes written into reserved space and finish the buffer. *>
extern fn void luaL_pushresultsize(Strbuf* b, usz size) @cname("luaL_pushresultsize");

<* Append and return one byte, extending the buffer if full. *>
fn char luaL_addchar(Strbuf* b, char c) @inline
{
    if (b.p >= b.end) luaL_prepbuffsize(b, 1);
    *b.p++ = c;
    return c;
}

<* Append the bytes before the first zero terminator. *>
fn void luaL_addstring(Strbuf* b, ZString s) @inline => luaL_addlstring(b, s, (usz)s.len());

// Built-in libraries

const ZString LUA_COLIBNAME = "coroutine";
const ZString LUA_TABLIBNAME = "table";
const ZString LUA_OSLIBNAME = "os";
const ZString LUA_STRLIBNAME = "string";
const ZString LUA_BITLIBNAME = "bit32";
const ZString LUA_BUFFERLIBNAME = "buffer";
const ZString LUA_UTF8LIBNAME = "utf8";
const ZString LUA_CLASSLIBNAME = "class";
const ZString LUA_MATHLIBNAME = "math";
const ZString LUA_DBLIBNAME = "debug";
const ZString LUA_VECLIBNAME = "vector";

extern fn int luaopen_base(State* l) @cname("luaopen_base");
extern fn int luaopen_coroutine(State* l) @cname("luaopen_coroutine");
extern fn int luaopen_table(State* l) @cname("luaopen_table");
extern fn int luaopen_os(State* l) @cname("luaopen_os");
extern fn int luaopen_string(State* l) @cname("luaopen_string");
extern fn int luaopen_bit32(State* l) @cname("luaopen_bit32");
extern fn int luaopen_buffer(State* l) @cname("luaopen_buffer");
extern fn int luaopen_utf8(State* l) @cname("luaopen_utf8");
extern fn int luaopen_class(State* l) @cname("luaopen_class");
extern fn int luaopen_math(State* l) @cname("luaopen_math");
extern fn int luaopen_debug(State* l) @cname("luaopen_debug");
extern fn int luaopen_vector(State* l) @cname("luaopen_vector");

<* Open the built-in libraries enabled by the VM. *>
extern fn void luaL_openlibs(State* l) @cname("luaL_openlibs");

<* Make global and library tables read-only and mark the global environment safe. *>
extern fn void luaL_sandbox(State* l) @cname("luaL_sandbox");

<* Give a thread a fresh writable global table whose reads fall back to the original globals. *>
extern fn void luaL_sandboxthread(State* l) @cname("luaL_sandboxthread");

// luacode.h

<* A compiler-owned constant. Pass its address to the luau_set_compile_constant_* functions. *>
alias CompileConstant = void*;

<* Return a LuauBytecodeType ID for a known library member. *>
alias LibraryMemberTypeCallback = fn int(ZString library, ZString member);

<* Set a known library member's constant value during compilation. *>
alias LibraryMemberConstantCallback = fn void(ZString library, ZString member, CompileConstant* constant);

<*
 Pass null to luau_compile for Luau defaults. An explicit zeroed structure disables optimization and debug info.
 The four string lists are null-terminated arrays of borrowed string pointers.
*>
struct CompileOptions
{
    int optimizationLevel; // 0 off, 1 baseline, 2 aggressive
    int debugLevel;        // 0 off, 1 lines and names, 2 full
    int typeInfoLevel;     // 0 native modules, 1 all modules
    int coverageLevel;     // 0 off, 1 statements, 2 statements and expressions
    ZString vectorLib;
    ZString vectorCtor;
    ZString vectorType;
    int vectorPrecision;   // 0 float, 1 double
    ZString* mutableGlobals;
    ZString* userdataTypes;
    ZString* librariesWithKnownMembers;
    LibraryMemberTypeCallback libraryMemberTypeCb;
    LibraryMemberConstantCallback libraryMemberConstantCb;
    ZString* disabledBuiltins;
}

<*
 Compile size source bytes. The result contains bytecode or an encoded compilation error for luau_load.
 On success, outsize receives the byte count. Release the returned allocation with the C runtime's free.
 A null result indicates allocation failure.
 @require outsize != null : "Pass writable storage for the bytecode length."
*>
extern fn char* luau_compile(char* source, usz size, CompileOptions* options, usz* outsize) @cname("luau_compile");

extern fn void luau_set_compile_constant_nil(CompileConstant* constant) @cname("luau_set_compile_constant_nil");
extern fn void luau_set_compile_constant_boolean(CompileConstant* constant, int b)
    @cname("luau_set_compile_constant_boolean");
extern fn void luau_set_compile_constant_number(CompileConstant* constant, double n)
    @cname("luau_set_compile_constant_number");

<* The fourth component can influence constant folding even in a three-component VM. *>
extern fn void luau_set_compile_constant_vector(CompileConstant* constant, float x, float y, float z, float w)
    @cname("luau_set_compile_constant_vector");

extern fn void luau_set_compile_constant_vectord(CompileConstant* constant, double x, double y, double z, double w)
    @cname("luau_set_compile_constant_vectord");

<* Keep the len bytes at s alive until the enclosing luau_compile call returns. *>
extern fn void luau_set_compile_constant_string(CompileConstant* constant, char* s, usz len)
    @cname("luau_set_compile_constant_string");
