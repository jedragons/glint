module glint::tests::bindings;
import glint::modules::script, glint::runtime;
import luau;

int box_destroy_count @local   = 0;
int box_destroyed_value @local = 0;

faultdef BAD_DIVIDE, BAD_ACTION;

fn bool run_chunk(Lua* lua, ZString source) @export("gtest_luau_run_chunk")
{
    return @ok(lua.exec(source.str_view(), "=bindings_test"));
}

fn bool install_module(script::Runtime* rt, runtime::Module source) @export("gtest_luau_install_module")
{
    return script::install_modules(rt, null, { source });
}

struct Box @local luau::@Type("test.Box")
{
    int value;
}

fn void Box.luau_destroy(Box* self)
{
    box_destroy_count += 1;
    box_destroyed_value = self.value;
}

fn Box* Box.add(&self, int delta)
{
    self.value += delta;
    return self;
}

fn Box*? Box.checked_add(&self, int delta)
{
    if (delta < 0)
    {
        return BAD_ACTION~;
    }

    self.value += delta;
    return self;
}

Box other_box @local = { 88 };

fn Box* Box.other(&self) => &other_box;

struct Other @local luau::@Type("test.Other")
{
    int value;
}

struct WrapContext @local
{
    int bias;
}

MethodOnly other_method_only @local = { 99 };

struct MethodOnly @local luau::@Type("test.MethodOnly")
{
    int value;
}

fn int MethodOnly.get(&self) luau::@Method => self.value;

fn MethodOnly* MethodOnly.inc(&self, int n) luau::@MethodAs("inc")
{
    self.value += n;
    return self;
}

fn MethodOnly* MethodOnly.maybe_self(&self, bool keep) luau::@Method => keep ? self : null;
fn MethodOnly* MethodOnly.other(&self) luau::@Method => &other_method_only;

struct Counter @local luau::@Type("test.Counter")
{
    int value luau::@Field;
    int id luau::@ReadOnlyAs("counter_id");
    int secret;
}

fn int Counter.get_doubled(&self) luau::@Get("doubled") => self.value * 2;

fn void? Counter.set_doubled(&self, int v) luau::@Set("doubled")
{
    if (v < 0)
    {
        return BAD_ACTION~;
    }

    self.value = v / 2;
}

fn int Counter.get_biased(&self, Ctx{WrapContext} ctx) luau::@Get("biased")
{
    return self.value + ctx.ptr.bias;
}

fn Counter* Counter.bump(&self, int d) luau::@Method
{
    self.value += d;
    return self;
}

fn int Counter.raw_sum(&self, Lua* lua) luau::@RawAs("sum_args")
{
    int total = self.value;
    int top = lua.top();

    for (int i = 2; i <= top; i++)
    {
        total += lua.check_int(i);
    }

    lua.pack(total);
    return 1;
}

fn Counter Counter.add_meta(&self, Counter* other) luau::@Meta("__add")
{
    return { self.value + other.value, self.id, 0 };
}

struct DynBox @local luau::@Type("test.DynBox")
{
    int fixed luau::@ReadOnly;
    int dynamic_val;
}

fn int DynBox.luau_index(&self, Lua* lua)
{
    if (lua.matches(2, "extra"))
    {
        lua.pack(self.dynamic_val);
    }
    else
    {
        lua.push_nil();
    }

    return 1;
}

fn void DynBox.luau_newindex(&self, Lua* lua)
{
    if (lua.matches(2, "extra"))
    {
        self.dynamic_val = lua.check_int(3);
    }
    else
    {
        lua.raise("bad dynamic key");
    }
}

enum StepMode : int @local
{
    ONCE,
    REPEATING,
    HALF_STEP,
}

enum CustomMode : int (String luau_name) @local
{
    ONCE      { "one-shot" },
    REPEATING { "loop" },
}

struct Point @local luau::@Table luau::@Type("test.Point")
{
    float x;
    float y;
}

