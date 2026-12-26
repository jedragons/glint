#include "../core/test_allocator.h"

#include <glint/json/json.h>
#include <glint/unit/unit.h>

#include <stdlib.h>
#include <string.h>

typedef struct gjson__TestContext {
    galloc_Allocator* alloc;
    gtest_Allocations tracking;
    gjson_Value* value;
} gjson__TestContext;

static void gjson__test_create(gjson__TestContext* context);
static void gjson__test_free(void* user);
static bool gjson__test_parse(gjson__TestContext* context, const char* source);

static const char gjson__test_document[] =
    "{\"frames\":{\"frame0\":{\"x\":0,\"w\":16,\"duration\":150}},"
    "\"animations\":{\"walk\":[\"frame0\",\"frame1\"]},"
    "\"str\":\"\\uD83D\\uDE03\\u0000a\\n\",\"flag\":true,\"none\":null,\"n\":-1.25e+2}";

GUNIT_TEST(json_object_members,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, gjson__test_document));

    gunit_assert("document's root is an object", context.value->type == GJSON_OBJECT);
    gunit_assert("root object has six members", context.value->as.children.length == 6);
)

GUNIT_TEST(json_nested_number,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, gjson__test_document));
    const gjson_Value* frames = gjson_Value_get(context.value, "frames");
    const gjson_Value* frame = gjson_Value_get(frames, "frame0");
    const gjson_Value* width = gjson_Value_get(frame, "w");
    gunit_assert("frame width is numeric", width != NULL && width->type == GJSON_NUMBER);
    gunit_assert("nested frame width is 16", width->as.number == 16);
)

GUNIT_TEST(json_array_indexing,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, gjson__test_document));
    const gjson_Value* animations = gjson_Value_get(context.value, "animations");
    const gjson_Value* walk = gjson_Value_get(animations, "walk");
    gunit_assert("walk animation is an array", walk != NULL && walk->type == GJSON_ARRAY);
    gunit_assert("walk animation has two frames", walk->as.children.length == 2);

    const gjson_Value* second_frame = gjson_Value_at(walk, 1);
    gunit_assert("second frame is a string", second_frame != NULL && second_frame->type == GJSON_STRING);
    gunit_assert("second frame is frame1", strcmp(second_frame->as.string.data, "frame1") == 0);
    gunit_assert("out-of-range index returns NULL", gjson_Value_at(walk, 2) == NULL);
)

GUNIT_TEST(json_unicode_and_embedded_nul_string,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, gjson__test_document));
    const gjson_Value* value = gjson_Value_get(context.value, "str");
    gunit_assert("escaped member is a string", value != NULL && value->type == GJSON_STRING);
    const char expected[] = "\xf0\x9f\x98\x83\0a\n";
    gunit_assert("decoded byte count includes embedded NUL", value->as.string.length == sizeof(expected) - 1);
    gunit_assert(
        "Unicode, embedded NUL and newline decode to the expected bytes",
        memcmp(value->as.string.data, expected, sizeof(expected) - 1) == 0
    );
)

GUNIT_TEST(json_numeric_exponent,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, "-1.25e+2"));
    gunit_assert("exponent literal has numeric type", context.value->type == GJSON_NUMBER);
    gunit_assert("exponent literal evaluates to -125", context.value->as.number == -125);
)

GUNIT_TEST(json_true_literal,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, "true"));
    gunit_assert("true literal has boolean type", context.value->type == GJSON_BOOL);
    gunit_assert("boolean value is true", context.value->as.boolean);
)

GUNIT_TEST(json_false_literal,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, "false"));
    gunit_assert("false literal has boolean type", context.value->type == GJSON_BOOL);
    gunit_assert("boolean value is false", !context.value->as.boolean);
)

GUNIT_TEST(json_null_literal,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, "null"));
    gunit_assert("null literal parsed", context.value->type == GJSON_NULL);
)

