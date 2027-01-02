module glint::modules::script::quickjs;
import glint::core, glint::ecs, quickjs::raw;
import std::core::mem;

struct Vm
{
    Allocator* allocator;
    raw::Runtime* runtime;
    Context* ctx;
    Native native;
    Value behaviors;
    int last_ref;
    ZString message;
    ZString exception;
}

<* The allocator and bridge host must outlive the VM, including its finalizers. *>
fn Vm* create(Allocator* allocator, void* host)
{
    Vm* vm = core::calloc(allocator, 1, Vm::size);
    if (!vm)
    {
        return null;
    }
    vm.allocator = allocator;
    MallocFunctions functions = { &allocate_zero, &allocate, &deallocate, &resize, null };
    vm.runtime = raw::new_runtime2(&functions, allocator);
    if (vm.runtime)
    {
        vm.ctx = raw::new_context(vm.runtime);
    }
    if (!vm.ctx)
    {
        destroy(vm);
        return null;
    }
    vm.behaviors = raw::new_object_proto(vm.ctx, raw::null_value());
    if (raw::is_exception(vm.behaviors) || !open_bridge(vm, host))
    {
        destroy(vm);
        return null;
    }
    return vm;
}

fn void destroy(Vm* vm)
{
    if (!vm)
    {
        return;
    }
    if (vm.ctx)
    {
        raw::free_cstring(vm.ctx, vm.exception);
        raw::free_value(vm.ctx, vm.behaviors);
        raw::free_value(vm.ctx, vm.native.fields);
        raw::free_value(vm.ctx, vm.native.imports);
        raw::set_context_opaque(vm.ctx, null);
        raw::free_context(vm.ctx);
    }
    if (vm.runtime)
    {
        raw::free_runtime(vm.runtime);
    }
    core::free(vm.allocator, vm);
}

fn bool install(Vm* vm)
{
    return publish(vm) || capture(vm);
}

fn bool run(Vm* vm, String source, ZString path)
{
    Value result = evaluate(vm, source, path, raw::EVAL_GLOBAL);
    defer raw::free_value(vm.ctx, result);
    return !raw::is_exception(result) || capture(vm);
}

<*
 Evaluate a fresh ES module and index its default export until release.
 QuickJS also keeps evaluated modules in the context's own module cache.
 @require vm != null
*>
fn int load(Vm* vm, String source, ZString path)
{
    Context* ctx = vm.ctx;
    Value compiled = evaluate(vm, source, path, raw::EVAL_MODULE | raw::EVAL_COMPILE_ONLY);
    if (raw::is_exception(compiled))
    {
        capture(vm);
        return 0;
    }

    // The context keeps the module alive after JS_EvalFunction consumes it.
    ModuleDef* mod = raw::pointer(compiled);
    Value promise = raw::eval_function(ctx, compiled);
    defer raw::free_value(ctx, promise);
    if (!completed(vm, promise))
    {
        return 0;
    }
    Value exports = raw::get_module_namespace(ctx, mod);
    if (raw::is_exception(exports))
    {
        capture(vm);
        return 0;
    }
    defer raw::free_value(ctx, exports);
    Value behavior = raw::get_property_str(ctx, exports, "default");
    if (raw::is_exception(behavior))
    {
        capture(vm);
        return 0;
    }
    if (raw::tag(behavior) != raw::TAG_OBJECT || raw::is_function(ctx, behavior))
    {
        raw::free_value(ctx, behavior);
        vm.message = "behavior must export a default object";
        return 0;
    }
    if (vm.last_ref == int::max)
    {
        raw::free_value(ctx, behavior);
        vm.message = "too many JavaScript behaviors";
        return 0;
    }
    vm.last_ref += 1;
    if (raw::set_property_uint32(ctx, vm.behaviors, (uint)vm.last_ref, behavior) < 0)
    {
        capture(vm);
        return 0;
    }
    return vm.last_ref;
}

fn bool call(Vm* vm, int ref, ZString callback, Entity entity)
{
    Context* ctx = vm.ctx;
    Value behavior = raw::get_property_uint32(ctx, vm.behaviors, (uint)ref);
    defer raw::free_value(ctx, behavior);
    if (raw::is_exception(behavior))
    {
        return capture(vm);
    }
    if (raw::is_nullish(behavior))
    {
        vm.message = "invalid JavaScript behavior reference";
        return false;
    }
    Value func = raw::get_property_str(ctx, behavior, callback);
    defer raw::free_value(ctx, func);
    if (raw::is_exception(func))
    {
        return capture(vm);
    }
    if (raw::is_nullish(func))
    {
        return true;
    }
    if (!raw::is_function(ctx, func))
    {
        vm.message = "behavior callback must be a function";
        return false;
    }
    Value argument = wrap_entity(vm, entity);
    if (raw::is_exception(argument))
    {
        return capture(vm);
    }
    defer raw::free_value(ctx, argument);
    Value result = raw::call(ctx, func, behavior, 1, &argument);
    defer raw::free_value(ctx, result);
    return completed(vm, result);
}

fn void release(Vm* vm, int ref)
{
    uint atom = raw::new_atom_uint32(vm.ctx, (uint)ref);
    if (!atom || raw::delete_property(vm.ctx, vm.behaviors, atom, 0) < 0)
    {
        capture(vm);
    }
    raw::free_atom(vm.ctx, atom);
}

fn void forget(Vm* vm, Id id)
{
    if (!forget_entity(vm, id))
    {
        capture(vm);
    }
}

fn ZString error(Vm* vm) => vm.message;

fn Value evaluate(Vm* vm, String source, ZString path, int flags) @local
{
    // QuickJS reads a trailing NUL even when given an explicit length.
    char* buffer = core::alloc(vm.allocator, source.len + 1);
    if (!buffer)
    {
        vm.message = "cannot allocate JavaScript source";
        return raw::exception_value();
    }
    defer core::free(vm.allocator, buffer);
    if (source.len > 0)
    {
        mem::copy(buffer, source.ptr, source.len);
    }
    buffer[source.len] = 0;
    return raw::eval(vm.ctx, (ZString)buffer, source.len, path, flags);
}

fn bool completed(Vm* vm, Value result) @local
{
    if (raw::is_exception(result))
    {
        return capture(vm);
    }
    switch (raw::promise_state(vm.ctx, result))
    {
        case raw::PROMISE_REJECTED:
            raw::throw_value(vm.ctx, raw::promise_result(vm.ctx, result));
            return capture(vm);
        case raw::PROMISE_PENDING:
            vm.message = "JavaScript behaviors must complete synchronously";
            return false;
        default:
            return true;
    }
}

fn bool capture(Vm* vm) @local
{
    if (!raw::has_exception(vm.ctx))
    {
        return false;
    }
    Value exception = raw::get_exception(vm.ctx);
    defer raw::free_value(vm.ctx, exception);
    raw::free_cstring(vm.ctx, vm.exception);
    vm.exception = raw::to_cstring_len2(vm.ctx, null, exception, false);
    vm.message = vm.exception ? vm.exception : "JavaScript exception";
    if (!vm.exception && raw::has_exception(vm.ctx))
    {
        raw::free_value(vm.ctx, raw::get_exception(vm.ctx));
    }
    return false;
}

fn void* allocate_zero(void* allocator, usz count, usz size) @local => core::calloc(allocator, count, size);

fn void* allocate(void* allocator, usz size) @local => core::alloc(allocator, size);

fn void deallocate(void* allocator, void* ptr) @local => core::free(allocator, ptr);

fn void* resize(void* allocator, void* ptr, usz size) @local => core::realloc(allocator, ptr, size);