struct Player @local luau::@Table
{
    Point pos;
    StepMode mode;
    int hp luau::@Key("health");
    int secret luau::@Skip;
}

ProxyTarget[2] proxy_pool @local;
int proxy_active_slot @local = 0;
bool proxy_alive @local      = true;

struct ProxyTarget @local
{
    int value luau::@Field;
    int tag_id luau::@ReadOnlyAs("id");
    Point pos luau::@Field;
}

fn int ProxyTarget.get_triple(&self) luau::@Get("triple") => self.value * 3;

fn void ProxyTarget.set_triple(&self, int v) luau::@Set("triple")
{
    self.value = v / 3;
}

fn void ProxyTarget.set_checked_pos(&self, Point p) luau::@Set("checked_pos")
{
    self.pos = p;
}

fn ProxyTarget* ProxyTarget.add_value(&self, int n) luau::@MethodAs("add")
{
    self.value += n;
    return self;
}

fn ProxyTarget* ProxyTarget.other(&self) luau::@Method => &proxy_pool[1 - proxy_active_slot];

fn void ProxyTarget.move_to(&self, Point p) luau::@MethodAs("move_to")
{
    self.pos = p;
}

fn int ProxyTarget.raw_val(&self, Lua* lua) luau::@Raw
{
    lua.pack(self.value);
    return 1;
}

struct ProxyRef @local luau::@Type("test.ProxyRef")
{
    int gen;
}

fn ProxyTarget* ProxyRef.resolve(&self, Lua* lua)
{
    if (!proxy_alive)
    {
        lua.raise("proxy target invalidated");
    }

    return &proxy_pool[proxy_active_slot];
}

fn bool ProxyRef.is_alive(&self) luau::@Get("alive") => proxy_alive;

fn int ProxyRef.get_gen(&self) luau::@MethodAs("generation") => self.gen;

fn int test_userdata(Lua* lua) @local
{
    lua.create_metatable(Box::get_tag("luau"));
    lua.create_table(2);
    lua.add_methods(
        {
            { "add", luau::wrap(&Box.add) },
            { "checked_add", luau::wrap(&Box.checked_add) },
            { "other", luau::wrap(&Box.other) },
        }
    );
    lua.set_field(-2, "__index");
    lua.pop();
    lua.register_userdata_type(Other, {});
    lua.create_metatable(Point::get_tag("luau"));
    lua.create_table(1);
    lua.add_methods({ { "sum", luau::wrap(&point_sum) } });
    lua.set_field(-2, "__index");
    lua.pop();
    Box* box = lua.create_userdata(Box);
    box.value = 42;
    RegistryKey ref = lua.create_registry_value();
    lua.pop();
    lua.create_userdata(Other);
    lua.registry_value(ref);
    lua.remove_registry_value(ref);

    if (lua.try_borrow_userdata(Other, -1) || lua.try_borrow_userdata(Box, -2))
    {
        lua.raise("wrong type matched");
    }

    if (lua.top() != 3 || lua.borrow_userdata(Box, -1).value != 42)
    {
        lua.raise("bad reference or unbalanced stack");
    }

    return 0;
}

fn int answer() @local => 42;
fn char echo_byte(char value) @local => value;
fn String echo(String text) @local => text;
fn void consume(bool value) @local {}
fn double add(double x, int y) @local => x + y;
fn Box make_box(int value) @local => { value };
fn Other make_other(int value) @local => { value };
fn int box_value(Box* box) @local => box.value;

fn void set_box(Box* box, int value) @local
{
    box.value = value;
}

fn int other_value(Other* other) @local => other.value;
fn StepMode echo_mode(StepMode mode) @local => mode;
fn CustomMode echo_custom_mode(CustomMode mode) @local => mode;

fn StepMode invalid_mode() @local
{
    int raw = 99;
    return bitcast(raw, StepMode);
}

