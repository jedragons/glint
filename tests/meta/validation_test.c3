module glint::tests::meta_validation;
import glint::meta, glint::ecs;

fn TypeDesc* example_desc() @export("gtest_meta_example") => meta::describe(Example);
fn TypeDesc* counter_desc() @export("gtest_meta_counter") => meta::describe(Counter);
fn TypeDesc* texture_desc() @export("gtest_meta_texture") => meta::describe(Texture);
fn TypeDesc* marker_desc() @export("gtest_meta_marker") => meta::describe(Marker);

// The test runner compiles these assertions even when no VM is available.
fn void check_declarations()
{
    meta::validate(Example);
    meta::validate(Texture);
    $assert meta::validation_error(int) != "";
    $assert meta::validation_error(Missing) != "";
    $assert meta::validation_error(Conflict) != "";
    $assert meta::validation_error(Unnamed) != "";
    $assert meta::validation_error(Truncated) != "";
    $assert meta::validation_error(EmptyField) != "";
    $assert meta::validation_error(Hidden) != "";
    $assert meta::validation_error(Nested) == "Nested.value: Unsafe.data: unsupported field type void*; use @Ignore to hide it";
    $assert meta::validation_error(Duplicate) == "Duplicate.other: duplicate public name 'count' already used by count";
}

fn void check_constructors()
{
    meta::validate(Marker);
    // Exercise descriptor generation for every constructor kind, including new ones.
    $foreach $kind : ConstructorKind::values:
        $if $kind != ConstructorKind.NONE &&& !Point::has_tag($kind.tag):
            $error "Missing constructor on the Point fixture: " +++ $kind.tag;
        $endif
    $endforeach
    $if $feat(GLINT_ATTR_DEFAULTS):
        meta::validate(Implicit);
        $assert meta::constructor_name(Implicit, ConstructorKind.FIELD) == "new";
        $assert meta::constructor_name(Implicit, ConstructorKind.DEFAULT) == "default";
        $assert !meta::explicit_constructor_name(Implicit, ConstructorKind.FIELD);
        $assert !meta::explicit_constructor_name(Implicit, ConstructorKind.DEFAULT);
    $endif
    $assert meta::validation_error(ComponentCtor) == "ComponentCtor: generated constructors require @Value";
    $assert meta::validation_error(ResourceCtor) == "ResourceCtor: generated constructors require @Value";
    $assert meta::validation_error(SingletonCtor) == "SingletonCtor: generated constructors require @Value";
    $assert meta::validation_error(EmptyCtor) != "";
    $assert meta::validation_error(TruncatedCtor) != "";
    $assert meta::validation_error(InvalidCtor) != "";
    $assert meta::validation_error(DuplicateCtor) == "DuplicateCtor: duplicate static name 'new'";
    $assert meta::validation_error(StaticCollision) == "StaticCollision.origin: duplicate static name 'origin'";
}

fn void check_statics()
{
    meta::validate(Point);
    $assert meta::validation_error(DuplicateStatic) == "DuplicateStatic.origin: duplicate static name 'origin'";
    $assert meta::validation_error(Reserved) == "Reserved.lookup: reserved component operation 'get'";
    $assert meta::validation_error(StaticPointer) == "StaticPointer.bad: unsupported parameter 'ptr' type void*";
    $assert meta::validation_error(StaticSelf) != "";
    $assert meta::validation_error(StaticRole) != "";
    $assert meta::validation_error(StaticService) != "";
    $assert meta::validation_error(DefaultInstance) == "DefaultInstance.reset: @ZeroDefaults requires a static function";
}

fn void check_singletons()
{
    meta::validate(Service);
    meta::validate(Utility);
    $assert meta::validation_error(NoInit) != "";
    $assert meta::validation_error(TwoInits) != "";
    $assert meta::validation_error(WrongWorld) != "";
    $assert meta::validation_error(WrongDestroy) != "";
    $assert meta::validation_error(PublicInit) != "";
    $assert meta::validation_error(StaticInit) != "";
    $assert meta::validation_error(BadPath) != "";
    $assert meta::validation_error(NotSingleton) != "";
}

