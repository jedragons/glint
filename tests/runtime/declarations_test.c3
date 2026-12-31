module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::meta, glint::tests::allocator;
import std::io;

fn int run(int argc, char** argv) @export("gtest_declarations_run")
{
    if (catch run_tests())
    {
        return 1;
    }

    return 0;
}

fn void? run_tests() @local
{
    standalone_binding()!;
    reflection_fixture()!;
    method_references()!;
    duplicate_declarations()!;
    bind_errors()!;
    nested_bind()!;
    allocation_failures()!;
}

fn void? standalone_binding() @local
{
    Registry registry = { .allocator = mem };
    defer registry.free();
    check(registry.resolve(), "empty registry")!;

    Probe probe;
    ModuleBinding provider = binding("types", &bind_types, &probe);
    ModuleBinding shapes = binding("shapes", &bind_shapes, &probe);
    shapes.descriptor.import_deps = &on_import;
    shapes.descriptor.load = &on_run;
    shapes.descriptor.start = &on_run;
    shapes.descriptor.update = &on_run;
    shapes.descriptor.render = &on_run;
    shapes.descriptor.unload = &on_unload;

    check(registry.bind(&shapes), "collect shapes without dependencies")!;
    check(registry.count == 2 && !registry.find(meta::describe(Vector)), "only local types")!;
    check(!registry.resolve() && registry.error.contains("shapes.Transform.position") &&
        registry.error.contains("fixture_vector"), "diagnose missing field type")!;
    check(!probe.binds && !probe.runtime_calls && !constructions, "no import or initialization")!;

    check(registry.bind(&provider) && registry.resolve() && !registry.error.len, "retry after adding provider")!;
    check_order(&registry)!;
    check(!registry.bind(&provider) && probe.binds == 1, "reject repeat before hook")!;

    Registry reverse = { .allocator = mem };
    defer reverse.free();
    check(reverse.bind(&provider) && reverse.resolve(), "provider has no missing dependencies")!;
    check(reverse.bind(&shapes) && reverse.resolve(), "reverse order")!;
    check_order(&reverse)!;
    check(probe.binds == 2 && !probe.runtime_calls && !constructions, "only bind once per registry")!;
}

fn void? check_order(Registry* registry) @local
{
    Declaration[] entries = registry.entries();
    check(entries.len == 3, "three declarations")!;
    check(entries[0].name == "Transform" && entries[1].name == "Vec2" && entries[2].name == "Window",
        "sort by copied public names")!;
    Field* position = entries[0].type.field("position");
    check(position && registry.find(position.type) == &entries[1] && entries[1].module_name == "types",
        "resolve field by descriptor identity")!;
    check(entries[2].type == meta::describe(Window) && entries[2].global_name == "window" &&
        entries[2].module_name == "shapes", "singleton names")!;
}

fn void? method_references() @local
{
    TypeDesc mode = { .name = "NativeMode", .kind = ENUM };
    TypeDesc image = { .name = "NativeImage", .kind = RESOURCE };
    Parameter[1] params = { { .name = "mode", .type = &mode } };
    Method[1] methods = { { .name = "load", .kind = STATIC, .parameters = params[..], .result = &image } };
    TypeDesc loader = { .name = "Loader", .kind = VALUE, .methods = methods[..] };
    Declaration entry = { .name = "Loader", .type = &loader };
    ModuleBinding assets = binding("assets", &bind_entry, &entry);
    Registry registry = { .allocator = mem };
    defer registry.free();

    check(registry.bind(&assets), "collect method without providers")!;
    check(!registry.resolve() && registry.error.contains("assets.Loader.load.mode") &&
        registry.error.contains("NativeMode"), "missing parameter type")!;

    entry = { .name = "Mode", .type = &mode };
    ModuleBinding modes = binding("modes", &bind_entry, &entry);
    check(registry.bind(&modes), "provide enum")!;
    check(!registry.resolve() && registry.error.contains("assets.Loader.load") &&
        registry.error.contains("NativeImage"), "missing result type")!;

    entry = { .name = "Image", .type = &image };
    ModuleBinding images = binding("images", &bind_entry, &entry);
    check(registry.bind(&images) && registry.resolve(), "resolve signature")!;
}

fn void? duplicate_declarations() @local
{
    TypeDesc service = { .name = "fixture.service", .kind = SINGLETON };
    Declaration[] conflicts = {
        { .name = "Window", .type = &service },
        { .name = "Service", .type = &service, .global_name = "window" },
        { .name = "window", .type = &service },
        { .name = "Service", .type = meta::describe(Window) },
    };

    foreach (&entry : conflicts)
    {
        Registry registry = { .allocator = mem };
        defer registry.free();
        ModuleBinding shapes = binding("shapes", &bind_shapes);
        ModuleBinding other = binding("other", &bind_entry, entry);
        check(registry.bind(&shapes) && registry.bind(&other), "collection precedes duplicate checks")!;
        check(!registry.resolve() && registry.error.contains("shapes.Window") &&
            registry.error.contains("other.") && registry.error.contains("duplicate"),
            "report both owners before checking missing types")!;
    }
}