fn float point_sum(Point p) @local => p.x + p.y;
fn Player make_player() @local => { .pos = { 1.5, 2.5 }, .mode = REPEATING, .hp = 100, .secret = 777 };

fn bool check_player(Player p) @local
{
    return p.pos.x == 3
        && p.pos.y == 4
        && p.mode == ONCE
        && p.hp == 50
        && p.secret == 0;
}

fn float opt_add(float a, Opt{float} b) @local => a + b.or(10.0);

fn Opt{Box} maybe_box(bool create) @local
{
    if (create)
    {
        return { { 77 }, true };
    }

    return {};
}

fn int opt_box_value(Opt{Box*} box) @local
{
    if (box.present)
    {
        return box.value.value;
    }

    return -1;
}

fn int? safe_div(int a, int b) @local
{
    if (b == 0)
    {
        return BAD_DIVIDE~;
    }

    return a / b;
}

fn void? check_positive(int n) @local
{
    if (n <= 0)
    {
        return BAD_ACTION~;
    }
}

fn void? fail_no_args() @local => BAD_ACTION~;

fn int stack_height(Lua* lua) @local => lua.top();

fn int mul_with_lua(int a, Lua* lua, int b) @local => a * b + lua.top() - 2;

fn int biased_add(Ctx{WrapContext} ctx, int x) @local => ctx.ptr.bias + x;

fn int biased_with_lua(int x, Ctx{WrapContext} ctx, Lua* lua) @local => ctx.ptr.bias + x + lua.top();

fn MethodOnly make_method_only(int value) @local => { value };

fn Counter make_counter(int value, int id) @local => { value, id, 999 };

fn DynBox make_dyn_box(int fixed) @local => { fixed, 0 };

fn ProxyRef make_proxy(int value, int id, int gen) @local
{
    proxy_pool = {};
    proxy_active_slot = 0;
    proxy_alive = true;
    proxy_pool[0] = { value, id, { 0, 0 } };
    return { gen };
}

fn void relocate_proxy() @local
{
    int next_slot = 1 - proxy_active_slot;
    proxy_pool[next_slot] = proxy_pool[proxy_active_slot];
    proxy_pool[proxy_active_slot] = {};
    proxy_active_slot = next_slot;
}

fn void invalidate_proxy() @local
{
    proxy_alive = false;
}

fn int install(Lua* lua) @local
{
    lua.set_global_table(
        "Test",
        {
            { "answer", luau::wrap(&answer) },
            { "echo_byte", luau::wrap(&echo_byte) },
            { "echo", luau::wrap(&echo) },
            { "consume", luau::wrap(&consume) },
            { "add", luau::wrap(&add) },
            { "make_box", luau::wrap(&make_box) },
            { "make_other", luau::wrap(&make_other) },
            { "box_value", luau::wrap(&box_value) },
            { "set_box", luau::wrap(&set_box) },
            { "other_value", luau::wrap(&other_value) },
            { "echo_mode", luau::wrap(&echo_mode) },
            { "echo_custom_mode", luau::wrap(&echo_custom_mode) },
            { "invalid_mode", luau::wrap(&invalid_mode) },
            { "make_player", luau::wrap(&make_player) },
            { "check_player", luau::wrap(&check_player) },
            { "opt_add", luau::wrap(&opt_add) },
            { "maybe_box", luau::wrap(&maybe_box) },
            { "opt_box_value", luau::wrap(&opt_box_value) },
            { "safe_div", luau::wrap(&safe_div) },
            { "check_positive", luau::wrap(&check_positive) },
            { "fail_no_args", luau::wrap(&fail_no_args) },
            { "stack_height", luau::wrap(&stack_height) },
            { "mul_with_lua", luau::wrap(&mul_with_lua) },
            { "make_method_only", luau::wrap(&make_method_only) },
            { "make_counter", luau::wrap(&make_counter) },
            { "make_dyn_box", luau::wrap(&make_dyn_box) },
            { "make_proxy", luau::wrap(&make_proxy) },
            { "relocate_proxy", luau::wrap(&relocate_proxy) },
            { "invalidate_proxy", luau::wrap(&invalidate_proxy) },
        }
    );

    WrapContext* ctx = lua.create_userdata(WrapContext);
    ctx.bias = 100;
    lua.register_type(MethodOnly);
    lua.register_type(Counter, lua.top());
    lua.register_type(DynBox);
    lua.register_type(ProxyRef);
    lua.set_global_table(
        "CtxTest",
        {
            { "biased_add", luau::wrap(&biased_add) },
            { "biased_with_lua", luau::wrap(&biased_with_lua) },
        },
        lua.top()
    );
    lua.pop();

    lua.load_std_libs({ BASE });
    return 0;
}

