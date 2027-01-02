module glint::modules::script::quickjs;
import glint::ecs, glint::modules::script::bridge, quickjs::raw, libc;
import std::core::mem, std::io;

alias JsValue @local = raw::Value;
const String SCRIPT_KEY @local = "glint-ref:";

struct Native @private
{
    Host* host;
    uint class_id;
    JsValue fields;
    JsValue imports;
}

fn bool open_bridge(Vm* vm, Host* host) @private
{
    static ClassExoticMethods methods = { .get_property = &get_member, .set_property = &set_member };
    ClassDef def = { .class_name = "Glint", .finalizer = &finalize, .exotic = &methods };
    raw::new_class_id(vm.runtime, &vm.native.class_id);
    if (raw::new_class(vm.runtime, vm.native.class_id, &def) < 0)
    {
        return false;
    }

    vm.native.fields = raw::new_object_proto(vm.ctx, raw::null_value());
    if (raw::is_exception(vm.native.fields))
    {
        return false;
    }
    vm.native.host = host;
    raw::set_context_opaque(vm.ctx, &vm.native);
    raw::set_module_loader_func(vm.runtime, &normalize_module, &load_module, vm);
    return true;
}

fn bool publish(Vm* vm) @private
{
    raw::free_value(vm.ctx, vm.native.imports);
    vm.native.imports = raw::new_object_proto(vm.ctx, raw::null_value());
    if (raw::is_exception(vm.native.imports))
    {
        return false;
    }

    ZString[] names = { "log_trace", "log_debug", "log_info", "log_warn", "log_error", "log_fatal" };
    foreach (name : names)
    {
        JsValue func = bind(vm.ctx, raw::undefined_value(), name, true);
        if (!define_global(vm.ctx, name, func))
        {
            return false;
        }
    }
    if (bridge::publish(vm.native.host, vm.ctx, &publish_handle))
    {
        return true;
    }
    if (!raw::has_exception(vm.ctx))
    {
        bridge_error(vm.ctx);
    }
    return false;
}

fn JsValue wrap_entity(Vm* vm, Entity entity) @private => wrap(vm.ctx, bridge::entity(vm.native.host, entity));

fn bool forget_entity(Vm* vm, Id id) @private
{
    uint atom = entity_key(vm.ctx, id);
    if (atom == 0)
    {
        return false;
    }
    defer raw::free_atom(vm.ctx, atom);
    return raw::delete_property(vm.ctx, vm.native.fields, atom, 0) > 0;
}

fn bool publish_handle(void* ctx, ZString name, Handle* handle) @local
{
    JsValue value = wrap(ctx, handle);
    if (raw::is_exception(value))
    {
        return false;
    }
    if (raw::set_property_str(ctx, native_state(ctx).imports, name, raw::dup_value(ctx, value)) < 0)
    {
        raw::free_value(ctx, value);
        return false;
    }
    return define_global(ctx, name, value);
}

// Normalization runs before QuickJS checks its cache. Resolve every game edge
// here, then use a key distinct from the VFS filename of any old generation.
fn ZString normalize_module(Context* ctx, ZString base, ZString path, void* opaque) @local
{
    String specifier = path.str_view();
    if (specifier.len >= 7 && specifier[:7].compare_to_ignore_case("@glint/") == 0)
    {
        return raw::js_strdup(ctx, path);
    }

    Host* host = native_state(ctx).host;
    if (!host || !host.import_script)
    {
        raw::throw_type_error(ctx, "cannot resolve script module '%s'", path);
        return null;
    }
    int ref = host.import_script(host.loader, base.str_view(), specifier);
    if (ref <= 0)
    {
        bridge_error(ctx);
        return null;
    }
    char[SCRIPT_KEY.len + 11] key;
    libc::snprintf(&key[0], key.len, "%s%d", SCRIPT_KEY.ptr, ref);
    return raw::js_strdup(ctx, (ZString)&key[0]);
}