fn void? bind_errors() @local
{
    Registry registry = { .allocator = mem };
    defer registry.free();
    Probe probe;
    ModuleBinding provider = binding("types", null, &probe);
    provider.descriptor.import_deps = &on_import;
    check(registry.bind(&provider) && !probe.runtime_calls, "absent hook is a no-op")!;

    provider.bind = &bind_types;
    provider.descriptor.abi_version -= 1;
    check(!registry.bind(&provider), "reject old ABI")!;
    provider.descriptor.abi_version = runtime::ABI_VERSION;
    provider.descriptor.struct_size -= 1;
    check(!registry.bind(&provider) && !probe.binds, "reject truncated descriptor")!;
    provider.descriptor.struct_size = runtime::Module::size;
    check(registry.bind(&provider), "valid descriptor")!;

    char[6] name = "extra";
    ModuleBinding extra = binding((ZString)&name, &bind_partial);
    check(!registry.bind(&extra) && registry.count == 1 && registry.error.contains("extra"),
        "failed hook rolls back only its additions")!;
    extra.descriptor.user = &probe;
    check(!registry.bind(&extra) && registry.count == 1 && registry.error.contains("global"),
        "ignored declaration error still aborts bind")!;
    extra.bind = &bind_shapes;
    check(registry.bind(&extra), "retry hook")!;
    name[0] = 'X';
    check(registry.resolve() && registry.entries()[0].module_name == "extra", "copy owner name")!;
}

fn void? nested_bind() @local
{
    Registry registry = { .allocator = mem };
    defer registry.free();
    ModuleBinding outer = binding("outer", &try_nested_operations, &registry);
    check(registry.bind(&outer) && registry.resolve() && registry.count == 1,
        "a hook cannot bind, resolve or free the active registry")!;
}

fn void? allocation_failures() @local
{
    // More than one storage block so the failure sweep includes resizing an existing allocation.
    TypeDesc[16] types;
    ModuleBinding batch = binding("batch", &bind_batch, &types);
    usz attempts;
    for (usz failure = 0; failure <= attempts; failure += 1)
    {
        Allocations counters = { .fail_at = failure };
        Allocator* handle = allocator::new_test_allocator(&counters);
        Registry registry = { .allocator = *handle };
        bool success = registry.bind(&batch);
        if (!failure)
        {
            attempts = counters.calls;
        }

        bool empty = registry.count == 0;
        bool retry = success || registry.bind(&batch);
        bool complete = retry && registry.resolve() && registry.count == types.len &&
            registry.entries()[0].name == "A" && registry.entries()[^1].name == "P";
        registry.free();
        check(allocator::free_test_allocator(handle) == 0, "release all allocations")!;
        check(success == (failure == 0), "only injected failures abort")!;
        check((success || empty) && complete, "no partial declarations and retry succeeds")!;
    }
}

fn ModuleBinding binding(ZString name, ModuleBind hook, void* user = null) @local
{
    return {
        .descriptor = {
            .abi_version = runtime::ABI_VERSION,
            .struct_size = runtime::Module::size,
            .name = name,
            .user = user,
        },
        .bind = hook,
    };
}

fn bool bind_shapes(Binder* binder, void* user) @local
{
    return binder.declare_type("Window", meta::describe(Window), "window") &&
        binder.declare_type("Transform", meta::describe(Transform));
}

fn bool bind_entry(Binder* binder, void* user) @local
{
    Declaration* entry = user;
    return binder.declare_type(entry.name, entry.type, entry.global_name);
}

fn bool bind_types(Binder* binder, void* user) @local
{
    Probe* probe = user;
    probe.binds += 1;
    char[5] name = "Vec2";
    bool ok = binder.declare_type((ZString)&name, meta::describe(Vector));
    name[0] = 'X';
    return ok;
}

fn bool bind_partial(Binder* binder, void* user) @local
{
    if (!binder.declare_type("Partial", meta::describe(Vector)) || !user)
    {
        return false;
    }

    binder.declare_type("Invalid", meta::describe(Vector), "instance");
    return true;
}

fn bool try_nested_operations(Binder* binder, void* user) @local
{
    Registry* registry = user;
    ModuleBinding nested = binding("nested", null);
    if (registry.bind(&nested) || registry.resolve())
    {
        return false;
    }

    registry.free();
    return binder.declare_type("Vec2", meta::describe(Vector));
}

fn bool bind_batch(Binder* binder, void* user) @local
{
    TypeDesc[16]* types = user;
    foreach (i, &type : *types)
    {
        *type = { .name = "BatchItem", .kind = VALUE };
        char[2] name = { (char)('P' - i), 0 };
        if (!binder.declare_type((ZString)&name, type))
        {
            return false;
        }
    }

    return true;
}

struct Probe
{
    uint binds;
    uint runtime_calls;
}

fn bool on_import(Modules* modules, World* world, void* user) @local
{
    on_unload(world, user);
    return false;
}

fn bool on_run(World* world, void* user, char* error, usz size) @local
{
    on_unload(world, user);
    return false;
}

fn void on_unload(World* world, void* user) @local
{
    Probe* probe = user;
    probe.runtime_calls += 1;
}

struct Transform meta::@Component("fixture_transform")
{
    Vector position;
}

struct Vector meta::@Value("fixture_vector")
{
    float x, y;
}

fn Vector Vector.plus(self, Vector other) meta::@Method => { self.x + other.x, self.y + other.y };

uint constructions @local;

struct Window meta::@Singleton("fixture.window")
{
    int width;
}

fn void Window.init(&self, World* world) meta::@Constructor
{
    constructions += 1;
}

fn int Window.width_pixels(&self) meta::@Get("width") => self.width;

faultdef FAILED;

fn void? check(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("declarations: %s", message);
        return FAILED~;
    }
}
