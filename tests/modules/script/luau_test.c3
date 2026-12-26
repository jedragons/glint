module glint::tests::bindings;
import luau;

fn bool run_chunk(State* l, ZString source) @export("gtest_luau_run_chunk")
{
    return @ok(l.run(source.str_view(), "=bindings_test"));
}

struct Box @local @tag("luau", "test.Box")
{
    int value;
}

struct Other @local @tag("luau", "test.Other")
{
    int value;
}

fn int test_userdata(State* l) @local
{
    l.register_type(Box, {});
    l.register_type(Other, {});
    Box* box = l.new_userdata(Box);
    box.value = 42;
    int ref = l.reference();
    l.pop();
    l.new_userdata(Other);
    l.push_ref(ref);
    l.release(ref);
    if (l.test_userdata(Other, -1) || l.test_userdata(Box, -2)) l.raise("wrong type matched");
    if (l.top() != 3 || l.check_userdata(Box, -1).value != 42) l.raise("bad reference or unbalanced stack");
    return 0;
}

fn int answer() @local => 42;
fn String echo(String text) @local => text;
fn void consume(bool value) @local {}
fn double add(double x, int y) @local => x + y;

fn int install(State* l) @local
{
    l.namespace("Test", {
        { "answer", luau::wrap(&answer) }, { "echo", luau::wrap(&echo) },
        { "consume", luau::wrap(&consume) }, { "add", luau::wrap(&add) },
    });
    l.open_libraries({ BASE });
    return 0;
}

fn int fail_native(State* l) @local
{
    l.new_table();
    l.raise("100% invalid");
}

<* The sentinel below all calls must survive a native error, syntax error and bad argument. *>
fn bool test_bindings() @export("gtest_luau_bindings")
{
    State* l = luau::new_state() ?? null;
    if (!l) return false;
    defer l.close();

    if (catch l.protect(&install)) return false;
    if (catch l.protect(&test_userdata)) return false;
    l.push(17);
    if (@catch(l.protect(&fail_native)) != luau::RUNTIME_ERROR) return false;
    if (l.top() != 2 || !l.matches(-1, "100% invalid")) return false;
    l.pop();

    if (@catch(l.run("local =")) != luau::LOAD_ERROR || l.top() != 2) return false;
    l.pop();
    if (@catch(l.run("Test.consume(42)")) != luau::RUNTIME_ERROR || l.top() != 2) return false;
    l.pop();

    String source = "assert(Test.answer() == 42); assert(Test.add(40.5, 2) == 42.5); "
                    "assert(Test.echo('a\\0b') == 'a\\0b'); assert(select('#', Test.consume(true)) == 0)";
    if (catch l.run(source)) return false;
    if (l.top() != 1 || l.check_int(1) != 17) return false;
    l.pop();

    Bytecode? code = luau::compile("return 21 * 2");
    if (catch code) return false;
    defer code.free();
    if (catch l.load(code, "=test")) return false;
    if (catch l.pcall(0, 1)) return false;
    return l.top() == 1 && l.check_int(1) == 42;
}
