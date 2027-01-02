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
    meta::validate(ComponentCtor);
    $assert meta::validation_error(ResourceCtor) == "ResourceCtor: constructors require @Value or @Component";
    $assert meta::validation_error(SingletonCtor) == "SingletonCtor: constructors require @Value or @Component";
    $assert meta::validation_error(EmptyCtor) != "";
    $assert meta::validation_error(BadReceiver) != "";
    $assert meta::validation_error(InvalidCtor) != "";
    $assert meta::validation_error(NamedCtor) != "";
    $assert meta::validation_error(DuplicateCtor) == "DuplicateCtor.init: duplicate constructor role";
    $assert meta::validation_error(DuplicateDefault) == "DuplicateDefault.init: duplicate constructor role";
    $assert meta::validation_error(StaticCollision) == "StaticCollision.make: 'new' is reserved for constructors";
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

fn void check_migration_roles()
{
    $assert meta::validation_error(DuplicateConstant) == "DuplicateConstant: invalid or duplicate constant name";
    $assert meta::validation_error(ScalarView) == "ScalarView.x: @View requires a writable @Value field on a component";
    $assert meta::validation_error(MissingRetain) == "MissingRetain: owning components require both @Retain and @Destructor";
    $assert meta::validation_error(BadLiveness) != "";
    $assert meta::validation_error(LateContext) ==
        "LateContext.tick: CallContext must precede public arguments on a method or static";
    $assert meta::validation_error(EarlyOptional) == "EarlyOptional.tick: required parameter after optional argument";
    $assert meta::validation_error(NullHandle) == "NullHandle.make_null: @ZeroDefaults cannot supply a null string or handle";
}

fn void check_component_hooks()
{
    $assert meta::validation_error(ValueHook) != "";
    $assert meta::validation_error(PublicHook) != "";
    $assert meta::validation_error(DualHook) != "";
    $assert meta::validation_error(WrongEntity) == "WrongEntity.attach: component hooks expect (&self, Entity)";
    $assert meta::validation_error(FallibleDetach) != "";
    $assert meta::validation_error(TwoHooks) == "TwoHooks.second: duplicate component lifecycle hook";
}

struct ValueHook meta::@Value("ValueHook") { int n; }
fn void ValueHook.attach(&self, Entity owner) meta::@OnAttach {}

struct PublicHook meta::@Component("test.PublicHook") { int n; }
fn void PublicHook.attach(&self, Entity owner) meta::@OnAttach meta::@Method {}

struct DualHook meta::@Component("test.DualHook") { int n; }
fn void DualHook.both(&self, Entity owner) meta::@OnAttach meta::@OnDetach {}

struct WrongEntity meta::@Component("test.WrongEntity") { int n; }
fn void WrongEntity.attach(&self, World* world) meta::@OnAttach {}

struct FallibleDetach meta::@Component("test.FallibleDetach") { int n; }
fn void? FallibleDetach.detach(&self, Entity owner) meta::@OnDetach {}

struct TwoHooks meta::@Component("test.TwoHooks") { int n; }
fn void TwoHooks.first(&self, Entity owner) meta::@OnDetach {}
fn void TwoHooks.second(&self, Entity owner) meta::@OnDetach {}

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

fn void check_objects()
{
    meta::validate(Device);
    $assert meta::validation_error(ObjectConstructor) == "ObjectConstructor: constructors require @Value or @Component";
    $assert meta::validation_error(TemporaryOwner) == "TemporaryOwner.child: unsupported return type Device*";
    $assert meta::validation_error(ObjectMethod) == "ObjectMethod.child: unsupported return type Device*";
    $assert meta::validation_error(ValuePointer) == "ValuePointer.child: unsupported return type Marker*";
    $assert meta::validation_error(ObjectCopy) == "ObjectCopy.child: unsupported return type Device";
}

