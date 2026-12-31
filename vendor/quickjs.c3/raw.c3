<*
 QuickJS-NG v0.19.0 embedding API. See ../quickjs/quickjs.h and ../quickjs/LICENSE.
 Returned values are owned; free them before freeing the context. Property
 setters, eval_function and throw_value consume their value even on failure.
 Callbacks borrow their arguments and return an owned value or an exception.
*>
module quickjs::raw;

typedef Runtime = void;
typedef Context = void;
typedef ModuleDef = void;

const int EVAL_GLOBAL = 0;
const int EVAL_MODULE = 1;
const int EVAL_COMPILE_ONLY = 1 << 5;

const int PROMISE_NONE = -1;
const int PROMISE_PENDING = 0;
const int PROMISE_FULFILLED = 1;
const int PROMISE_REJECTED = 2;

const int TAG_MODULE = -3;
const int TAG_OBJECT = -1;
const int TAG_INT = 0;
const int TAG_BOOL = 1;
const int TAG_NULL = 2;
const int TAG_UNDEFINED = 3;
const int TAG_EXCEPTION = 6;

// The default build uses NaN boxing on 32-bit targets. The 64-bit C
// payload union has integer ABI classification even for floating-point data.
alias Value @feat(ARCH_32_BIT) = ulong;

fn int tag(Value v) @feat(ARCH_32_BIT) @inline => (int)(v >> 32);

fn void* pointer(Value v) @feat(ARCH_32_BIT) @inline => (void*)(usz)v;

fn Value make_value(int kind, int data) @feat(ARCH_32_BIT) @inline => ((ulong)(uint)kind << 32) | (uint)data;

struct Value @feat(ARCH_64_BIT)
{
    ulong payload;
    long kind;
}

fn int tag(Value v) @feat(ARCH_64_BIT) @inline => (int)v.kind;

fn void* pointer(Value v) @feat(ARCH_64_BIT) @inline => (void*)(usz)v.payload;

fn Value make_value(int kind, int data) @feat(ARCH_64_BIT) @inline => { (uint)data, kind };

fn bool is_exception(Value v) @inline => tag(v) == TAG_EXCEPTION;

fn bool is_nullish(Value v) @inline => tag(v) == TAG_NULL || tag(v) == TAG_UNDEFINED;

fn Value undefined_value() @inline => make_value(TAG_UNDEFINED, 0);

fn Value null_value() @inline => make_value(TAG_NULL, 0);

fn Value new_int(int number) @inline => make_value(TAG_INT, number);

fn Value new_bool(bool value) @inline => make_value(TAG_BOOL, (int)value);

alias CFunctionData = fn Value(Context* ctx, Value receiver, int argc, Value* argv, int magic, Value* data);
alias Calloc = fn void*(void*, usz, usz);
alias Malloc = fn void*(void*, usz);
alias Free = fn void(void*, void*);
alias Realloc = fn void*(void*, void*, usz);
alias UsableSize = fn usz(void*);

struct MallocFunctions
{
    Calloc calloc;
    Malloc malloc;
    Free free;
    Realloc realloc;
    UsableSize usable_size;
}

extern fn Runtime* new_runtime() @cname("JS_NewRuntime");

extern fn Runtime* new_runtime2(MallocFunctions* functions, void* opaque) @cname("JS_NewRuntime2");

extern fn void free_runtime(Runtime* rt) @cname("JS_FreeRuntime");

extern fn void run_gc(Runtime* rt) @cname("JS_RunGC");

extern fn Context* new_context(Runtime* rt) @cname("JS_NewContext");

extern fn void free_context(Context* ctx) @cname("JS_FreeContext");

extern fn Runtime* get_runtime(Context* ctx) @cname("JS_GetRuntime");

extern fn void* get_context_opaque(Context* ctx) @cname("JS_GetContextOpaque");

extern fn void set_context_opaque(Context* ctx, void* opaque) @cname("JS_SetContextOpaque");

<* The source must have a NUL byte at source[length]. *>
extern fn Value eval(Context* ctx, ZString source, usz length, ZString file, int flags) @cname("JS_Eval");

extern fn Value eval_function(Context* ctx, Value compiled) @cname("JS_EvalFunction");

extern fn Value get_module_namespace(Context* ctx, ModuleDef* mod) @cname("JS_GetModuleNamespace");

extern fn int promise_state(Context* ctx, Value promise) @cname("JS_PromiseState");

extern fn Value promise_result(Context* ctx, Value promise) @cname("JS_PromiseResult");

extern fn Value call(Context* ctx, Value func, Value receiver, int argc, Value* argv) @cname("JS_Call");

extern fn bool is_function(Context* ctx, Value val) @cname("JS_IsFunction");

extern fn Value new_c_function_data(Context* ctx, CFunctionData func, int length, int magic, int count, Value* data)
    @cname("JS_NewCFunctionData");

extern fn bool has_exception(Context* ctx) @cname("JS_HasException");

extern fn Value get_exception(Context* ctx) @cname("JS_GetException");

extern fn Value throw_value(Context* ctx, Value exception) @cname("JS_Throw");

extern fn Value dup_value(Context* ctx, Value val) @cname("JS_DupValue");

extern fn void free_value(Context* ctx, Value val) @cname("JS_FreeValue");

extern fn Value new_number(Context* ctx, double number) @cname("JS_NewNumber");

extern fn int to_float64(Context* ctx, double* out, Value val) @cname("JS_ToFloat64");

extern fn int to_int32(Context* ctx, int* out, Value val) @cname("JS_ToInt32");

extern fn Value new_string_len(Context* ctx, ZString str, usz length) @cname("JS_NewStringLen");

<* A non-null result must be released with free_cstring. *>
extern fn ZString to_cstring_len2(Context* ctx, usz* length, Value val, bool cesu8) @cname("JS_ToCStringLen2");

extern fn void free_cstring(Context* ctx, ZString str) @cname("JS_FreeCString");

extern fn Value get_global_object(Context* ctx) @cname("JS_GetGlobalObject");

extern fn Value new_object(Context* ctx) @cname("JS_NewObject");

extern fn Value new_object_proto(Context* ctx, Value proto) @cname("JS_NewObjectProto");

extern fn Value get_property_str(Context* ctx, Value obj, ZString key) @cname("JS_GetPropertyStr");

extern fn int set_property_str(Context* ctx, Value obj, ZString key, Value val) @cname("JS_SetPropertyStr");

extern fn Value get_property_uint32(Context* ctx, Value obj, uint index) @cname("JS_GetPropertyUint32");

extern fn int set_property_uint32(Context* ctx, Value obj, uint index, Value val) @cname("JS_SetPropertyUint32");

extern fn uint new_atom_uint32(Context* ctx, uint index) @cname("JS_NewAtomUInt32");

extern fn void free_atom(Context* ctx, uint atom) @cname("JS_FreeAtom");

extern fn int delete_property(Context* ctx, Value obj, uint atom, int flags) @cname("JS_DeleteProperty");
