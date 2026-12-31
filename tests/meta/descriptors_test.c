#include <glint/meta/meta.h>
#include <glint/unit/unit.h>

#include <string.h>

extern const gmeta_TypeDesc* gtest_meta_example(void);
extern const gmeta_TypeDesc* gtest_meta_counter(void);
extern const gmeta_TypeDesc* gtest_meta_texture(void);
extern const gmeta_TypeDesc* gtest_meta_marker(void);
extern const gmeta_TypeDesc* gtest_meta_measure(void);

typedef struct gmeta__Example {
    float position[2];
    int32_t mode;
    uint32_t count;
    void* hidden;
} gmeta__Example;

typedef struct gmeta__Point {
    float x;
    float y;
} gmeta__Point;

typedef struct gmeta__Marker {
    gmeta__Point position;
    void* hidden;
    uint32_t id;
} gmeta__Marker;

typedef struct gmeta__Texture {
    int32_t width;
    bool ready;
} gmeta__Texture;

GUNIT_TEST(invoke_counter,
    const gmeta_TypeDesc* type = gtest_meta_counter();
    const gmeta_Method* get = gmeta_TypeDesc_method(type, "total", GMETA_GETTER);
    const gmeta_Method* set = gmeta_TypeDesc_method(type, "total", GMETA_SETTER);
    const gmeta_Method* add = gmeta_TypeDesc_method(type, "add", GMETA_METHOD);
    const gmeta_Method* reset = gmeta_TypeDesc_method(type, "reset", GMETA_METHOD);
    gunit_assert("counter methods", get && set && add && reset);

    int32_t counter = 0;
    int32_t input = 7;
    int32_t output = -1;
    gmeta_CallSlot receiver = {type, &counter, sizeof(counter), NULL};
    gmeta_CallSlot arg = {set->parameters[0].type, &input, sizeof(input), NULL};
    gmeta_CallSlot result = {get->result, &output, sizeof(output), NULL};
    gunit_assert("write property", set->invoke(receiver, &arg, 1, NULL) == GMETA_OK && counter == 7);
    gunit_assert("fluent alias", add->invoke(receiver, &arg, 1, NULL) == GMETA_OK && counter == 14);
    gunit_assert("read property", get->invoke(receiver, NULL, 0, &result) == GMETA_OK && output == 14);
    gunit_assert("void method", reset->invoke(receiver, NULL, 0, NULL) == GMETA_OK && counter == 0);
)

GUNIT_TEST(constructor_roles,
    const gmeta_TypeDesc* point = gmeta_TypeDesc_field(gtest_meta_example(), "position")->type;
    const gmeta_Method* fields = gmeta_TypeDesc_constructor(point, GMETA_CONSTRUCTOR_GENERAL);
    const gmeta_Method* empty = gmeta_TypeDesc_constructor(point, GMETA_CONSTRUCTOR_DEFAULT);
    const gmeta_Method* origin = gmeta_TypeDesc_method(point, "origin", GMETA_STATIC);
    gunit_assert("field constructor", fields && strcmp(fields->name, "new") == 0 &&
        !fields->zero_defaults && fields->parameter_count == 2 && fields->result == point);
    gunit_assert("default constructor", empty && strcmp(empty->name, "new") == 0 &&
        !empty->zero_defaults && empty->parameter_count == 0 && empty->result == point);
    gunit_assert("ordinary factory", origin && origin->constructor == GMETA_CONSTRUCTOR_NONE);

    gunit_assert("no default static", !gmeta_TypeDesc_method(point, "default", GMETA_STATIC));
)

