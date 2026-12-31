module glint::tests::declarations;
import glint::ecs, glint::runtime, glint::meta;

fn runtime::Module shapes_module() @export("gtest_decl_shapes")
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = runtime::Module::size,
        .name = "shapes",
        .bind = &bind_shapes,
    };
}

fn TypeDesc* vector_descriptor() @export("gtest_decl_vector") => meta::describe(Vector);

fn bool test_reverse(Allocator* alloc, runtime::Module* provider) @export("gtest_decl_reverse")
{
    runtime::Registry* registry = runtime::new_registry(alloc);
    if (!registry)
    {
        return false;
    }

    defer runtime::free_registry(registry);

    if (!runtime::bind_module(registry, provider) || !runtime::resolve_declarations(registry))
    {
        return false;
    }

    runtime::Module shapes = shapes_module();
    if (!runtime::bind_module(registry, &shapes) || !runtime::resolve_declarations(registry))
    {
        return false;
    }
    if (runtime::declaration_count(registry) != 3 || runtime::registry_error(registry) != "")
    {
        return false;
    }

    runtime::Declaration* vector = runtime::find_declaration(registry, meta::describe(Vector));
    runtime::Declaration* window = runtime::declaration_at(registry, 2);
    return runtime::declaration_at(registry, 0).name == "Transform" &&
        vector == runtime::declaration_at(registry, 1) && vector.name == "Vec2" && vector.module_name == "types" &&
        window.type == meta::describe(Window) && window.name == "Window" && window.global_name == "window" &&
        constructions == 0;
}

fn bool bind_shapes(runtime::Binder* binder, void* user) @local
{
    return runtime::declare_type(binder, "Window", meta::describe(Window), "window") &&
        runtime::declare_type(binder, "Transform", meta::describe(Transform));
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