fn ModuleDef* load_module(Context* ctx, ZString path, void* opaque) @local
{
    if (path.str_view().starts_with(SCRIPT_KEY))
    {
        Vm* vm = opaque;
        JsValue compiled = raw::get_property_str(ctx, vm.modules, (ZString)(path + SCRIPT_KEY.len));
        defer raw::free_value(ctx, compiled);
        if (raw::tag(compiled) == raw::TAG_MODULE)
        {
            return raw::pointer(compiled);
        }
        if (!raw::is_exception(compiled))
        {
            raw::throw_type_error(ctx, "invalid JavaScript module reference");
        }
        return null;
    }

    // QuickJS links native export names before it asks for their values.
    Host* host = native_state(ctx).host;
    ZString name = host ? host.import_name(path.str_view(), true) : null;
    if (!name)
    {
        raw::throw_type_error(ctx, "cannot resolve native module '%s'", path);
        return null;
    }
    ModuleDef* mod = raw::new_c_module(ctx, path, &init_native);
    if (!mod || raw::add_module_export(ctx, mod, "default") < 0 ||
        (name != "default" && raw::add_module_export(ctx, mod, name) < 0))
    {
        return null;
    }
    JsValue key = raw::new_string_len(ctx, name, (usz)name.len());
    if (raw::is_exception(key) || raw::set_module_private_value(ctx, mod, key) < 0)
    {
        return null;
    }
    return mod;
}

fn int init_native(Context* ctx, ModuleDef* mod) @local
{
    JsValue key = raw::get_module_private_value(ctx, mod);
    defer raw::free_value(ctx, key);
    ZString name = raw::to_cstring_len2(ctx, null, key, false);
    if (!name)
    {
        return -1;
    }
    defer raw::free_cstring(ctx, name);
    JsValue value = raw::get_property_str(ctx, native_state(ctx).imports, name);
    if (raw::is_exception(value))
    {
        return -1;
    }
    if (name != "default" && raw::set_module_export(ctx, mod, name, raw::dup_value(ctx, value)) < 0)
    {
        raw::free_value(ctx, value);
        return -1;
    }
    return raw::set_module_export(ctx, mod, "default", value);
}

fn bool define_global(Context* ctx, ZString name, JsValue value) @local
{
    if (raw::is_exception(value))
    {
        return false;
    }
    JsValue global = raw::get_global_object(ctx);
    defer raw::free_value(ctx, global);
    return raw::define_property_value_str(ctx, global, name, value, raw::PROP_C_W_E | raw::PROP_THROW) > 0;
}

// Takes ownership even when QuickJS cannot allocate the wrapper.
fn JsValue wrap(Context* ctx, Handle* handle) @local
{
    if (handle == null)
    {
        return bridge_error(ctx);
    }
    JsValue obj = raw::new_object_proto_class(ctx, raw::null_value(), native_state(ctx).class_id);
    if (raw::is_exception(obj))
    {
        bridge::release(handle);
        return obj;
    }
    if (raw::set_opaque(obj, handle) < 0)
    {
        bridge::release(handle);
        raw::free_value(ctx, obj);
        return raw::throw_type_error(ctx, "cannot attach Glint handle");
    }
    return obj;
}

fn void finalize(raw::Runtime* rt, JsValue obj) @local
{
    // Finalizers can run after the context has been freed.
    bridge::release(raw::get_opaque(obj, raw::get_class_id(obj)));
}

fn JsValue get_member(Context* ctx, JsValue obj, uint atom, JsValue receiver) @local
{
    ZString key = member_name(ctx, atom);
    if (key == null)
    {
        return raw::has_exception(ctx) ? raw::exception_value() : raw::undefined_value();
    }
    defer raw::free_cstring(ctx, key);

    Native* state = native_state(ctx);
    Handle* handle = raw::get_opaque(obj, state.class_id);
    bridge::Value out;
    defer bridge::dispose(state.host, &out);
    if (!bridge::get(handle, key, &out))
    {
        return bridge_error(ctx);
    }
    switch (out.kind)
    {
        case STATIC:
        case METHOD:
            return bind(ctx, obj, key);
        case DYNAMIC:
            JsValue fields = entity_fields(ctx, handle, false);
            if (raw::tag(fields) != raw::TAG_OBJECT)
            {
                return fields;
            }
            defer raw::free_value(ctx, fields);
            return raw::get_property(ctx, fields, atom);
        default:
            return output(ctx, &out);
    }
}

