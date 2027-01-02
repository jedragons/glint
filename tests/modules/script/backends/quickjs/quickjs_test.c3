module glint::tests::quickjs;
import quickjs::raw, glint::tests::javascript;

fn bool bindings(usz value_size, usz functions_size) @export("gtest_quickjs_bindings")
{
    return value_size == Value::size && functions_size == MallocFunctions::size &&
        exercise_bindings() && javascript::test_vm();
}

fn bool exercise_bindings() @local
{
    Runtime* rt = raw::new_runtime();
    if (!rt)
    {
        return false;
    }
    defer raw::free_runtime(rt);
    Context* ctx = raw::new_context(rt);
    if (!ctx)
    {
        return false;
    }
    defer raw::free_context(ctx);

    Value global = raw::get_global_object(ctx);
    defer raw::free_value(ctx, global);
    Value factor = raw::new_int(-2);
    Value func = raw::new_c_function_data(ctx, &scale, 1, 0, 1, &factor);
    if (raw::is_exception(func) || raw::set_property_str(ctx, global, "scale", func) < 0)
    {
        return false;
    }

    const String BAD = "throw 'test'";
    Value failure = raw::eval(ctx, (ZString)BAD.ptr, BAD.len, "bad.js", raw::EVAL_GLOBAL);
    defer raw::free_value(ctx, failure);
    if (!raw::is_exception(failure))
    {
        return false;
    }
    Value exception = raw::get_exception(ctx);
    defer raw::free_value(ctx, exception);
    ZString message = raw::to_cstring_len2(ctx, null, exception, false);
    if (!message)
    {
        return false;
    }
    defer raw::free_cstring(ctx, message);

    const String SCRIPT = "scale(-21.25)";
    Value result = raw::eval(ctx, (ZString)SCRIPT.ptr, SCRIPT.len, "scale.js", raw::EVAL_GLOBAL);
    defer raw::free_value(ctx, result);
    double number;
    return message.str_view() == "test" && !raw::is_exception(result) &&
        raw::to_float64(ctx, &number, result) == 0 && number == 42.5;
}

fn Value scale(Context* ctx, Value receiver, int argc, Value* argv, int magic, Value* data) @local
{
    double number;
    int factor;
    if (argc != 1 || raw::to_float64(ctx, &number, argv[0]) < 0 || raw::to_int32(ctx, &factor, data[0]) < 0)
    {
        return raw::undefined_value();
    }
    return raw::new_number(ctx, number * factor);
}