GUNIT_TEST(invoke_constructors,
    const gmeta_TypeDesc* type = gtest_meta_marker();
    const gmeta_Method* make = gmeta_TypeDesc_constructor(type, GMETA_CONSTRUCTOR_GENERAL);
    const gmeta_Method* zero = gmeta_TypeDesc_constructor(type, GMETA_CONSTRUCTOR_DEFAULT);
    gunit_assert("only visible parameters", make && zero && make->parameter_count == 2);
    gunit_assert("nested value first", strcmp(make->parameters[0].name, "position") == 0 &&
        make->parameters[0].type == type->fields[0].type);
    gunit_assert("renamed read-only field second", strcmp(make->parameters[1].name, "number") == 0 &&
        make->parameters[1].type == type->fields[1].type && type->fields[1].readonly);

    gmeta__Point point = {2, 3};
    uint32_t id = 42;
    gmeta__Marker output = {{8, 9}, &id, 10};
    gmeta_CallSlot none = {0};
    gmeta_CallSlot result = {type, &output, sizeof(output), NULL};
    gmeta_CallSlot args[] = {{make->parameters[0].type, &point, sizeof(point), NULL}, {type, &id, sizeof(id), NULL}};
    gunit_assert("reject receiver", make->invoke(result, args, 2, &result) == GMETA_INVALID_RECEIVER);
    gunit_assert("native callers supply all arguments", make->invoke(none, args, 1, &result) == GMETA_INVALID_ARITY);
    gunit_assert("missing arguments", make->invoke(none, NULL, 2, &result) == GMETA_INVALID_ARGUMENT);
    gunit_assert("wrong second type", make->invoke(none, args, 2, &result) == GMETA_INVALID_ARGUMENT);
    gunit_assert("no partial writes", output.position.x == 8 && output.hidden == &id && output.id == 10);
    args[1].type = make->parameters[1].type;
    gunit_assert("wrong result", make->invoke(none, args, 2, args) == GMETA_INVALID_RESULT);
    gunit_assert("construct", make->invoke(none, args, 2, &result) == GMETA_OK);
    gunit_assert("initialize visible fields and clear hidden data", output.position.x == 2 && output.position.y == 3 &&
        !output.hidden && output.id == 42);
    gunit_assert("no default arguments", zero->invoke(none, args, 1, &result) == GMETA_INVALID_ARITY);
    gunit_assert("missing output", zero->invoke(none, NULL, 0, NULL) == GMETA_INVALID_RESULT);
    gunit_assert("zero value", zero->invoke(none, NULL, 0, &result) == GMETA_OK &&
        output.position.x == 0 && output.position.y == 0 && !output.hidden && output.id == 0);
)

GUNIT_TEST(invoke_statics,
    const gmeta_TypeDesc* type = gmeta_TypeDesc_field(gtest_meta_example(), "position")->type;
    const gmeta_Method* origin = gmeta_TypeDesc_method(type, "origin", GMETA_STATIC);
    const gmeta_Method* dot = gmeta_TypeDesc_method(type, "dot", GMETA_STATIC);
    gunit_assert("factory signature", origin && origin->parameter_count == 0 && origin->result == type);
    gunit_assert("static only", dot && !dot->pointer_receiver && !dot->returns_self &&
        !gmeta_TypeDesc_method(type, "dot", GMETA_METHOD));
    gunit_assert("both arguments explicit", dot->parameter_count == 2 && dot->parameters[0].type == type &&
        dot->parameters[1].type == type && strcmp(dot->parameters[0].name, "a") == 0);

    gmeta__Point a = {1, 2};
    gmeta__Point b = {4, 8};
    float product = 0;
    gmeta_CallSlot none = {0};
    gmeta_CallSlot args[] = {{type, &a, sizeof(a), NULL}, {type, &b, sizeof(b), NULL}};
    gmeta_CallSlot result = {dot->result, &product, sizeof(product), NULL};
    gunit_assert("reject receiver", dot->invoke(args[0], args, 2, &result) == GMETA_INVALID_RECEIVER);
    gunit_assert("require both arguments", dot->invoke(none, args, 1, &result) == GMETA_INVALID_ARITY);
    gmeta_CallSlot invalid[] = {result, args[1]};
    gunit_assert("validate argument zero", dot->invoke(none, invalid, 2, &result) == GMETA_INVALID_ARGUMENT);
    gunit_assert("dot product", dot->invoke(none, args, 2, &result) == GMETA_OK && product == 20);
    gunit_assert("missing output", origin->invoke(none, NULL, 0, NULL) == GMETA_INVALID_RESULT);
    gunit_assert("zero-argument factory", origin->invoke(none, NULL, 0, &args[0]) == GMETA_OK && a.x == 0 && a.y == 0);
)