fn int set_member(Context* ctx, JsValue obj, uint atom, JsValue value, JsValue receiver, int flags) @local
{
    ZString key = member_name(ctx, atom);
    if (key == null)
    {
        if (!raw::has_exception(ctx))
        {
            raw::throw_type_error(ctx, "cannot assign symbol properties on Glint handles");
        }
        return -1;
    }
    defer raw::free_cstring(ctx, key);

    bridge::Value arg;
    if (!input(ctx, value, &arg))
    {
        return -1;
    }
    defer raw::free_cstring(ctx, arg.text);
    Handle* handle = raw::get_opaque(obj, native_state(ctx).class_id);
    bool dynamic;
    if (!bridge::set(handle, key, &arg, &dynamic))
    {
        bridge_error(ctx);
        return -1;
    }
    if (!dynamic)
    {
        return 1;
    }
    JsValue fields = entity_fields(ctx, handle, true);
    if (raw::is_exception(fields))
    {
        return -1;
    }
    defer raw::free_value(ctx, fields);
    return raw::set_property(ctx, fields, atom, raw::dup_value(ctx, value));
}

fn ZString member_name(Context* ctx, uint atom) @local
{
    JsValue name = raw::atom_to_value(ctx, atom);
    defer raw::free_value(ctx, name);
    if (raw::is_exception(name) || raw::tag(name) == raw::TAG_SYMBOL)
    {
        return null;
    }
    usz length;
    ZString key = raw::to_cstring_len2(ctx, &length, name, false);
    if (key != null && (usz)key.len() != length)
    {
        raw::free_cstring(ctx, key);
        raw::throw_type_error(ctx, "Glint property names cannot contain NUL");
        return null;
    }
    return key;
}

fn JsValue entity_fields(Context* ctx, Handle* handle, bool create) @local
{
    uint atom = entity_key(ctx, bridge::id(handle));
    if (atom == 0)
    {
        return raw::exception_value();
    }
    defer raw::free_atom(ctx, atom);
    JsValue table = native_state(ctx).fields;
    JsValue fields = raw::get_property(ctx, table, atom);
    if (!create || raw::tag(fields) != raw::TAG_UNDEFINED)
    {
        return fields;
    }

    fields = raw::new_object_proto(ctx, raw::null_value());
    if (!raw::is_exception(fields) && raw::set_property(ctx, table, atom, raw::dup_value(ctx, fields)) < 0)
    {
        raw::free_value(ctx, fields);
        return raw::exception_value();
    }
    return fields;
}

fn uint entity_key(Context* ctx, Id id) @local
{
    // Decimal keys preserve the generation bits beyond JS Number precision.
    char[20] buffer;
    char[] key = io::bprintf(&buffer, "%d", (ulong)id)!!;
    return raw::new_atom_len(ctx, (ZString)key.ptr, key.len);
}

fn JsValue bind(Context* ctx, JsValue obj, ZString key, bool logging = false) @local
{
    // QuickJS retains both the receiver and name for detached calls.
    JsValue name = raw::new_string_len(ctx, key, (usz)key.len());
    if (raw::is_exception(name))
    {
        return name;
    }
    defer raw::free_value(ctx, name);
    JsValue[2] data = { obj, name };
    return raw::new_c_function_data2(ctx, &invoke, key, 0, (int)logging, data.len, &data[0]);
}

fn JsValue invoke(Context* ctx, JsValue receiver, int argc, JsValue* argv, int logging, JsValue* data) @local
{
    ZString key = raw::to_cstring_len2(ctx, null, data[1], false);
    if (key == null)
    {
        return raw::exception_value();
    }
    defer raw::free_cstring(ctx, key);

    bridge::Value[] args;
    if (argc > 0)
    {
        bridge::Value* storage = raw::js_calloc(ctx, (usz)argc, bridge::Value::size);
        if (storage == null)
        {
            return raw::exception_value();
        }
        args = storage[:argc];
    }
    defer
    {
        foreach (arg : args)
        {
            raw::free_cstring(ctx, arg.text);
        }
        raw::js_free(ctx, args.ptr);
    }

    foreach (i, &arg : args)
    {
        if (logging != 0)
        {
            if (!log_part(ctx, argv[i], arg))
            {
                return raw::exception_value();
            }
            continue;
        }
        if (!input(ctx, argv[i], arg))
        {
            return raw::exception_value();
        }
        if (arg.kind == DYNAMIC)
        {
            return raw::throw_type_error(ctx, "unsupported argument %d to %s", (int)i + 1, key);
        }
    }
    if (logging != 0)
    {
        return log_message(ctx, key, args);
    }
    Handle* handle = raw::get_opaque(data[0], native_state(ctx).class_id);
    return dispatch(ctx, handle, key, args);
}