fn int pack_and_pop_box(Lua* lua) @local
{
    lua.pack((Box){ 55 });

    if (lua.unpack(Box*, -1).value != 55)
    {
        lua.raise("packed box value mismatch");
    }

    lua.pop();
    return 0;
}

fn int fail_native(Lua* lua) @local
{
    lua.create_table();
    lua.raise("100% invalid");
}

fn bool expect_exec_error(
    Lua* lua,
    String source,
    fault expected_err,
    int expected_top,
    String expected_msg = ""
) @local
{
    if (@catch(lua.exec(source)) != expected_err)
    {
        return false;
    }

    if (lua.top() != expected_top)
    {
        return false;
    }

    if (expected_msg.len > 0 && !lua.error_message("").str_view().contains(expected_msg))
    {
        return false;
    }

    lua.pop();
    return true;
}

<* The sentinel below all calls must survive a native error, syntax error and bad argument. *>
fn bool test_error_handling(Lua* lua) @local
{
    lua.pack(17);

    if (@catch(lua.exec_raw(&fail_native)) != luau::RUNTIME_ERROR)
    {
        return false;
    }

    if (lua.top() != 2 || !lua.matches(-1, "100% invalid"))
    {
        return false;
    }

    lua.pop();

    if (!expect_exec_error(lua, "local =", luau::LOAD_ERROR, 2))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.consume(42)", luau::RUNTIME_ERROR, 2))
    {
        return false;
    }

    Bytecode? bad = luau::compile("error('call failed', 0)");
    if (catch bad)
    {
        return false;
    }
    defer bad.free();

    if (catch lua.load(bad, "=bad"))
    {
        return false;
    }

    if (@catch(lua.call()) != luau::RUNTIME_ERROR)
    {
        return false;
    }

    if (lua.top() != 2 || !lua.matches(-1, "call failed"))
    {
        return false;
    }

    lua.pop();

    if (lua.top() != 1 || lua.unpack(int, 1) != 17)
    {
        return false;
    }

    lua.pop();
    return true;
}

fn bool test_wrapped_calls(Lua* lua) @local
{
    String source =
        "assert(Test.answer() == 42)\n"
        "assert(Test.echo_byte(0) == 0)\n"
        "assert(Test.echo_byte(255) == 255)\n"
        "assert(Test.add(40.5, 2) == 42.5)\n"
        "assert(Test.echo('a\\0b') == 'a\\0b')\n"
        "assert(select('#', Test.consume(true)) == 0)\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.echo_byte(-1)", luau::RUNTIME_ERROR, 1, "0..255"))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.echo_byte(256)", luau::RUNTIME_ERROR, 1, "0..255"))
    {
        return false;
    }

    return lua.top() == 0;
}