GUNIT_TEST(invoke_by_value,
    const gmeta_TypeDesc* type = gmeta_TypeDesc_field(gtest_meta_example(), "position")->type;
    const gmeta_Method* plus = gmeta_TypeDesc_method(type, "plus", GMETA_METHOD);
    gunit_assert("point addition", plus != NULL);
    gmeta__Point a = {1, 2};
    gmeta__Point b = {4, 8};
    gmeta__Point sum = {0};
    gmeta_CallSlot receiver = {type, &a, sizeof(a), NULL};
    gmeta_CallSlot arg = {type, &b, sizeof(b), NULL};
    gmeta_CallSlot result = {type, &sum, sizeof(sum), NULL};
    gunit_assert("return a struct", plus->invoke(receiver, &arg, 1, &result) == GMETA_OK);
    gunit_assert("sum", sum.x == 5 && sum.y == 10);
    gunit_assert("preserve inputs", a.x == 1 && a.y == 2 && b.x == 4 && b.y == 8);
)

GUNIT_TEST(fallible_results,
    const gmeta_TypeDesc* type = gmeta_TypeDesc_field(gtest_meta_example(), "position")->type;
    const gmeta_Method* rescale = gmeta_TypeDesc_method(type, "rescale", GMETA_METHOD);
    const gmeta_Method* first = gmeta_TypeDesc_method(type, "first", GMETA_GETTER);
    const gmeta_Method* plus = gmeta_TypeDesc_method(type, "plus", GMETA_METHOD);
    gunit_assert("nullable value", rescale && rescale->fallible && rescale->nullable && rescale->result == type);
    gunit_assert("fallible scalar", first && first->fallible && !first->nullable &&
        first->result == rescale->parameters[0].type);
    gunit_assert("infallible value", plus && !plus->fallible && !plus->nullable);

    gmeta__Point point = {6, 8};
    gmeta__Point output = {11, 12};
    float length = -1;
    gmeta_CallSlot receiver = {type, &point, sizeof(point), NULL};
    gmeta_CallSlot arg = {first->result, &length, sizeof(length), NULL};
    gmeta_CallSlot result = {type, &output, sizeof(output), NULL};
    gunit_assert("missing output", rescale->invoke(receiver, &arg, 1, NULL) == GMETA_INVALID_RESULT);
    gunit_assert("wrong output", rescale->invoke(receiver, &arg, 1, &arg) == GMETA_INVALID_RESULT);
    gunit_assert("unmapped fault", rescale->invoke(receiver, &arg, 1, &result) == GMETA_CALL_FAILED);
    gunit_assert("fault description", result.fault_name && strstr(result.fault_name, "INVALID_LENGTH"));
    gunit_assert("failure preserves output", output.x == 11 && output.y == 12);
    length = 0;
    gunit_assert("mapped fault", rescale->invoke(receiver, &arg, 1, &result) == GMETA_ABSENT);
    gunit_assert("absence preserves output", !result.fault_name && output.x == 11 && output.y == 12);
    length = 2;
    gunit_assert("value", rescale->invoke(receiver, &arg, 1, &result) == GMETA_OK && output.x == 3 && output.y == 4);
    gunit_assert("scalar", first->invoke(receiver, NULL, 0, &arg) == GMETA_OK && length == 6);
)

GUNIT_TEST(invoke_multiple_arguments,
    const gmeta_TypeDesc* type = gtest_meta_texture();
    const gmeta_Method* configure = gmeta_TypeDesc_method(type, "configure", GMETA_METHOD);
    const gmeta_Method* broken = gmeta_TypeDesc_method(type, "wrong_self", GMETA_METHOD);
    gunit_assert("texture methods", configure && configure->parameter_count == 2 && broken);
    gmeta__Texture texture = {0};
    int32_t width = 64;
    bool ready = true;
    gmeta_CallSlot receiver = {type, &texture, sizeof(texture), NULL};
    gmeta_CallSlot args[] = {
        {configure->parameters[0].type, &width, sizeof(width), NULL},
        {configure->parameters[1].type, &ready, sizeof(ready), NULL},
    };
    gunit_assert("mixed types", configure->invoke(receiver, args, 2, NULL) == GMETA_OK);
    gunit_assert("argument order", texture.width == 64 && texture.ready);
    width = 128;
    args[1].data = NULL;
    gunit_assert("invalid second argument", configure->invoke(receiver, args, 2, NULL) == GMETA_INVALID_ARGUMENT);
    gunit_assert("no partial mutation", texture.width == 64);
    gunit_assert("unnamed parameter", broken->parameter_count == 1 && broken->parameters[0].name[0] == '\0');
    gunit_assert("wrong fluent identity", broken->invoke(receiver, args, 1, NULL) == GMETA_INVALID_SELF);
)

