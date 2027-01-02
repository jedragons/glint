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

const int PROP_C_W_E = 7;
const int PROP_THROW = 1 << 14;

const int TAG_FIRST = -9;
const int TAG_SYMBOL = -8;
const int TAG_STRING = -7;
const int TAG_STRING_ROPE = -6;
const int TAG_MODULE = -3;
const int TAG_OBJECT = -1;
const int TAG_INT = 0;
const int TAG_BOOL = 1;
const int TAG_NULL = 2;
const int TAG_UNDEFINED = 3;
const int TAG_EXCEPTION = 6;
const int TAG_FLOAT64 = 8;

// The default build uses NaN boxing on 32-bit targets. The 64-bit C
// payload union has integer ABI classification even for floating-point data.
alias Value @feat(ARCH_32_BIT) = ulong;

fn int tag(Value v) @feat(ARCH_32_BIT) @inline => (int)(v >> 32);

// NaN-boxed doubles occupy every tag outside the reserved range.
fn int normalized_tag(Value v) @feat(ARCH_32_BIT) @inline
{
    int kind = tag(v);
    return kind < TAG_FIRST || kind >= TAG_FLOAT64 ? TAG_FLOAT64 : kind;
}

fn void* pointer(Value v) @feat(ARCH_32_BIT) @inline => (void*)(usz)v;

fn Value make_value(int kind, int data) @feat(ARCH_32_BIT) @inline => ((ulong)(uint)kind << 32) | (uint)data;

struct Value @feat(ARCH_64_BIT)
{
    ulong payload;
    long kind;
}

fn int tag(Value v) @feat(ARCH_64_BIT) @inline => (int)v.kind;

fn int normalized_tag(Value v) @feat(ARCH_64_BIT) @inline => tag(v);

fn void* pointer(Value v) @feat(ARCH_64_BIT) @inline => (void*)(usz)v.payload;

fn Value make_value(int kind, int data) @feat(ARCH_64_BIT) @inline => { (uint)data, kind };

fn bool is_exception(Value v) @inline => tag(v) == TAG_EXCEPTION;

fn bool is_nullish(Value v) @inline => tag(v) == TAG_NULL || tag(v) == TAG_UNDEFINED;

fn Value undefined_value() @inline => make_value(TAG_UNDEFINED, 0);

fn Value exception_value() @inline => make_value(TAG_EXCEPTION, 0);

fn Value null_value() @inline => make_value(TAG_NULL, 0);

fn Value new_int(int number) @inline => make_value(TAG_INT, number);

fn Value new_bool(bool value) @inline => make_value(TAG_BOOL, (int)value);

alias CFunctionData = fn Value(Context* ctx, Value receiver, int argc, Value* argv, int magic, Value* data);
alias ModuleNormalize = fn ZString(Context* ctx, ZString base, ZString name, void* opaque);
alias ModuleLoader = fn ModuleDef*(Context* ctx, ZString name, void* opaque);
alias ModuleInit = fn int(Context* ctx, ModuleDef* mod);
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

alias GetOwnProperty = fn int(Context*, void*, Value, uint);
alias GetOwnPropertyNames = fn int(Context*, void**, uint*, Value);
alias DeleteProperty = fn int(Context*, Value, uint);
alias DefineOwnProperty = fn int(Context*, Value, uint, Value, Value, Value, int);
alias HasProperty = fn int(Context*, Value, uint);
alias GetProperty = fn Value(Context*, Value, uint, Value);
alias SetProperty = fn int(Context*, Value, uint, Value, Value, int);

struct ClassExoticMethods
{
    GetOwnProperty get_own_property;
    GetOwnPropertyNames get_own_property_names;
    DeleteProperty delete_property;
    DefineOwnProperty define_own_property;
    HasProperty has_property;
    GetProperty get_property;
    SetProperty set_property;
}

alias ClassFinalizer = fn void(Runtime*, Value);
alias MarkFunc = fn void(Runtime*, void*);
alias ClassGCMark = fn void(Runtime*, Value, MarkFunc);
alias ClassCall = fn Value(Context*, Value, Value, int, Value*, int);

