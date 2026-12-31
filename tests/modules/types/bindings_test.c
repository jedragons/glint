#include "../script/luau_test.h"

#include <glint/core/alloc.h>
#include <glint/modules/types/bindings.h>
#include <glint/unit/unit.h>

#include <lua.h>
#include <lualib.h>

typedef struct gtypes__TestContext {
    galloc_Allocator* alloc;
    lua_State* lua;
} gtypes__TestContext;

static bool gtypes__test_create(gtypes__TestContext* context);
static void gtypes__test_free(void* user);
static bool gtypes__test_run(gtypes__TestContext* context, const char* source);

GUNIT_TEST(vector_arithmetic,
    gtypes__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gtypes__test_free, &context);
        gunit_assert("bind vector type", gtypes__test_create(&context));
        const char* source =
            "left = Vec2.new(6, 8)\n"
            "right = Vec2.new(2, 4)\n";
        gunit_assert("create vector operands", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("adds corresponding components", {
        const char* source =
            "local sum = left + right\n"
            "assert(sum.x == 8)\n"
            "assert(sum.y == 12)\n";
        gunit_assert("add vectors", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("subtracts corresponding components", {
        const char* source =
            "local difference = left - right\n"
            "assert(difference.x == 4)\n"
            "assert(difference.y == 4)\n";
        gunit_assert("subtract vectors", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("multiplies corresponding components", {
        const char* source =
            "local product = left * right\n"
            "assert(product.x == 12)\n"
            "assert(product.y == 32)\n";
        gunit_assert("multiply vectors", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("divides corresponding components", {
        const char* source =
            "local quotient = left / right\n"
            "assert(quotient.x == 3)\n"
            "assert(quotient.y == 2)\n";
        gunit_assert("divide vectors", gtypes__test_run(&context, source));
    })
)

GUNIT_TEST(vector_values,
    gtypes__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gtypes__test_free, &context);
        gunit_assert("bind vector type", gtypes__test_create(&context));
    })

    GUNIT_SECTION("starts at the origin without constructor arguments", {
        const char* source =
            "local vector = Vec2.new()\n"
            "assert(vector.x == 0)\n"
            "assert(vector.y == 0)\n";
        gunit_assert("construct a default vector", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("calls static functions without a receiver", {
        const char* source =
            "local dot = Vec2.dot\n"
            "local a = Vec2.new(nil, 4)\n"
            "local b = Vec2.new(3)\n"
            "assert(a.x == 0 and b.y == 0 and dot(a, b) == 0)\n"
            "assert(dot(a + b, Vec2.new(2, 3)) == 18)\n"
            "assert(Vec2.zero():length() == 0 and a.dot == nil)\n"
            "assert(Vec2.default == nil and a.new == nil and a.zero == nil)\n"
            "assert(not pcall(dot, a) and not pcall(dot, a, b, b))\n"
            "assert(not pcall(dot, false, a) and not pcall(Vec2.new, false))\n"
            "assert(not pcall(Vec2.new, '1'))\n"
            "local ok, err = pcall(Vec2.new, 1, 2, 3)\n"
            "assert(not ok and string.find(err, 'Vec2.new expects at most 2 arguments', 1, true))\n"
            "local proxy = setmetatable({x = 2}, {__index = function() error('unexpected read') end})\n"
            "assert(dot(proxy, b) == 6)\n"
            "assert(not pcall(function() return Vec2:dot(a, b) end))\n"
            "assert(not pcall(Vec2.zero, 1))\n";
        gunit_assert("vector type table", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("allows a component to be reassigned", {
        const char* source =
            "local vector = Vec2.new(6, 8)\n"
            "vector.x = 7\n"
            "assert(vector.x == 7)\n";
        gunit_assert("change the x component", gtypes__test_run(&context, source));
    })
)

GUNIT_TEST(vector_methods,
    gtypes__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gtypes__test_free, &context);
        gunit_assert("bind vector type", gtypes__test_create(&context));
        const char* source =
            "vector = Vec2.new(6, 8)\n"
            "zero = Vec2.new()\n";
        gunit_assert("create vectors", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("scales a copy", {
        const char* source =
            "local scaled = vector:scale(0.5)\n"
            "assert(scaled.x == 3)\n"
            "assert(scaled.y == 4)\n"
            "assert(vector.x == 6)\n";
        gunit_assert("scale a vector without changing it", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("returns the length", {
        const char* source =
            "assert(vector:length() == 10)\n"
            "assert(zero:length() == 0)\n";
        gunit_assert("measure vector length", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("normalizes a nonzero vector into a copy", {
        const char* source =
            "local unit = vector:normalize()\n"
            "assert(math.abs(unit.x - 0.6) < 1e-6)\n"
            "assert(math.abs(unit.y - 0.8) < 1e-6)\n"
            "assert(math.abs(unit:length() - 1) < 1e-6)\n"
            "assert(vector.x == 6)\n"
            "assert(vector.y == 8)\n";
        gunit_assert("normalize a vector without changing it", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("cannot normalize a zero vector", {
        gunit_assert("zero has no unit vector", gtypes__test_run(&context, "assert(zero:normalize() == nil)"));
    })
)

GUNIT_TEST(rectangle_construction,
    gtypes__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gtypes__test_free, &context);
        gunit_assert("bind rectangle type", gtypes__test_create(&context));
    })

    GUNIT_SECTION("defaults to zero position and size", {
        const char* source =
            "local rect = Rect.new()\n"
            "assert(Rect.default == nil and Rect.zero == nil)\n"
            "assert(rect.x == 0)\n"
            "assert(rect.y == 0)\n"
            "assert(rect.w == 0)\n"
            "assert(rect.h == 0)\n";
        gunit_assert("construct a default rectangle", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("defaults nil and omitted components independently", {
        const char* source =
            "local rect = Rect.new(2, nil, 7)\n"
            "assert(rect.x == 2 and rect.y == 0 and rect.w == 7 and rect.h == 0)\n";
        gunit_assert("construct a partial rectangle", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("takes an explicit position and size", {
        const char* source =
            "local rect = Rect.new(1, 2, 3, 4)\n"
            "assert(rect.x == 1)\n"
            "assert(rect.y == 2)\n"
            "assert(rect.w == 3)\n"
            "assert(rect.h == 4)\n";
        gunit_assert("construct a rectangle with explicit components", gtypes__test_run(&context, source));
    })
)

GUNIT_TEST(color_construction,
    gtypes__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gtypes__test_free, &context);
        gunit_assert("bind color type", gtypes__test_create(&context));
    })

    GUNIT_SECTION("defaults to transparent black", {
        const char* source =
            "local color = Color.new()\n"
            "assert(color.r == 0)\n"
            "assert(color.g == 0)\n"
            "assert(color.b == 0)\n"
            "assert(color.a == 0)\n";
        gunit_assert("construct a default color", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("unpacks an RGBA integer", {
        const char* source =
            "local color = Color.new(0x12345678)\n"
            "assert(color.r == 18)\n"
            "assert(color.g == 52)\n"
            "assert(color.b == 86)\n"
            "assert(color.a == 120)\n";
        gunit_assert("construct a color from a packed value", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("defaults to opaque when given RGB components", {
        const char* source =
            "local color = Color.new(1, 2, 3)\n"
            "assert(color.r == 1)\n"
            "assert(color.g == 2)\n"
            "assert(color.b == 3)\n"
            "assert(color.a == 255)\n";
        gunit_assert("construct a color with implicit alpha", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("preserves the high bit of a packed RGBA value", {
        const char* source =
            "local color = Color.new(0xff804020)\n"
            "assert(color.r == 255 and color.g == 128 and color.b == 64 and color.a == 32)\n";
        gunit_assert("unpack unsigned RGBA", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("rejects fractional channels", {
        gunit_assert(
            "reject a fractional red component",
            gtypes__test_run(&context, "assert(not pcall(Color.new, 1.5, 0, 0))")
        );
    })

    GUNIT_SECTION("uses the supplied alpha component", {
        const char* source =
            "local color = Color.new(1, 2, 3, 4)\n"
            "assert(color.a == 4)\n";
        gunit_assert("construct a color with explicit alpha", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("rejects a component above 255", {
        const char* source =
            "local constructed = pcall(function() Color.new(256, 0, 0) end)\n"
            "assert(not constructed)\n";
        gunit_assert("reject an out-of-range red component", gtypes__test_run(&context, source));
    })
)

GUNIT_TEST(named_color_values,
    gtypes__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gtypes__test_free, &context);
        gunit_assert("bind color type", gtypes__test_create(&context));
    })

    GUNIT_SECTION("exposes the named constants", {
        const char* source =
            "local red = Color.red\n"
            "assert(red.r == 230)\n"
            "assert(red.g == 41)\n"
            "assert(red.b == 55)\n"
            "assert(red.a == 255)\n"
            "assert(Color.blank.a == 0)\n"
            "assert(Color.white.r == 255)\n"
            "assert(Color.black.r == 0)\n";
        gunit_assert("read named colors", gtypes__test_run(&context, source));
    })

    GUNIT_SECTION("returns an independent copy of each constant", {
        const char* source =
            "local red = Color.red\n"
            "local original = red.r\n"
            "red.r = (original + 1) % 256\n"
            "assert(Color.red.r == original)\n";
        gunit_assert("change a copy of a named color", gtypes__test_run(&context, source));
    })
)

gunit_main();

static bool gtypes__test_create(gtypes__TestContext* context) {
    context->alloc = galloc_malloc_allocator();
    context->lua = luaL_newstate();
    if (!gunit_check("create Lua state", context->lua != NULL)) {
        return false;
    }
    luaL_openlibs(context->lua);
    return gunit_check("register types", gtypes_bindings_bind(context->alloc, context->lua));
}

static void gtypes__test_free(void* user) {
    gtypes__TestContext* context = user;
    if (context->lua != NULL) {
        lua_close(context->lua);
    }
}

static bool gtypes__test_run(gtypes__TestContext* context, const char* source) {
    if (gtest_luau_run_chunk(context->lua, source)) {
        return true;
    }

    const char* message = lua_tostring(context->lua, -1);
    return gunit_check(message != NULL ? message : "Lua chunk failed", false);
}