GUNIT_TEST(reject_invalid_calls,
    const gmeta_TypeDesc* type = gtest_meta_counter();
    const gmeta_Method* get = gmeta_TypeDesc_method(type, "total", GMETA_GETTER);
    const gmeta_Method* add = gmeta_TypeDesc_method(type, "add", GMETA_METHOD);
    gunit_assert("counter methods", get && add);
    int32_t counter = 5;
    int32_t input = 3;
    gmeta_CallSlot receiver = {type, &counter, sizeof(counter), NULL};
    gmeta_CallSlot arg = {get->result, &input, sizeof(input), NULL};
    gmeta_CallSlot small = {get->result, &input, 1, NULL};
    _Alignas(int32_t) char bytes[sizeof(int32_t) + 1] = {0};
    gmeta_CallSlot unaligned = {get->result, bytes + 1, sizeof(int32_t), NULL};

    gunit_assert("wrong receiver type", add->invoke(arg, &arg, 1, NULL) == GMETA_INVALID_RECEIVER);
    gunit_assert("wrong arity", add->invoke(receiver, NULL, 0, NULL) == GMETA_INVALID_ARITY);
    gunit_assert("missing argument array", add->invoke(receiver, NULL, 1, NULL) == GMETA_INVALID_ARGUMENT);
    gunit_assert("same size, wrong type", add->invoke(receiver, &receiver, 1, NULL) == GMETA_INVALID_ARGUMENT);
    gunit_assert("short input", add->invoke(receiver, &small, 1, NULL) == GMETA_INVALID_ARGUMENT);
    gunit_assert("misaligned input", add->invoke(receiver, &unaligned, 1, NULL) == GMETA_INVALID_ARGUMENT);
    gunit_assert("unexpected result", add->invoke(receiver, &arg, 1, &receiver) == GMETA_INVALID_RESULT);
    gunit_assert("missing output", get->invoke(receiver, NULL, 0, NULL) == GMETA_INVALID_RESULT);
    gunit_assert("short output", get->invoke(receiver, NULL, 0, &small) == GMETA_INVALID_RESULT);
    gunit_assert("wrong output type", get->invoke(receiver, NULL, 0, &receiver) == GMETA_INVALID_RESULT);
    gunit_assert("preserve storage on failure", counter == 5 && input == 3);
)

GUNIT_TEST(reflected_fields,
    const gmeta_TypeDesc* type = gtest_meta_example();
    gunit_assert("static descriptor", type != NULL && type == gtest_meta_example());
    gunit_assert("public name", type->kind == GMETA_COMPONENT && strcmp(type->name, "Example") == 0);
    gunit_assert("native size includes hidden data", type->size == sizeof(gmeta__Example));
    gunit_assert("native alignment", type->alignment == _Alignof(gmeta__Example));
    gunit_assert("visible fields only", type->field_count == 3 && type->method_count == 0);
    gunit_assert("private spelling is hidden", gmeta_TypeDesc_field(type, "count") == NULL);
    const gmeta_Field* total = gmeta_TypeDesc_field(type, "total");
    gunit_assert("alias and access", total && total->readonly && total->offset == offsetof(gmeta__Example, count));
    gunit_assert("unsigned field", total->type->kind == GMETA_UNSIGNED_INT && total->type->size == sizeof(uint32_t));

    const gmeta_Field* mode = gmeta_TypeDesc_field(type, "mode");
    gunit_assert("enum field", mode && !mode->readonly && mode->offset == offsetof(gmeta__Example, mode));
    gunit_assert("enum layout", mode->type->kind == GMETA_ENUM && mode->type->size == sizeof(int32_t));
    gunit_assert("enum values", mode->type->enum_count == 2);
    gunit_assert("ordinal zero", strcmp(mode->type->enum_names[0], "ONCE") == 0);
    gunit_assert("ordinal one", strcmp(mode->type->enum_names[1], "REPEATING") == 0);
)