fn bool test_enums(Lua* lua) @local
{
    String source =
        "assert(Test.echo_mode('once') == 'once')\n"
        "assert(Test.echo_mode('repeating') == 'repeating')\n"
        "assert(Test.echo_mode('half_step') == 'half_step')\n"
        "assert(Test.echo_custom_mode('one-shot') == 'one-shot')\n"
        "assert(Test.echo_custom_mode('loop') == 'loop')\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.echo_mode('ONCE')", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.echo_mode('bogus')", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.echo_custom_mode('once')", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.echo_mode({})", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    return expect_exec_error(lua, "Test.invalid_mode()", luau::RUNTIME_ERROR, 1);
}

fn bool test_table_structs(Lua* lua) @local
{
    String source =
        "local p = Test.make_player()\n"
        "assert(p.pos.x == 1.5 and p.pos.y == 2.5 and p.pos:sum() == 4)\n"
        "assert(p.mode == 'repeating' and p.health == 100 and p.secret == nil)\n"
        "assert(Test.check_player({ pos = { x = 3, y = 4 }, mode = 'once', health = 50, secret = 999 }))\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.check_player(123)", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    String bad_player = "Test.check_player({ pos = { x = 1, y = 2 }, mode = 'once', health = 'bad' })";
    return expect_exec_error(lua, bad_player, luau::RUNTIME_ERROR, 1);
}

fn bool test_userdata_pack_unpack(Lua* lua) @local
{
    luau::raw::lua_gc(lua, luau::raw::LUA_GCCOLLECT, 0);
    box_destroy_count = 0;
    box_destroyed_value = 0;

    String source =
        "local b = Test.make_box(10)\n"
        "Test.set_box(b, 99)\n"
        "assert(Test.box_value(b) == 99)\n"
        "assert(Test.other_value(Test.make_other(7)) == 7)\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "Test.box_value(Test.make_other(1))",
        luau::RUNTIME_ERROR,
        1,
        "test.Box"
    ))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.box_value(123)", luau::RUNTIME_ERROR, 1, "test.Box"))
    {
        return false;
    }

    luau::raw::lua_gc(lua, luau::raw::LUA_GCCOLLECT, 0);
    if (box_destroy_count != 1 || box_destroyed_value != 99)
    {
        return false;
    }

    if (catch lua.exec_raw(&pack_and_pop_box))
    {
        return false;
    }

    luau::raw::lua_gc(lua, luau::raw::LUA_GCCOLLECT, 0);
    return box_destroy_count == 2 && box_destroyed_value == 55;
}

fn bool test_optionals(Lua* lua) @local
{
    luau::raw::lua_gc(lua, luau::raw::LUA_GCCOLLECT, 0);
    box_destroy_count = 0;
    box_destroyed_value = 0;

    String source =
        "assert(Test.opt_add(5) == 15)\n"
        "assert(Test.opt_add(5, nil) == 15)\n"
        "assert(Test.opt_add(5, 2) == 7)\n"
        "assert(Test.maybe_box(false) == nil)\n"
        "local b = Test.maybe_box(true)\n"
        "assert(b ~= nil and Test.opt_box_value(b) == 77)\n"
        "assert(Test.opt_box_value() == -1)\n"
        "assert(Test.opt_box_value(nil) == -1)\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.opt_add(5, 'bad')", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "Test.opt_box_value(Test.make_other(1))",
        luau::RUNTIME_ERROR,
        1,
        "test.Box"
    ))
    {
        return false;
    }

    luau::raw::lua_gc(lua, luau::raw::LUA_GCCOLLECT, 0);
    return box_destroy_count == 1 && box_destroyed_value == 77;
}

fn bool test_faults(Lua* lua) @local
{
    String source =
        "assert(Test.safe_div(20, 4) == 5)\n"
        "assert(select('#', Test.check_positive(3)) == 0)\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.safe_div(10, 0)", luau::RUNTIME_ERROR, 1, "BAD_DIVIDE"))
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.check_positive(0)", luau::RUNTIME_ERROR, 1, "BAD_ACTION"))
    {
        return false;
    }

    return expect_exec_error(lua, "Test.fail_no_args()", luau::RUNTIME_ERROR, 1, "BAD_ACTION");
}