fn void check_handles()
{
    meta::validate(Token);
    $assert meta::validation_error(Unchecked) == "Unchecked: @Handle requires @Alive";
    $assert meta::validation_error(BadCheck) != "";
    $assert meta::validation_error(OwnedToken) != "";
    $assert meta::validation_error(TokenCtor) == "TokenCtor: constructors require @Value or @Component";
    $assert meta::validation_error(ReservedProbe) == "ReservedProbe.probe: 'valid' is reserved for @Alive";
    $assert meta::validation_error(TokenField) != "";
    $assert meta::validation_error(TokenStatic) == "";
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

fn void check_results()
{
    meta::validate(Property);
    $assert meta::validation_error(Infallible) == "Infallible.read: @NilOn requires a fallible value result";
    $assert meta::validation_error(NoValue) == "NoValue.run: @NilOn requires a fallible value result";
    $assert meta::validation_error(VoidStatic) == "VoidStatic.finish: @NilOn requires a fallible value result";
    $assert meta::validation_error(NotFault) == "NotFault.find: @NilOn expects a fault";
    $assert meta::validation_error(VoidGetter) ==
        "VoidGetter.read: @Get expects only a receiver and must return a value";
    $assert meta::validation_error(FalliblePointer) == "FalliblePointer.read: unsupported return type void*";
}

struct Token meta::@Handle("fixture.Token") { void* data; }
fn bool Token.check(&self) meta::@Alive => self.data != null;
struct Unchecked meta::@Handle("Unchecked") { int id; }
struct BadCheck meta::@Handle("BadCheck") { int id; }
fn int BadCheck.check(self) meta::@Alive => self.id;
struct OwnedToken meta::@Handle("OwnedToken") { int id; }
fn bool OwnedToken.check(self) meta::@Alive => self.id > 0;
fn void OwnedToken.destroy(&self) meta::@Destructor {}
struct TokenCtor meta::@Handle("TokenCtor") meta::@DefaultConstructor { int id; }
fn bool TokenCtor.check(self) meta::@Alive => self.id > 0;
struct ReservedProbe meta::@Handle("ReservedProbe") { int id; }
fn bool ReservedProbe.check(self) meta::@Alive => self.id > 0;
fn bool ReservedProbe.probe(self) meta::@Method meta::@Name("valid") => true;
struct TokenField meta::@Value("TokenField") { Token token; }
struct TokenStatic meta::@Handle("TokenStatic") { int id; }
fn bool TokenStatic.check(self) meta::@Alive => self.id > 0;
macro TokenStatic.statics(TokenStatic* $unused = null) => meta::@statics(make_token);
fn TokenStatic make_token() => { 1 };

struct Device meta::@Object("fixture.Device") { char reserved; }
struct ObjectConstructor meta::@Object("fixture.Device") meta::@DefaultConstructor { char reserved; }

struct TemporaryOwner meta::@Singleton("fixture.owner") { Device device; }
fn void TemporaryOwner.init(&self, World*) meta::@Constructor {}
fn Device* TemporaryOwner.child(self) meta::@Get("device") => null;

struct ObjectMethod meta::@Singleton("fixture.owner") { Device device; }
fn void ObjectMethod.init(&self, World*) meta::@Constructor {}
fn Device* ObjectMethod.child(&self) meta::@Method => &self.device;

struct ValuePointer meta::@Singleton("fixture.owner") { Marker marker; }
fn void ValuePointer.init(&self, World*) meta::@Constructor {}
fn Marker* ValuePointer.child(&self) meta::@Get("marker") => &self.marker;

struct ObjectCopy meta::@Singleton("fixture.owner") { Device device; }
fn void ObjectCopy.init(&self, World*) meta::@Constructor {}
fn Device ObjectCopy.child(&self) meta::@Get("device") => self.device;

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

struct Point meta::@Value("Point") meta::@FieldConstructor meta::@DefaultConstructor
{
    float x, y;
}

macro Point.statics(Point* $unused = null) => meta::@statics(origin, point_dot);
fn Point origin() => { 0, 0 };
fn float point_dot(Point a, Point b) meta::@Name("dot") => a.x * b.x + a.y * b.y;
fn Point Point.plus(self, Point other) meta::@Method => { self.x + other.x, self.y + other.y };

faultdef ZERO_LENGTH, INVALID_LENGTH;

fn Point? Point.rescale(self, float length) meta::@Method meta::@NilOn(ZERO_LENGTH)
{
    if (length == 0)
    {
        return ZERO_LENGTH~;
    }
    if (length < 0)
    {
        return INVALID_LENGTH~;
    }

    return { self.x / length, self.y / length };
}

fn float? Point.first(self) meta::@Get("first") => self.x;

struct Marker meta::@Value("Marker") meta::@FieldConstructor meta::@DefaultConstructor
{
    Point position;
    void* hidden meta::@Ignore;
    uint id meta::@ReadOnly meta::@Name("number");
}

struct ComponentCtor meta::@Component("Component") meta::@FieldConstructor
{
    int x;
}

fn void ComponentCtor.init(&self) meta::@DefaultConstructor
{
    self.x = 1;
}

struct ResourceCtor meta::@Resource("Resource") meta::@DefaultConstructor
{
    int x;
}

typedef SingletonCtor meta::@Singleton("glint.service") meta::@FieldConstructor = meta::Stateless;

struct EmptyCtor meta::@Value("Empty") meta::@FieldConstructor
{
    int x meta::@Ignore;
}

struct BadReceiver meta::@Value("BadReceiver")
{
    int x;
}

fn void BadReceiver.init(self) meta::@DefaultConstructor {}

struct InvalidCtor meta::@Value("Invalid")
{
    int x;
}

fn void InvalidCtor.init(&self) meta::@Constructor {}

struct NamedCtor meta::@Value("Named")
{
    int x;
}

fn void NamedCtor.init(&self) meta::@DefaultConstructor meta::@Name("zero") {}

struct DuplicateCtor meta::@Value("Duplicate") meta::@FieldConstructor
{
    int x;
}

fn void DuplicateCtor.init(&self, int x) meta::@Constructor {}

struct DuplicateDefault meta::@Value("Duplicate") meta::@DefaultConstructor
{
    int x;
}

fn void DuplicateDefault.init(&self) meta::@DefaultConstructor {}

struct StaticCollision meta::@Value("Collision") meta::@DefaultConstructor
{
    int x;
}

macro StaticCollision.statics(StaticCollision* $unused = null) => meta::@statics(make);

fn Point make() meta::@Name("new") => {};

struct DuplicateStatic meta::@Value("DuplicateStatic") { int x; }
macro DuplicateStatic.statics(DuplicateStatic* $unused = null) => meta::@statics(other_origin, origin);
fn Point other_origin() meta::@Name("origin") => {};
struct Reserved meta::@Component("Reserved") { int x; }
macro Reserved.statics(Reserved* $unused = null) => meta::@statics(lookup);
fn int lookup() meta::@Name("get") => 0;
struct StaticPointer meta::@Value("StaticPointer") { int x; }
macro StaticPointer.statics(StaticPointer* $unused = null) => meta::@statics(bad);
fn void bad(void* ptr) {}
struct DuplicateConstant meta::@Value("DuplicateConstant") { int x; }
const DuplicateConstant ITEM = { 1 };
macro DuplicateConstant.constants(DuplicateConstant* $unused = null) => { { "a", &ITEM }, { "a", &ITEM } };

struct ScalarView meta::@Component("ScalarView") { int x meta::@View; }
struct MissingRetain meta::@Component("MissingRetain") { int x; }
fn void MissingRetain.release(&self) meta::@Destructor {}
struct BadLiveness meta::@Resource("BadLiveness") { int x; }
fn int BadLiveness.alive(&self) meta::@Alive => self.x;

struct LateContext meta::@Component("LateContext") { int x; }
fn int LateContext.tick(self, int dt, CallContext ctx) meta::@Method => dt;
struct EarlyOptional meta::@Component("EarlyOptional") { int x; }
fn int EarlyOptional.tick(self, OptionalArg{int} dt, int offset) meta::@Method => offset;
struct NullHandle meta::@Value("NullHandle") { int x; }
macro NullHandle.statics(NullHandle* $unused = null) => meta::@statics(make_null);
fn int make_null(Texture image) meta::@ZeroDefaults => 0;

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

struct Property meta::@Value("Property")
{
    int value;
}

fn int? Property.read(self) meta::@Get("total") => self.value;

fn void Property.write(&self, int n) meta::@Set("total")
{
    self.value = n;
}

struct Infallible meta::@Value("Infallible")
{
    int x;
}

fn int Infallible.read(self) meta::@Method meta::@NilOn(meta::NIL) => self.x;

struct NoValue meta::@Value("NoValue")
{
    int x;
}

fn void? NoValue.run(self) meta::@Method meta::@NilOn(meta::NIL) {}

struct VoidStatic meta::@Value("VoidStatic")
{
    int x;
}

macro VoidStatic.statics(VoidStatic* $unused = null) => meta::@statics(finish);

fn void finish() meta::@NilOn(meta::NIL) {}

struct NotFault meta::@Value("NotFault")
{
    int x;
}

fn int? NotFault.find(self) meta::@Method meta::@NilOn(1) => self.x;

struct VoidGetter meta::@Value("VoidGetter")
{
    int x;
}

fn void? VoidGetter.read(self) meta::@Get("total") {}

struct FalliblePointer meta::@Value("FalliblePointer")
{
    int x;
}

fn void*? FalliblePointer.read(self) meta::@Method => null;