struct ClassDef
{
    ZString class_name;
    ClassFinalizer finalizer;
    ClassGCMark gc_mark;
    ClassCall call;
    ClassExoticMethods* exotic;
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

extern fn void* js_calloc(Context* ctx, usz count, usz size) @cname("js_calloc");

extern fn void* js_malloc(Context* ctx, usz size) @cname("js_malloc");

extern fn ZString js_strdup(Context* ctx, ZString text) @cname("js_strdup");

extern fn void js_free(Context* ctx, void* ptr) @cname("js_free");

extern fn uint new_class_id(Runtime* rt, uint* class_id) @cname("JS_NewClassID");

extern fn uint get_class_id(Value obj) @cname("JS_GetClassID");

<* The runtime retains the exotic methods table until teardown. *>
extern fn int new_class(Runtime* rt, uint class_id, ClassDef* def) @cname("JS_NewClass");

extern fn int set_opaque(Value obj, void* opaque) @cname("JS_SetOpaque");

extern fn void* get_opaque(Value obj, uint class_id) @cname("JS_GetOpaque");

<* The source must have a NUL byte at source[length]. *>
extern fn Value eval(Context* ctx, ZString source, usz length, ZString file, int flags) @cname("JS_Eval");

extern fn Value eval_function(Context* ctx, Value compiled) @cname("JS_EvalFunction");

extern fn Value get_module_namespace(Context* ctx, ModuleDef* mod) @cname("JS_GetModuleNamespace");

extern fn void set_module_loader_func(Runtime* rt, ModuleNormalize normalize, ModuleLoader load, void* opaque)
    @cname("JS_SetModuleLoaderFunc");

extern fn ModuleDef* new_c_module(Context* ctx, ZString name, ModuleInit init) @cname("JS_NewCModule");

extern fn int add_module_export(Context* ctx, ModuleDef* mod, ZString name) @cname("JS_AddModuleExport");

extern fn int set_module_export(Context* ctx, ModuleDef* mod, ZString name, Value val) @cname("JS_SetModuleExport");

extern fn int set_module_private_value(Context* ctx, ModuleDef* mod, Value val) @cname("JS_SetModulePrivateValue");

extern fn Value get_module_private_value(Context* ctx, ModuleDef* mod) @cname("JS_GetModulePrivateValue");

extern fn int promise_state(Context* ctx, Value promise) @cname("JS_PromiseState");

extern fn Value promise_result(Context* ctx, Value promise) @cname("JS_PromiseResult");

extern fn Value call(Context* ctx, Value func, Value receiver, int argc, Value* argv) @cname("JS_Call");

extern fn bool is_function(Context* ctx, Value val) @cname("JS_IsFunction");

extern fn Value new_c_function_data(Context* ctx, CFunctionData func, int length, int magic, int count, Value* data)
    @cname("JS_NewCFunctionData");

extern fn Value new_c_function_data2(Context* ctx, CFunctionData func, ZString name, int length, int magic,
    int count, Value* data) @cname("JS_NewCFunctionData2");

extern fn bool has_exception(Context* ctx) @cname("JS_HasException");

extern fn Value get_exception(Context* ctx) @cname("JS_GetException");

extern fn Value throw_value(Context* ctx, Value exception) @cname("JS_Throw");

extern fn Value throw_type_error(Context* ctx, ZString format, ...) @cname("JS_ThrowTypeError");

extern fn Value throw_out_of_memory(Context* ctx) @cname("JS_ThrowOutOfMemory");

extern fn Value dup_value(Context* ctx, Value val) @cname("JS_DupValue");

extern fn void free_value(Context* ctx, Value val) @cname("JS_FreeValue");

extern fn Value new_number(Context* ctx, double number) @cname("JS_NewNumber");

extern fn int to_bool(Context* ctx, Value val) @cname("JS_ToBool");

extern fn int to_float64(Context* ctx, double* out, Value val) @cname("JS_ToFloat64");

extern fn int to_int32(Context* ctx, int* out, Value val) @cname("JS_ToInt32");

extern fn Value new_string_len(Context* ctx, ZString str, usz length) @cname("JS_NewStringLen");

<* A non-null result must be released with free_cstring. *>
extern fn ZString to_cstring_len2(Context* ctx, usz* length, Value val, bool cesu8) @cname("JS_ToCStringLen2");

extern fn void free_cstring(Context* ctx, ZString str) @cname("JS_FreeCString");

extern fn Value get_global_object(Context* ctx) @cname("JS_GetGlobalObject");

extern fn Value new_object(Context* ctx) @cname("JS_NewObject");

extern fn Value new_object_proto(Context* ctx, Value proto) @cname("JS_NewObjectProto");

extern fn Value new_object_proto_class(Context* ctx, Value proto, uint class_id) @cname("JS_NewObjectProtoClass");

extern fn int define_property_value_str(Context* ctx, Value obj, ZString key, Value val, int flags)
    @cname("JS_DefinePropertyValueStr");

extern fn Value get_property(Context* ctx, Value obj, uint atom) @cname("JS_GetProperty");

extern fn int set_property(Context* ctx, Value obj, uint atom, Value val) @cname("JS_SetProperty");

extern fn Value get_property_str(Context* ctx, Value obj, ZString key) @cname("JS_GetPropertyStr");

extern fn int set_property_str(Context* ctx, Value obj, ZString key, Value val) @cname("JS_SetPropertyStr");

extern fn Value get_property_uint32(Context* ctx, Value obj, uint index) @cname("JS_GetPropertyUint32");

extern fn int set_property_uint32(Context* ctx, Value obj, uint index, Value val) @cname("JS_SetPropertyUint32");

extern fn uint new_atom_uint32(Context* ctx, uint index) @cname("JS_NewAtomUInt32");

extern fn uint new_atom_len(Context* ctx, ZString key, usz length) @cname("JS_NewAtomLen");

extern fn Value atom_to_value(Context* ctx, uint atom) @cname("JS_AtomToValue");

extern fn void free_atom(Context* ctx, uint atom) @cname("JS_FreeAtom");

extern fn int delete_property(Context* ctx, Value obj, uint atom, int flags) @cname("JS_DeleteProperty");
