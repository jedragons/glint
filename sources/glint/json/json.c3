module glint::json;

enum Type : int
{
    NULL,
    BOOL,
    NUMBER,
    STRING,
    ARRAY,
    OBJECT,
}

struct Value
{
    Type type;
    char* key;
    usz key_length;
    Value* next;

    union as
    {
        bool boolean;
        double number;

        struct string
        {
            char* data;
            usz length;
        }

        struct children
        {
            Value* first;
            usz length;
        }
    }
}

extern fn Value* parse(Allocator* alloc, char* input, usz length, usz* error_offset) @cname("gjson_parse");
extern fn void free_value(Allocator* alloc, Value* value) @cname("gjson_Value_free");
extern fn Value* get_n(Value* object, char* key, usz length) @cname("gjson_Value_get_n");
extern fn Value* get(Value* object, ZString key) @cname("gjson_Value_get");
extern fn Value* at(Value* array, usz index) @cname("gjson_Value_at");
