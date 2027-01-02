module glint::tests::value_methods;
import glint::ecs, glint::meta, glint::modules::script, luau;

struct Measure meta::@Value("Measure") meta::@FieldConstructor
{
    float n luau::@Field;
}

struct Parent meta::@Component("Parent")
{
    Measure length;
}

struct View luau::@Type("test.MeasureView")
{
    Ref{Parent} parent;
}

fn TypeDesc* measure_desc() @export("gtest_meta_measure") => meta::describe(Measure);

fn bool test_value_methods(World* world, Lua* lua) @export("gtest_script_value_methods")
{
    if (!world.@register_component(Parent))
    {
        return false;
    }

    Entity entity = world.spawn();
    if (!entity.@set(Parent, { { 8 } }))
    {
        return false;
    }

    TypeDesc* type = measure_desc();
    lua.create_table();
    script::register_value(lua, type);
    lua.pop();
    script::push_statics(lua, type);
    lua.set_global("Measure");

    lua.register_type(View);
    lua.get_metatable(View::get_tag("luau"));
    script::register_value_view(lua, type);
    lua.pop();
    lua.pack((View){ entity.@ref(Parent) });
    lua.set_global("view");

    if (catch lua.exec(ARITHMETIC, "=arithmetic"))
    {
        return false;
    }
    if (!entity.@remove(Parent))
    {
        return false;
    }
    if (catch lua.exec(STALE, "=removed"))
    {
        return false;
    }
    if (!entity.@set(Parent, { { 42 } }))
    {
        return false;
    }
    if (catch lua.exec(STALE, "=reattached"))
    {
        return false;
    }

    return lua.top() == 0;
}

fn Measure Measure.plus(self, Measure rhs) meta::@Add meta::@Name("add") => { self.n + rhs.n };

fn Measure Measure.sub(self, Measure rhs) meta::@Sub => { self.n - rhs.n };

fn Measure Measure.mul(self, Measure rhs) meta::@Method meta::@Mul => { self.n * rhs.n };

fn Measure Measure.div(self, Measure rhs) meta::@Div => { self.n / rhs.n };

fn Measure Measure.scale(self, float factor) meta::@Method => { self.n * factor };

fn float Measure.amount(self) meta::@Method => self.n;

fn Measure? Measure.reciprocal(self) meta::@Method meta::@NilOn(meta::NIL)
{
    if (self.n == 0)
    {
        return meta::NIL~;
    }

    return { 1.0f / self.n };
}

fn Measure* View.resolve(&self, Lua* lua)
{
    Parent* parent = self.parent.resolve() ?? null;
    if (!parent)
    {
        lua.raise("stale parent");
    }

    return &parent.length;
}

fn int View.luau_index(&self, Lua* lua)
{
    self.resolve(lua);
    return script::value_method(lua, measure_desc());
}

const String ARITHMETIC = `
    local function check(a, b, sum, difference, product, quotient)
        assert(a:add(b):amount() == sum and (a + b):amount() == sum)
        assert(a:sub(b).n == difference and (a - b).n == difference)
        assert(a:mul(b).n == product and (a * b).n == product)
        assert(a:div(b).n == quotient and (a / b).n == quotient)
    end
    local a, b = Measure.new(8), Measure.new(2)
    assert(Measure.new(0):reciprocal() == nil)
    assert(view:reciprocal():amount() == 0.125)
    check(a, b, 10, 6, 16, 4)
    check(view, b, 10, 6, 16, 4)
    check(b, view, 10, -6, 16, 0.25)
    check(view, view, 16, 0, 64, 1)
    assert(a.n == 8 and b.n == 2 and view.n == 8)
    assert(a.plus == nil and a.add == view.add)
    savedSub, savedScale = view.sub, view.scale
    snapshot = view:scale(3)
    view.n = 10
    assert(savedSub(view, b).n == 8 and savedSub(a, view).n == -2)
    assert(savedScale(view, 2).n == 20 and savedScale(a, 2).n == 16)
    assert(not pcall(function() return a * 2 end))
    assert(not pcall(function() return 2 * view end))
    assert(not pcall(savedScale, {n = 3}, 2))
    assert(not pcall(savedSub, a, {n = 3}))
    local other = ecs.spawn()
    assert(not pcall(savedSub, other, view))
    assert(not pcall(savedSub, view, other))
    assert(not pcall(savedSub, a))
    assert(not pcall(savedSub, a, b, b))
    b.n = nil
    assert(not pcall(savedSub, a, b))
`;

