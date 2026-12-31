#include "../core/test_allocator.h"

#include <glint/runtime/declarations.h>
#include <glint/unit/unit.h>

#include <string.h>

extern gmod_Module gtest_decl_shapes(void);
extern const gmeta_TypeDesc* gtest_decl_vector(void);
extern bool gtest_decl_reverse(galloc_Allocator* alloc, const gmod_Module* provider);

typedef struct gdecl__Probe {
    size_t binds;
    size_t runtime_calls;
    gmod_Module dependency;
} gdecl__Probe;

static void gdecl__test_free(void* user);
static bool gdecl__test_declare(gdecl_Binder* binder, void* user);
static bool gdecl__test_types(gdecl_Binder* binder, void* user);
static bool gdecl__test_import(gmod_Modules* modules, gecs_World* world, void* user);
static bool gdecl__test_run(gecs_World* world, void* user, char* error, size_t size);
static void gdecl__test_unload(gecs_World* world, void* user);
static bool gdecl__test_fail(gdecl_Binder* binder, void* user);

GUNIT_TEST(standalone_binding,
    galloc_Allocator* alloc = galloc_malloc_allocator();
    gdecl_Registry* registry = gdecl_Registry_new(alloc);
    gunit_assert("empty registry", registry != NULL && gdecl_Registry_resolve(registry));
    gunit_defer(gdecl__test_free, registry);

    gdecl__Probe probe = {0};
    probe.dependency = (gmod_Module){GMOD_INIT, .name = "types", .user = &probe, .bind = gdecl__test_types};
    gmod_Module shapes = gtest_decl_shapes();
    gunit_assert("C3 module layout and version", shapes.abi_version == GMOD_ABI_VERSION &&
        shapes.struct_size == sizeof(gmod_Module) && shapes.bind != NULL && shapes.can_unload == NULL);
    shapes.user = &probe;
    shapes.import = gdecl__test_import;
    shapes.load = gdecl__test_run;
    shapes.start = gdecl__test_run;
    shapes.update = gdecl__test_run;
    shapes.render = gdecl__test_run;
    shapes.unload = gdecl__test_unload;
    gunit_assert("bind shapes without types", gdecl_Registry_bind(registry, &shapes));
    gunit_assert("only local declarations", gdecl_Registry_count(registry) == 2 &&
        gdecl_Registry_find(registry, gtest_decl_vector()) == NULL);
    gunit_assert("resolve reports the referencing member", !gdecl_Registry_resolve(registry) &&
        strstr(gdecl_Registry_error(registry), "shapes.Transform.position") != NULL &&
        strstr(gdecl_Registry_error(registry), "fixture_vector") != NULL);
    gunit_assert("no import, dependency bind or lifecycle", probe.binds == 0 && probe.runtime_calls == 0);

    gunit_assert("supply missing module and retry", gdecl_Registry_bind(registry, &probe.dependency) &&
        gdecl_Registry_resolve(registry) && gdecl_Registry_error(registry)[0] == '\0');
    gunit_assert("three declarations", gdecl_Registry_count(registry) == 3 && gdecl_Registry_at(registry, 3) == NULL);
    const gdecl_Declaration* transform = gdecl_Registry_at(registry, 0);
    const gdecl_Declaration* vector = gdecl_Registry_at(registry, 1);
    const gdecl_Declaration* window = gdecl_Registry_at(registry, 2);
    gunit_assert("public names in order", strcmp(transform->name, "Transform") == 0 &&
        strcmp(vector->name, "Vec2") == 0 && strcmp(window->name, "Window") == 0);
    const gmeta_Field* position = gmeta_TypeDesc_field(transform->type, "position");
    gunit_assert("field resolves by descriptor",
        position != NULL && gdecl_Registry_find(registry, position->type) == vector);
    gunit_assert("singleton names", strcmp(window->type->name, "fixture.window") == 0 &&
        strcmp(window->global_name, "window") == 0 && strcmp(window->module_name, "shapes") == 0);
    gunit_assert("reject repeat before hook", !gdecl_Registry_bind(registry, &probe.dependency) && probe.binds == 1);
    gunit_assert("fresh C3 registry, reverse order, no construction", gtest_decl_reverse(alloc, &probe.dependency));
    gunit_assert("one provider invocation per registry", probe.binds == 2 && probe.runtime_calls == 0);
)

