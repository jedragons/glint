module glint::modules::script::bridge;
import glint::meta, glint::modules::script;

// Existing variadic globals use each language's string conversion, then call
// the same reflected methods as @glint/log. They also work before world binding.
fn ZString[Log::methods.len] log_names()
{
    ZString[Log::methods.len] names;
    $foreach $i, $name : Log::methods:
        names[$i] = "log_" +++ $name;
    $endforeach
    return names;
}

fn bool Host.global(&self, ZString key, Value[] args, Value* out)
{
    if (!key || !key.str_view().starts_with("log_") || args.len != 1 || args[0].kind != STRING || !args[0].text)
    {
        return self.fail("invalid global call");
    }
    Log logger;
    Handle handle = self.borrow(BORROWED, meta::describe(Log), &logger);
    Method* method = handle.select_method((ZString)((char*)key + 4), 1);
    if (!method)
    {
        return self.fail("unknown logger: %s", key);
    }
    if (!handle.invoke(method, args, out))
    {
        if (key == "log_fatal") return self.fail("log_fatal called: %s", args[0].text);
        return false;
    }
    return true;
}