const String STALE = `
    local function stale(f, ...)
        local ok, err = pcall(f, ...)
        assert(not ok and string.find(err, "stale parent", 1, true))
    end
    local a = Measure.new(2)
    stale(function() return view.scale end)
    stale(function() return view + a end)
    stale(function() return a + view end)
    stale(savedSub, view, a)
    stale(savedSub, a, view)
    stale(savedScale, view, 2)
    assert(savedSub(snapshot, a).n == 22 and savedScale(a, 2).n == 4)
`;

fn void check_operators()
{
    meta::validate(Measure);
    $assert meta::validation_error(Duplicate) != "";
    $assert meta::validation_error(Conflict) != "";
    $assert meta::validation_error(Property) != "";
    $assert meta::validation_error(WrongType) != "";
    $assert meta::validation_error(Pointer) != "";
    $assert meta::validation_error(Mutating) != "";
    $assert meta::validation_error(Arity) != "";
    $assert meta::validation_error(Scalar) != "";
    $assert meta::validation_error(Result) != "";
    $assert meta::validation_error(FieldRole) != "";
    $assert meta::validation_error(TypeRole) != "";
    $assert meta::validation_error(StaticRole) != "";
    $assert meta::validation_error(InvalidNil) != "";
}

struct Duplicate meta::@Value("Duplicate")
{
    int n;
}

fn Duplicate Duplicate.add(self, Duplicate b) meta::@Add => b;

fn Duplicate Duplicate.plus(self, Duplicate b) meta::@Add => b;

struct Conflict meta::@Value("Conflict")
{
    int n;
}

fn Conflict Conflict.add(self, Conflict b) meta::@Add meta::@Sub => b;

struct Property meta::@Value("Property")
{
    int n;
}

fn Property Property.add(self, Property b) meta::@Add meta::@Get("plus") => b;

struct WrongType meta::@Component("WrongType")
{
    int n;
}

fn WrongType WrongType.add(self, WrongType b) meta::@Add => b;

struct Pointer meta::@Value("Pointer")
{
    int n;
}

fn Pointer Pointer.sub(&self, Pointer b) meta::@Sub => b;

struct Mutating meta::@Value("Mutating")
{
    int n;
}

fn void Mutating.reset(&self) meta::@Method
{
    self.n = 0;
}

struct Arity meta::@Value("Arity")
{
    int n;
}

fn Arity Arity.div(self) meta::@Div => self;

struct Scalar meta::@Value("Scalar")
{
    int n;
}

fn Scalar Scalar.mul(self, int factor) meta::@Mul => { self.n * factor };

struct Result meta::@Value("Result")
{
    int n;
}

fn int Result.add(self, Result b) meta::@Add => self.n + b.n;

struct FieldRole meta::@Value("FieldRole")
{
    int n meta::@Add;
}

struct TypeRole meta::@Value("TypeRole") meta::@Div
{
    int n;
}

struct StaticRole meta::@Value("StaticRole")
{
    int n;
}

macro StaticRole.statics(StaticRole* $unused = null) => meta::@statics(static_add);

fn StaticRole static_add(StaticRole a, StaticRole b) meta::@Add => { a.n + b.n };

struct InvalidNil meta::@Value("InvalidNil")
{
    int n;
}

fn InvalidNil InvalidNil.add(self, InvalidNil b) meta::@Add meta::@NilOn(meta::NIL) => b;