GUNIT_TEST(method_references,
    const gmeta_TypeDesc mode = {.name = "NativeMode", .kind = GMETA_ENUM};
    const gmeta_TypeDesc image = {.name = "NativeImage", .kind = GMETA_RESOURCE};
    const gmeta_Parameter param = {.name = "mode", .type = &mode};
    const gmeta_Method load = {
        .name = "load", .kind = GMETA_STATIC, .parameters = &param, .parameter_count = 1, .result = &image,
    };
    const gmeta_TypeDesc loader = {.name = "Loader", .kind = GMETA_VALUE, .methods = &load, .method_count = 1};
    gdecl_Declaration entry = {.name = "Loader", .type = &loader};
    gmod_Module module = {GMOD_INIT, .name = "assets", .user = &entry, .bind = gdecl__test_declare};
    gdecl_Registry* registry = gdecl_Registry_new(galloc_malloc_allocator());
    gunit_defer(gdecl__test_free, registry);
    gunit_assert("method without provider", gdecl_Registry_bind(registry, &module));
    gunit_assert("missing parameter type", !gdecl_Registry_resolve(registry) &&
        strstr(gdecl_Registry_error(registry), "assets.Loader.load.mode") != NULL &&
        strstr(gdecl_Registry_error(registry), "NativeMode") != NULL);

    module.name = "modes";
    entry = (gdecl_Declaration){.name = "Mode", .type = &mode};
    gunit_assert("provide enum", gdecl_Registry_bind(registry, &module));
    gunit_assert("missing result type", !gdecl_Registry_resolve(registry) &&
        strstr(gdecl_Registry_error(registry), "assets.Loader.load") != NULL &&
        strstr(gdecl_Registry_error(registry), "NativeImage") != NULL);
    module.name = "images";
    entry = (gdecl_Declaration){.name = "Image", .type = &image};
    gunit_assert("resolve signature", gdecl_Registry_bind(registry, &module) && gdecl_Registry_resolve(registry));
)

GUNIT_TEST(duplicate_declarations,
    gdecl_Registry* registry = NULL;
    const gmeta_TypeDesc service = {.name = "fixture.service", .kind = GMETA_SINGLETON};
    gdecl_Declaration entry = {.name = "Service", .type = &service};
    gmod_Module module = {GMOD_INIT, .name = "other", .user = &entry, .bind = gdecl__test_declare};
    GUNIT_SETUP({
        registry = gdecl_Registry_new(galloc_malloc_allocator());
        gunit_defer(gdecl__test_free, registry);
        gmod_Module shapes = gtest_decl_shapes();
        gunit_assert("collect shapes", gdecl_Registry_bind(registry, &shapes));
    })
    GUNIT_SECTION("public type", { entry.name = "Window"; })
    GUNIT_SECTION("public global", { entry.global_name = "window"; })
    GUNIT_SECTION("type shadows global", { entry.name = "window"; })
    GUNIT_SECTION("same descriptor with another name", { entry.type = gdecl_Registry_at(registry, 0)->type; })
    if (registry != NULL) {
        gunit_assert("collection precedes duplicate checks", gdecl_Registry_bind(registry, &module));
        gunit_assert("report both owners before checking missing types", !gdecl_Registry_resolve(registry) &&
            strstr(gdecl_Registry_error(registry), "shapes.Window") != NULL &&
            strstr(gdecl_Registry_error(registry), "other.") != NULL &&
            strstr(gdecl_Registry_error(registry), "duplicate") != NULL);
    }
)

