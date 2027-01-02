module glint::modules::script::quickjs;
import glint::core, glint::ecs, quickjs::raw;
import std::core::mem;

struct Vm
{
    Allocator* allocator;
    raw::Runtime* runtime;
    Context* ctx;
    Native native;
    Value modules;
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
    vm.modules = raw::new_object_proto(vm.ctx, raw::null_value());
    if (raw::is_exception(vm.modules) || !open_bridge(vm, host))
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
        raw::free_value(vm.ctx, vm.modules);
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

fn int load(Vm* vm, String source, ZString path)
{
    bool callable;
    return load_export(vm, source, path, true, &callable);
}

<*
 The caller owns a reference to the full ES module, including live bindings.
 Only modules exporting a default object can also serve as behaviors.
 @require vm != null && callable != null
*>
fn int load_export(Vm* vm, String source, ZString path, bool behavior, bool* callable)
{
    *callable = false;
    Context* ctx = vm.ctx;
    Value compiled = evaluate(vm, source, path, raw::EVAL_MODULE | raw::EVAL_COMPILE_ONLY);
    if (raw::is_exception(compiled))
    {
        capture(vm);
        return 0;
    }

    defer raw::free_value(ctx, compiled);
    // Finish dependencies synchronously before publishing their references.
    // QuickJS skips their evaluation when linking the importing module.
    Value promise = raw::eval_function(ctx, raw::dup_value(ctx, compiled));
    defer raw::free_value(ctx, promise);
    if (!completed(vm, promise))
    {
        return 0;
    }
    Value exported = default_export(ctx, compiled);
    defer raw::free_value(ctx, exported);
    if (raw::is_exception(exported))
    {
        capture(vm);
        return 0;
    }
    bool object = raw::tag(exported) == raw::TAG_OBJECT && !raw::is_function(ctx, exported);
    if (behavior && !object)
    {
        vm.message = "behavior must export a default object";
        return 0;
    }
    if (vm.last_ref == int::max)
    {
        vm.message = "too many JavaScript modules";
        return 0;
    }
    vm.last_ref += 1;
    if (raw::set_property_uint32(ctx, vm.modules, (uint)vm.last_ref, raw::dup_value(ctx, compiled)) < 0)
    {
        capture(vm);
        return 0;
    }
    *callable = object;
    return vm.last_ref;
}

fn bool call(Vm* vm, int ref, ZString callback, Entity entity)
{
    Context* ctx = vm.ctx;
    Value compiled = raw::get_property_uint32(ctx, vm.modules, (uint)ref);
    defer raw::free_value(ctx, compiled);
    if (raw::is_exception(compiled))
    {
        return capture(vm);
    }
    if (raw::tag(compiled) != raw::TAG_MODULE)
    {
        vm.message = "invalid JavaScript behavior reference";
        return false;
    }
    Value behavior = default_export(ctx, compiled);
    defer raw::free_value(ctx, behavior);
    if (raw::is_exception(behavior))
    {
        return capture(vm);
    }
    if (raw::tag(behavior) != raw::TAG_OBJECT || raw::is_function(ctx, behavior))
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
    if (!atom || raw::delete_property(vm.ctx, vm.modules, atom, 0) < 0)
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

fn Value default_export(Context* ctx, Value compiled) @local
{
    Value exports = raw::get_module_namespace(ctx, raw::pointer(compiled));
    if (raw::is_exception(exports))
    {
        return exports;
    }
    defer raw::free_value(ctx, exports);
    return raw::get_property_str(ctx, exports, "default");
}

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