fn void check_methods()
{
    meta::validate(Counter);
    var $count = 0;
    $foreach $name : Counter::methods:
        var $method = meta::reflect_method(Counter, $name);
        $if meta::method_kind($method) != meta::MethodKind.HIDDEN:
            $count++;
        $endif
    $endforeach
    $assert $count == 5;
    var $add = meta::reflect_method(Counter, "increment");
    $assert meta::method_kind($add) == meta::MethodKind.METHOD;
    $assert meta::method_name($add) == "add";
    $assert $Typefrom($add.type)::params[1].type == int::typeid;
    $assert $Typefrom($add.type)::returns == Counter*::typeid;
    $assert meta::method_name(meta::reflect_method(Counter, "reset")) == "reset";
    $assert meta::method_kind(meta::reflect_method(Counter, "read")) == meta::MethodKind.GETTER;
    $assert meta::method_kind(meta::reflect_method(Counter, "write")) == meta::MethodKind.SETTER;
    $assert meta::method_name(meta::reflect_method(Counter, "read")) == "total";
    $assert meta::validation_error(Overlap) != "";
    $assert meta::validation_error(Alias) != "";
    $assert meta::validation_error(Mismatch) != "";
    $assert meta::validation_error(BadGetter) != "";
    $assert meta::validation_error(BadSetter) != "";
    $assert meta::validation_error(BadArgument) != "";
    $assert meta::validation_error(UnsafeArgument) != "";
    $assert meta::validation_error(BadReturn) != "";
    $assert meta::validation_error(BadTags) != "";
}

struct Service meta::@Singleton("glint.service") { void* data; }
fn void? Service.init(&self, World* world) meta::@Constructor {}
fn void Service.destroy(&self) meta::@Destructor {}
fn int Service.read(&self) meta::@Get("data") => 42;
typedef Utility meta::@Singleton("glint.utility") = meta::Stateless;
fn void Utility.run(&self) meta::@Method {}

struct NoInit meta::@Singleton("glint.service") { int x; }
struct TwoInits meta::@Singleton("glint.service") { int x; }
fn void TwoInits.init(&self, World*) meta::@Constructor {}
fn void TwoInits.again(&self, World*) meta::@Constructor {}
struct WrongWorld meta::@Singleton("glint.service") { int x; }
fn void WrongWorld.init(&self, int) meta::@Constructor {}
struct WrongDestroy meta::@Singleton("glint.service") { int x; }
fn void WrongDestroy.init(&self, World*) meta::@Constructor {}
fn void WrongDestroy.destroy(self) meta::@Destructor {}
struct PublicInit meta::@Singleton("glint.service") { int x; }
fn void PublicInit.init(&self, World*) meta::@Constructor meta::@Method {}
typedef StaticInit meta::@Singleton("glint.utility") = meta::Stateless;
fn void StaticInit.init(&self, World*) meta::@Constructor {}
typedef BadPath meta::@Singleton("glint..utility") = meta::Stateless;
struct NotSingleton meta::@Component("Service") { int x; }
fn void NotSingleton.destroy(&self) meta::@Destructor {}

struct Point meta::@Value("Point") meta::@FieldConstructor(null) meta::@DefaultConstructor(null)
{
    float x, y;
}

macro Point.statics(Point* $unused = null) => meta::@statics(origin, point_dot);
fn Point origin() => { 0, 0 };
fn float point_dot(Point a, Point b) meta::@Name("dot") => a.x * b.x + a.y * b.y;
fn Point Point.plus(self, Point other) meta::@Method => { self.x + other.x, self.y + other.y };

struct Marker meta::@Value("Marker") meta::@FieldConstructor("new") meta::@DefaultConstructor("zero")
{
    Point position;
    void* hidden meta::@Ignore;
    uint id meta::@ReadOnly meta::@Name("number");
}

struct Implicit @feat(GLINT_ATTR_DEFAULTS) meta::@Value("Implicit") meta::@FieldConstructor meta::@DefaultConstructor
{
    int x;
}

struct ComponentCtor meta::@Component("Component") meta::@FieldConstructor(null) { int x; }
struct ResourceCtor meta::@Resource("Resource") meta::@DefaultConstructor(null) { int x; }
typedef SingletonCtor meta::@Singleton("glint.service") meta::@FieldConstructor(null) = meta::Stateless;
struct EmptyCtor meta::@Value("Empty") meta::@DefaultConstructor("") { int x; }
struct TruncatedCtor meta::@Value("Truncated") meta::@FieldConstructor("a\0b") { int x; }
struct InvalidCtor meta::@Value("Invalid") meta::@FieldConstructor(42) { int x; }
struct DuplicateCtor meta::@Value("Duplicate") meta::@FieldConstructor(null) meta::@DefaultConstructor("new") { int x; }
struct StaticCollision meta::@Value("Collision") meta::@DefaultConstructor("origin") { int x; }
macro StaticCollision.statics(StaticCollision* $unused = null) => meta::@statics(origin);