fn bool test_wrap_features(Lua* lua) @local
{
    String source =
        "assert(Test.stack_height(1, 2, 3) == 3)\n"
        "assert(Test.mul_with_lua(6, 7) == 42)\n"
        "assert(CtxTest.biased_add(5) == 105)\n"
        "assert(CtxTest.biased_with_lua(5) == 106)\n"
        "local b = Test.make_box(10)\n"
        "local same = b:add(5):checked_add(7)\n"
        "assert(same == b)\n"
        "assert(Test.box_value(b) == 22)\n";

    if (catch lua.exec(source))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.make_box(10):checked_add(-1)", luau::RUNTIME_ERROR, 1, "BAD_ACTION"))
    {
        return false;
    }

    return expect_exec_error(
        lua,
        "Test.make_box(10):other()",
        luau::RUNTIME_ERROR,
        1,
        "cannot wrap returned pointer as userdata"
    );
}

fn bool test_register_type(Lua* lua) @local
{
    String method_only_src =
        "local m = Test.make_method_only(10)\n"
        "assert(m:inc(3):get() == 13)\n"
        "assert(m:maybe_self(true) == m)\n"
        "assert(m:maybe_self(false) == nil)\n"
        "local copy = m:other()\n"
        "assert(copy ~= m and copy:get() == 99)\n"
        "assert(m.value == nil)\n"
        "assert(m.__index == nil)\n";

    if (catch lua.exec(method_only_src))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "Test.make_method_only(1).value = 5", luau::RUNTIME_ERROR, 1))
    {
        return false;
    }

    String counter_src =
        "local c = Test.make_counter(10, 42)\n"
        "assert(c.value == 10 and c.counter_id == 42 and c.secret == nil)\n"
        "assert(c.__index == nil and c.__add == nil)\n"
        "c.value = 12\n"
        "assert(c.doubled == 24 and c.biased == 112)\n"
        "c.doubled = 40\n"
        "assert(c.value == 20)\n"
        "assert(c:bump(5):sum_args(1, 2, 3) == 31)\n"
        "local c2 = Test.make_counter(4, 99)\n"
        "assert((c + c2).value == 29)\n";

    if (catch lua.exec(counter_src))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local c = Test.make_counter(1, 2); c.doubled = -2",
        luau::RUNTIME_ERROR,
        1,
        "BAD_ACTION"
    ))
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local c = Test.make_counter(1, 2); c.counter_id = 1",
        luau::RUNTIME_ERROR,
        1,
        "read-only"
    ))
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local c = Test.make_counter(1, 2); c.biased = 1",
        luau::RUNTIME_ERROR,
        1,
        "read-only"
    ))
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local c = Test.make_counter(1, 2); c.unknown = 1",
        luau::RUNTIME_ERROR,
        1,
        "unknown"
    ))
    {
        return false;
    }

    String dyn_src =
        "local d = Test.make_dyn_box(7)\n"
        "assert(d.fixed == 7 and d.extra == 0)\n"
        "d.extra = 42\n"
        "assert(d.extra == 42 and d.missing == nil)\n";

    if (catch lua.exec(dyn_src))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local d = Test.make_dyn_box(7); d.fixed = 1",
        luau::RUNTIME_ERROR,
        1,
        "read-only"
    ))
    {
        return false;
    }

    return expect_exec_error(
        lua,
        "local d = Test.make_dyn_box(7); d.other = 1",
        luau::RUNTIME_ERROR,
        1,
        "bad dynamic key"
    );
}