fn JsValue dispatch(Context* ctx, Handle* handle, ZString key, bridge::Value[] args) @local
{
    Host* host = native_state(ctx).host;
    bridge::Value out;
    defer bridge::dispose(host, &out);
    if (!bridge::call(host, handle, key, args.ptr, args.len, &out))
    {
        return bridge_error(ctx);
    }
    return output(ctx, &out);
}

fn bool log_part(Context* ctx, JsValue value, bridge::Value* part) @local
{
    if (raw::get_opaque(value, native_state(ctx).class_id) != null)
    {
        const String LABEL = "[object Glint]";
        JsValue label = raw::new_string_len(ctx, (ZString)LABEL.ptr, LABEL.len);
        if (raw::is_exception(label))
        {
            return false;
        }
        defer raw::free_value(ctx, label);
        return input(ctx, label, part);
    }
    part.text = raw::to_cstring_len2(ctx, &part.length, value, false);
    return part.text != null;
}

fn JsValue log_message(Context* ctx, ZString key, bridge::Value[] parts) @local
{
    // One byte per separator and a trailing NUL.
    usz size = parts.len > 0 ? parts.len : 1;
    foreach (part : parts)
    {
        if (part.length > (usz)sz::max - size)
        {
            return raw::throw_out_of_memory(ctx);
        }
        size += part.length;
    }
    char* message = raw::js_malloc(ctx, size);
    if (message == null)
    {
        return raw::exception_value();
    }
    defer raw::js_free(ctx, message);
    usz length;
    foreach (i, part : parts)
    {
        if (i > 0)
        {
            message[length] = ' ';
            length += 1;
        }
        mem::copy(message + length, part.text, (sz)part.length);
        length += part.length;
    }
    message[length] = 0;
    bridge::Value[] args = { { .kind = STRING, .text = (ZString)message, .length = length } };
    return dispatch(ctx, null, key, args);
}

fn bool input(Context* ctx, JsValue value, bridge::Value* arg) @local
{
    switch (raw::normalized_tag(value))
    {
        case raw::TAG_NULL:
        case raw::TAG_UNDEFINED:
            arg.kind = NIL;
        case raw::TAG_BOOL:
            arg.kind = BOOL;
            arg.number = (double)raw::to_bool(ctx, value);
        case raw::TAG_INT:
        case raw::TAG_FLOAT64:
            arg.kind = NUMBER;
            return raw::to_float64(ctx, &arg.number, value) == 0;
        case raw::TAG_STRING:
        case raw::TAG_STRING_ROPE:
            arg.kind = STRING;
            arg.text = raw::to_cstring_len2(ctx, &arg.length, value, false);
            return arg.text != null;
        default:
            arg.handle = raw::get_opaque(value, native_state(ctx).class_id);
            arg.kind = arg.handle != null ? bridge::Tag.OBJECT : bridge::Tag.DYNAMIC;
    }
    return true;
}

fn JsValue output(Context* ctx, bridge::Value* value) @local
{
    switch (value.kind)
    {
        case VOID:
            return raw::undefined_value();
        case NIL:
            return raw::null_value();
        case BOOL:
            return raw::new_bool(value.number != 0);
        case NUMBER:
            return raw::new_number(ctx, value.number);
        case STRING:
            return raw::new_string_len(ctx, value.text, value.length);
        case OBJECT:
            Handle* handle = value.handle;
            value.handle = null;
            return wrap(ctx, handle);
        default:
            return raw::throw_type_error(ctx, "invalid Glint result");
    }
}

fn Native* native_state(Context* ctx) @local => raw::get_context_opaque(ctx);

fn JsValue bridge_error(Context* ctx) @local
{
    return raw::throw_type_error(ctx, "%s", bridge::error(native_state(ctx).host));
}