struct DuplicateStatic meta::@Value("DuplicateStatic") { int x; }
macro DuplicateStatic.statics(DuplicateStatic* $unused = null) => meta::@statics(other_origin, origin);
fn Point other_origin() meta::@Name("origin") => {};
struct Reserved meta::@Component("Reserved") { int x; }
macro Reserved.statics(Reserved* $unused = null) => meta::@statics(lookup);
fn int lookup() meta::@Name("get") => 0;
struct StaticPointer meta::@Value("StaticPointer") { int x; }
macro StaticPointer.statics(StaticPointer* $unused = null) => meta::@statics(bad);
fn void bad(void* ptr) {}
struct StaticSelf meta::@Resource("StaticSelf") { int x; }
macro StaticSelf.statics(StaticSelf* $unused = null) => meta::@statics(unsafe_self);
fn StaticSelf* unsafe_self() => null;
struct StaticRole meta::@Value("StaticRole") { int x; }
macro StaticRole.statics(StaticRole* $unused = null) => meta::@statics(mixed);
fn void mixed() meta::@Method {}
typedef StaticService meta::@Singleton("glint.utility") = meta::Stateless;
macro StaticService.statics(StaticService* $unused = null) => meta::@statics(origin);
struct DefaultInstance meta::@Value("DefaultInstance") { int x; }
fn void DefaultInstance.reset(&self, int value) meta::@Method meta::@ZeroDefaults { self.x = value; }

enum Mode { ONCE, REPEATING }

struct Example meta::@Component("Example")
{
    Point position;
    Mode mode;
    uint count meta::@ReadOnly meta::@Name("total");
    void* total meta::@Ignore;
}

struct Texture meta::@Resource("Texture")
{
    int width;
    bool ready;
}

fn void Texture.configure(&self, int width, bool ready) meta::@Method
{
    self.width = width;
    self.ready = ready;
}

// A deliberately broken fluent method: never expose its return as a new handle.
fn Texture* Texture.wrong_self(&self, int) meta::@Method => null;

struct Missing { int x; }
struct Conflict meta::@Value("A") meta::@Resource("B") { int x; }
struct Unnamed meta::@Component("") { int x; }
struct Truncated meta::@Component("Health\0Extra") { int x; }
struct EmptyField meta::@Value("EmptyField") { int x meta::@Name(""); }
struct Hidden meta::@Value("Hidden") { int x meta::@Ignore meta::@ReadOnly; }
struct Unsafe meta::@Value("Unsafe") { void* data; }
struct Nested meta::@Component("Nested") { Unsafe value; }

struct Duplicate meta::@Component("Duplicate")
{
    int count;
    int other meta::@Name("count");
}

struct Counter meta::@Component("Counter")
{
    int total meta::@Ignore;
}

fn int Counter.read(self) meta::@Get("total") => self.total;
fn void Counter.write(&self, int n) meta::@Set("total") { self.total = n; }
fn bool Counter.empty(self) meta::@Get("is_empty") => !self.total;
fn Counter* Counter.increment(&self, int n) meta::@Method meta::@Name("add")
{
    self.total += n;
    return self;
}
fn void Counter.reset(&self) meta::@Method { self.total = 0; }
fn void Counter.internal(&self, void* data) {}

struct Overlap meta::@Value("Overlap") { int total; }
fn int Overlap.read(self) meta::@Get("total") => self.total;

struct Alias meta::@Value("Alias") { int value; }
fn int Alias.read(self) meta::@Get("total") => self.value;
fn void Alias.reset(&self) meta::@Method meta::@Name("total") { self.value = 0; }

struct Mismatch meta::@Value("Mismatch") { int value; }
fn void Mismatch.write(&self, float n) meta::@Set("total") { self.value = (int)n; }
fn int Mismatch.read(self) meta::@Get("total") => self.value;

struct BadGetter meta::@Value("BadGetter") { int value; }
fn int BadGetter.read(self, int n) meta::@Get("total") => self.value + n;

struct BadSetter meta::@Value("BadSetter") { int value; }
fn void BadSetter.write(self, int n) meta::@Set("total") { self.value = n; }

struct BadArgument meta::@Value("BadArgument") { int value; }
fn void BadArgument.write(&self, void* data) meta::@Method {}

struct UnsafeArgument meta::@Value("UnsafeArgument") { int value; }
fn void UnsafeArgument.write(&self, Unsafe data) meta::@Method {}

struct BadReturn meta::@Value("BadReturn") { int value; }
fn int* BadReturn.read(&self) meta::@Method => &self.value;

struct BadTags meta::@Value("BadTags") { int value; }
fn int BadTags.read(self) meta::@Get("total") meta::@Method => self.value;