fn bool test_proxy_resolve(Lua* lua) @local
{
    String proxy_src =
        "local r = Test.make_proxy(10, 5, 7)\n"
        "assert(r.value == 10 and r.id == 5)\n"
        "assert(r.alive == true and r:generation() == 7)\n"
        "assert(r.triple == 30)\n"
        "r.triple = 45\n"
        "assert(r.value == 15)\n"
        "local chained = r:add(5)\n"
        "assert(chained == r and r:raw_val() == 20)\n"
        "local function relocating(nx, ny)\n"
        "    return setmetatable({}, {\n"
        "        __index = function(_, k)\n"
        "            if k == 'x' then\n"
        "                Test.relocate_proxy()\n"
        "                return nx\n"
        "            end\n"
        "            return ny\n"
        "        end\n"
        "    })\n"
        "end\n"
        "r.pos = relocating(11, 22)\n"
        "assert(r.pos.x == 11 and r.pos.y == 22)\n"
        "r.checked_pos = relocating(33, 44)\n"
        "assert(r.pos.x == 33 and r.pos.y == 44)\n"
        "r:move_to(relocating(55, 66))\n"
        "assert(r.pos.x == 55 and r.pos.y == 66)\n";

    if (catch lua.exec(proxy_src))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local r = Test.make_proxy(1, 2, 3); r.id = 1",
        luau::RUNTIME_ERROR,
        1,
        "read-only"
    ))
    {
        return false;
    }

    if (!expect_exec_error(
        lua,
        "local r = Test.make_proxy(1, 2, 3); r:other()",
        luau::RUNTIME_ERROR,
        1,
        "cannot wrap returned pointer as userdata"
    ))
    {
        return false;
    }

    String invalid_src =
        "local r = Test.make_proxy(1, 2, 7)\n"
        "Test.invalidate_proxy()\n"
        "assert(r.alive == false and r:generation() == 7)\n"
        "_G.dead_ref = r\n";

    if (catch lua.exec(invalid_src))
    {
        return false;
    }

    if (lua.top() != 0)
    {
        return false;
    }

    if (!expect_exec_error(lua, "return dead_ref.value", luau::RUNTIME_ERROR, 1, "proxy target invalidated"))
    {
        return false;
    }

    if (!expect_exec_error(lua, "dead_ref.value = 1", luau::RUNTIME_ERROR, 1, "proxy target invalidated"))
    {
        return false;
    }

    if (!expect_exec_error(lua, "return dead_ref.triple", luau::RUNTIME_ERROR, 1, "proxy target invalidated"))
    {
        return false;
    }

    if (!expect_exec_error(lua, "dead_ref:add(1)", luau::RUNTIME_ERROR, 1, "proxy target invalidated"))
    {
        return false;
    }

    return true;
}

fn bool test_bytecode(Lua* lua) @local
{
    Bytecode? code = luau::compile("return 21 * 2");
    if (catch code)
    {
        return false;
    }
    defer code.free();

    if (catch lua.load(code, "=test"))
    {
        return false;
    }

    if (catch lua.call(0, 1))
    {
        return false;
    }

    return lua.top() == 1 && lua.unpack(int, 1) == 42;
}

fn bool test_bindings() @export("gtest_luau_bindings")
{
    Lua* lua = luau::new() ?? null;
    if (!lua)
    {
        return false;
    }
    defer lua.close();

    if (catch lua.exec_raw(&install))
    {
        return false;
    }

    if (catch lua.exec_raw(&test_userdata))
    {
        return false;
    }

    if (!test_error_handling(lua))
    {
        return false;
    }

    if (!test_wrapped_calls(lua))
    {
        return false;
    }

    if (!test_enums(lua))
    {
        return false;
    }

    if (!test_table_structs(lua))
    {
        return false;
    }

    if (!test_userdata_pack_unpack(lua))
    {
        return false;
    }

    if (!test_optionals(lua))
    {
        return false;
    }

    if (!test_faults(lua))
    {
        return false;
    }

    if (!test_wrap_features(lua))
    {
        return false;
    }

    if (!test_register_type(lua))
    {
        return false;
    }

    if (!test_proxy_resolve(lua))
    {
        return false;
    }

    return test_bytecode(lua);
}