GUNIT_TEST(bind_errors,
    gdecl_Registry* registry = gdecl_Registry_new(galloc_malloc_allocator());
    gunit_defer(gdecl__test_free, registry);
    gdecl__Probe probe = {0};
    gmod_Module module = {GMOD_INIT, .name = "types", .user = &probe, .import = gdecl__test_import};
    gunit_assert("absent hook is a no-op", gdecl_Registry_bind(registry, &module) && probe.runtime_calls == 0);
    module.bind = gdecl__test_types;
    module.abi_version -= 1;
    gunit_assert("reject old ABI", !gdecl_Registry_bind(registry, &module));
    module.abi_version = GMOD_ABI_VERSION;
    module.struct_size = offsetof(gmod_Module, bind);
    gunit_assert("reject truncated descriptor", !gdecl_Registry_bind(registry, &module) && probe.binds == 0);
    module.struct_size = sizeof(module);
    gunit_assert("valid module", gdecl_Registry_bind(registry, &module));

    char name[] = "extra";
    gmod_Module extra = {GMOD_INIT, .name = name, .bind = gdecl__test_fail};
    gunit_assert("failed hook rolls back only its own additions", !gdecl_Registry_bind(registry, &extra) &&
        gdecl_Registry_count(registry) == 1 && strstr(gdecl_Registry_error(registry), "extra") != NULL);
    extra.user = &probe;
    gunit_assert("ignored declaration failure still aborts bind", !gdecl_Registry_bind(registry, &extra) &&
        gdecl_Registry_count(registry) == 1 && strstr(gdecl_Registry_error(registry), "global") != NULL);
    extra.bind = gtest_decl_shapes().bind;
    gunit_assert("retry hook", gdecl_Registry_bind(registry, &extra));
    name[0] = 'X';
    gunit_assert("earlier declaration retained and module name copied", gdecl_Registry_resolve(registry) &&
        strcmp(gdecl_Registry_at(registry, 0)->module_name, "extra") == 0);
)

GUNIT_TEST(registry_allocation_failures,
    gmod_Module shapes = gtest_decl_shapes();
    size_t attempts = 0;
    for (size_t failure = 0; failure <= attempts; failure++) {
        gtest_Allocations counters = {.fail_at = failure};
        galloc_Allocator* alloc = gtest_allocator_new(&counters);
        gdecl_Registry* registry = gdecl_Registry_new(alloc);
        bool success = registry != NULL && gdecl_Registry_bind(registry, &shapes);
        if (failure == 0) {
            attempts = counters.calls;
        }

        bool empty = registry == NULL || gdecl_Registry_count(registry) == 0;
        bool retry = registry == NULL || success || gdecl_Registry_bind(registry, &shapes);
        gdecl_Registry_free(registry);
        gunit_assert("all allocations released", gtest_allocator_free(alloc) == 0);
        gunit_assert("only injected failures abort", success == (failure == 0));
        gunit_assert("failure leaves no partial declarations and permits retry", success || (empty && retry));
    }
)

gunit_main();

static void gdecl__test_free(void* user) {
    gdecl_Registry_free(user);
}

static bool gdecl__test_declare(gdecl_Binder* binder, void* user) {
    const gdecl_Declaration* entry = user;
    return gdecl_declare(binder, entry->name, entry->type, entry->global_name);
}

static bool gdecl__test_types(gdecl_Binder* binder, void* user) {
    gdecl__Probe* probe = user;
    probe->binds += 1;
    char name[] = "Vec2";
    bool ok = gdecl_declare(binder, name, gtest_decl_vector(), NULL);
    name[0] = 'X';
    return ok;
}

static bool gdecl__test_import(gmod_Modules* modules, gecs_World* world, void* user) {
    gdecl__Probe* probe = user;
    probe->runtime_calls += 1;
    return gmod_Modules_import(glint_allocator(world), modules, probe->dependency);
}

static bool gdecl__test_run(gecs_World* world, void* user, char* error, size_t size) {
    gdecl__test_unload(world, user);
    return false;
}

static void gdecl__test_unload(gecs_World* world, void* user) {
    gdecl__Probe* probe = user;
    probe->runtime_calls += 1;
}

static bool gdecl__test_fail(gdecl_Binder* binder, void* user) {
    if (!gdecl_declare(binder, "Partial", gtest_decl_vector(), NULL)) {
        return false;
    }
    if (user == NULL) {
        return false;
    }

    gdecl_declare(binder, "Invalid", gtest_decl_vector(), "instance");
    return true;
}