GUNIT_TEST(json_object_key_lookup,
    gjson__TestContext context = {0};

    GUNIT_SETUP({
        gunit_defer(gjson__test_free, &context);
        gjson__test_create(&context);
        gunit_assert("parse JSON fixture", gjson__test_parse(&context, "{\"x\\u0000y\":1,\"\":false}"));
    })

    GUNIT_SECTION("length-aware lookup finds an embedded NUL", {
        const gjson_Value* value = gjson_Value_get_n(context.value, "x\0y", 3);
        gunit_assert("embedded-NUL key has a numeric value", value != NULL && value->type == GJSON_NUMBER);
        gunit_assert("embedded-NUL key maps to 1", value->as.number == 1);
    })

    GUNIT_SECTION("ordinary lookup finds an empty key", {
        const gjson_Value* value = gjson_Value_get(context.value, "");
        gunit_assert("empty key exists", value != NULL);
        gunit_assert("empty key has a boolean value", value->type == GJSON_BOOL);
        gunit_assert("empty key maps to false", !value->as.boolean);
    })
)

GUNIT_TEST(json_tree_free_releases_allocations,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, gjson__test_document));
    gunit_assert("parse allocates", context.tracking.calls > 0);
    gjson_Value_free(context.alloc, context.value);
    context.value = NULL;
    gunit_assert("parsed tree releases memory", context.tracking.live == 0);
)

GUNIT_TEST(json_allocation_failures_release_partial_tree,
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    gunit_assert("parse JSON fixture", gjson__test_parse(&context, gjson__test_document));
    size_t attempts = context.tracking.calls;
    gunit_assert("tracked parse allocates", attempts > 0);
    gjson_Value_free(context.alloc, context.value);
    context.value = NULL;

    for (size_t failure = 1; failure <= attempts; failure++) {
        context.tracking.calls = 0;
        context.tracking.fail_at = failure;
        context.value = gjson_parse(context.alloc, gjson__test_document, strlen(gjson__test_document), NULL);
        gunit_assert("allocation failure reported", context.value == NULL);
        gunit_assert("failed parse releases partial tree", context.tracking.live == 0);
    }
)

GUNIT_TEST(json_rejects_malformed_inputs,
    static const struct {
        const char* source;
        const char* message;
    } cases[] = {
        {"", "reject empty document"},
        {"[1,]", "reject array trailing comma"},
        {"{\"x\":1,}", "reject object trailing comma"},
        {"{x:1}", "reject unquoted key"},
        {"01", "reject leading zero"},
        {"-.1", "reject missing integer part"},
        {"1.", "reject missing fraction digits"},
        {"1e+", "reject missing exponent digits"},
        {"true false", "reject multiple roots"},
        {"tru", "reject incomplete true"},
        {"nul", "reject incomplete null"},
        {"\"\\ud800\"", "reject unpaired high surrogate"},
        {"\"\\udc00\"", "reject unpaired low surrogate"},
        {"\"\\ud800\\u1234\"", "reject invalid surrogate pair"},
        {"\"\\x00\"", "reject unsupported escape"},
        {"\"\001\"", "reject unescaped control character"},
        {"\"\xc0\x80\"", "reject overlong UTF-8"}
    };
    gjson__TestContext context = {0};
    gunit_defer(gjson__test_free, &context);
    gjson__test_create(&context);
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        const char* source = cases[i].source;
        gjson_Value* value = gjson_parse(context.alloc, source, strlen(source), NULL);
        if (!gunit_check(cases[i].message, value == NULL)) {
            gjson_Value_free(context.alloc, value);
        }
    }
)

gunit_main();

static void gjson__test_create(gjson__TestContext* context) {
    context->alloc = gtest_allocator_new(&context->tracking);
}

static void gjson__test_free(void* user) {
    gjson__TestContext* context = user;
    context->tracking.fail_at = 0;
    if (context->value != NULL) {
        gjson_Value_free(context->alloc, context->value);
    }
    gunit_check("test allocator has no leaks", gtest_allocator_free(context->alloc) == 0);
    context->alloc = NULL;
}

static bool gjson__test_parse(gjson__TestContext* context, const char* source) {
    context->value = gjson_parse(context->alloc, source, strlen(source), NULL);
    return gunit_check("parse JSON document", context->value != NULL);
}