GUNIT_TEST(nested_value_signatures,
    const gmeta_Field* position = gmeta_TypeDesc_field(gtest_meta_example(), "position");
    gunit_assert("nested value", position && position->type->kind == GMETA_VALUE);
    const gmeta_TypeDesc* point = position->type;
    gunit_assert("nested name and fields", strcmp(point->name, "Point") == 0 && point->field_count == 2);
    const gmeta_Field* y = gmeta_TypeDesc_field(point, "y");
    gunit_assert("relative offset", y && y->type->kind == GMETA_FLOAT && y->offset == sizeof(float));
    const gmeta_Method* plus = gmeta_TypeDesc_method(point, "plus", GMETA_METHOD);
    gunit_assert("value receiver", plus && !plus->pointer_receiver && plus->parameter_count == 1);
    gunit_assert("recursive signature", plus->parameters[0].type == point && plus->result == point);
    gunit_assert("returns a copy", !plus->returns_self);
)

GUNIT_TEST(reflected_methods,
    const gmeta_TypeDesc* type = gtest_meta_counter();
    gunit_assert("no public storage", type->field_count == 0);
    gunit_assert("only annotated methods", type->method_count == 5);
    gunit_assert("hidden method", gmeta_TypeDesc_method(type, "internal", GMETA_METHOD) == NULL);
    gunit_assert("renamed method", gmeta_TypeDesc_method(type, "increment", GMETA_METHOD) == NULL);
    const gmeta_Method* add = gmeta_TypeDesc_method(type, "add", GMETA_METHOD);
    gunit_assert("fluent method", add && add->pointer_receiver && add->returns_self && add->result == type);
    gunit_assert("parameter name", add->parameter_count == 1 && strcmp(add->parameters[0].name, "n") == 0);
    gunit_assert("parameter type", add->parameters[0].type->kind == GMETA_SIGNED_INT);
    const gmeta_Method* reset = gmeta_TypeDesc_method(type, "reset", GMETA_METHOD);
    gunit_assert("no parameters or result", reset && reset->parameter_count == 0 && reset->result == NULL);

    const gmeta_Method* get = gmeta_TypeDesc_method(type, "total", GMETA_GETTER);
    const gmeta_Method* set = gmeta_TypeDesc_method(type, "total", GMETA_SETTER);
    gunit_assert("property getter", get && !get->pointer_receiver && get->parameter_count == 0);
    gunit_assert("property setter", set && set->pointer_receiver && set->parameter_count == 1);
    gunit_assert("shared property type", get->result == set->parameters[0].type && set->result == NULL);
    gunit_assert("property is not callable", gmeta_TypeDesc_method(type, "total", GMETA_METHOD) == NULL);
    gunit_assert("read-only property", gmeta_TypeDesc_method(type, "is_empty", GMETA_SETTER) == NULL);
)

GUNIT_TEST(resource_fields,
    const gmeta_TypeDesc* type = gtest_meta_texture();
    gunit_assert("resource", type->kind == GMETA_RESOURCE && type->field_count == 2);
    const gmeta_Field* ready = gmeta_TypeDesc_field(type, "ready");
    gunit_assert("boolean field", ready && ready->type->kind == GMETA_BOOL && ready->type->size == sizeof(bool));
)

GUNIT_TEST(value_operators,
    const gmeta_TypeDesc* type = gtest_meta_measure();
    const gmeta_Method* add = gmeta_TypeDesc_method(type, "add", GMETA_METHOD);
    const gmeta_Method* sub = gmeta_TypeDesc_method(type, "sub", GMETA_METHOD);
    const gmeta_Method* mul = gmeta_TypeDesc_method(type, "mul", GMETA_METHOD);
    const gmeta_Method* div = gmeta_TypeDesc_method(type, "div", GMETA_METHOD);
    const gmeta_Method* scale = gmeta_TypeDesc_method(type, "scale", GMETA_METHOD);
    gunit_assert("addition", add && add->operator_kind == GMETA_OPERATOR_ADD);
    gunit_assert("subtraction", sub && sub->operator_kind == GMETA_OPERATOR_SUB);
    gunit_assert("multiplication", mul && mul->operator_kind == GMETA_OPERATOR_MUL);
    gunit_assert("division", div && div->operator_kind == GMETA_OPERATOR_DIV);
    gunit_assert("ordinary method", scale && scale->operator_kind == GMETA_OPERATOR_NONE);
    gunit_assert("value receiver and result", !add->pointer_receiver && !add->returns_self && add->result == type);
    gunit_assert("one matching operand", add->parameter_count == 1 && add->parameters[0].type == type);
)

gunit_main();
