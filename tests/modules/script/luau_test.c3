module glint::tests::bindings;
import luau;

fn bool run_chunk(Lua* lua, ZString source) @export("gtest_luau_run_chunk")
{
    return @ok(lua.exec(source.str_view(), "=bindings_test"));
}

struct Box @local @tag("luau", "test.Box")
{
    int value;
}

struct Other @local @tag("luau", "test.Other")
{
    int value;
}

fn int test_userdata(Lua* lua) @local
{
    lua.register_userdata_type(Box, {});
    lua.register_userdata_type(Other, {});
    Box* box = lua.create_userdata(Box);
    box.value = 42;
    RegistryKey ref = lua.create_registry_value();
    lua.pop();
    lua.create_userdata(Other);
    lua.registry_value(ref);
    lua.remove_registry_value(ref);
    if (lua.try_borrow_userdata(Other, -1) || lua.try_borrow_userdata(Box, -2)) lua.raise("wrong type matched");
    if (lua.top() != 3 || lua.borrow_userdata(Box, -1).value != 42) lua.raise("bad reference or unbalanced stack");
    return 0;
}

fn int answer() @local => 42;
fn String echo(String text) @local => text;
fn void consume(bool value) @local {}
fn double add(double x, int y) @local => x + y;

fn int install(Lua* lua) @local
{
    lua.set_global_table("Test", {
        { "answer", luau::wrap(&answer) }, { "echo", luau::wrap(&echo) },
        { "consume", luau::wrap(&consume) }, { "add", luau::wrap(&add) },
    });
    lua.load_std_libs({ BASE });
    return 0;
}

fn int fail_native(Lua* lua) @local
{
    lua.create_table();
    lua.raise("100% invalid");
}

<* The sentinel below all calls must survive a native error, syntax error and bad argument. *>
fn bool test_bindings() @export("gtest_luau_bindings")
{
    Lua* lua = luau::new() ?? null;
    if (!lua) return false;
    defer lua.close();

    if (catch lua.exec_raw(&install)) return false;
    if (catch lua.exec_raw(&test_userdata)) return false;
    lua.pack(17);
    if (@catch(lua.exec_raw(&fail_native)) != luau::RUNTIME_ERROR) return false;
    if (lua.top() != 2 || !lua.matches(-1, "100% invalid")) return false;
    lua.pop();

    if (@catch(lua.exec("local =")) != luau::LOAD_ERROR || lua.top() != 2) return false;
    lua.pop();
    if (@catch(lua.exec("Test.consume(42)")) != luau::RUNTIME_ERROR || lua.top() != 2) return false;
    lua.pop();

    Bytecode? bad = luau::compile("error('call failed', 0)");
    if (catch bad) return false;
    defer bad.free();
    if (catch lua.load(bad, "=bad")) return false;
    if (@catch(lua.call()) != luau::RUNTIME_ERROR) return false;
    if (lua.top() != 2 || !lua.matches(-1, "call failed")) return false;
    lua.pop();

    String source = "assert(Test.answer() == 42); assert(Test.add(40.5, 2) == 42.5); "
                    "assert(Test.echo('a\\0b') == 'a\\0b'); assert(select('#', Test.consume(true)) == 0)";
    if (catch lua.exec(source)) return false;
    if (lua.top() != 1 || lua.unpack(int, 1) != 17) return false;
    lua.pop();

    Bytecode? code = luau::compile("return 21 * 2");
    if (catch code) return false;
    defer code.free();
    if (catch lua.load(code, "=test")) return false;
    if (catch lua.call(0, 1)) return false;
    return lua.top() == 1 && lua.unpack(int, 1) == 42;
}
