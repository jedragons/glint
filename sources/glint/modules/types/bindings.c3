module glint::modules::types;
import luau;

const ZString VEC2_META @local = "glint.Vec2";

struct Vec2
{
    float x, y;
}

struct Color @local
{
    int r, g, b, a;
}

extern fn float hypot(float x, float y) @local @cname("hypotf");
extern fn double trunc(double value) @local @cname("trunc");

<* Register the value types in a protected frame. *>
fn bool install(Allocator* allocator, Lua* lua) @export("gtypes_bindings_install")
{
    return lua && @ok(lua.exec_raw(&install_protected, allocator));
}

fn int install_protected(Lua* lua) @local
{
    bind(lua.context(), lua);
    return 0;
}

<* Install constructors and the Vec2 metatable. Call under VM protection. *>
fn bool bind(Allocator* allocator, Lua* lua) @export("gtypes_bindings_bind")
{
    if (!lua) return false;
    lua.create_metatable(VEC2_META);
    install_vec2_ops(allocator, lua, -1);
    lua.get_field(-1, "__vec2_methods");
    lua.set_field(-2, "__index");
    lua.pop();

    lua.set_global_table("Vec2", { { "new", &vec_new } });
    lua.set_global_table("Rect", { { "new", &rect_new } });
    lua.create_table();
    lua.add_methods({ { "new", &color_new } });
    lua.create_table();
    lua.add_methods({ { "__index", &color_index } });
    lua.set_metatable();
    lua.set_global("Color");
    return true;
}

<* Share arithmetic between standalone Vec2 tables and live transform vector views. *>
fn void install_vec2_ops(Allocator* allocator, Lua* lua, int index) @export("gtypes_bindings_install_vec2_ops")
{
    lua.duplicate(index);
    lua.add_methods({
        { "__add", luau::wrap(&add) }, { "__sub", luau::wrap(&subtract) },
        { "__mul", luau::wrap(&multiply) }, { "__div", luau::wrap(&divide) },
    });
    lua.create_table();
    lua.add_methods({
        { "scale", luau::wrap(&scale) }, { "length", luau::wrap(&length) }, { "normalize", &normalize },
    });
    lua.set_field(-2, "__vec2_methods");
    lua.pop();
}

fn void push_vec2(Allocator* allocator, Lua* lua, float x, float y) @export("gtypes_bindings_push_vec2")
{
    lua.pack((Vec2){ x, y });
}

fn void Vec2.into_lua(self, Lua* lua)
{
    lua.create_table(2);
    lua.set("x", self.x);
    lua.set("y", self.y);
    lua.apply_metatable(VEC2_META);
}

<* Read both fields before pushing a result. Indexing a view can invoke its metamethod. *>
fn void Vec2.from_lua(&self, Lua* lua, int index)
{
    index = lua.absolute(index);
    if (!lua.is_table(index) && !lua.is_userdata(index)) lua.arg_error(index, "expected a Vec2");
    lua.get_field(index, "x");
    self.x = lua.check_float(-1);
    lua.pop();
    lua.get_field(index, "y");
    self.y = lua.check_float(-1);
    lua.pop();
}

fn int vec_new(Lua* lua) @local
{
    lua.pack((Vec2){ lua.opt_float(1), lua.opt_float(2) });
    return 1;
}

fn Vec2 add(Vec2 a, Vec2 b) @local => { a.x + b.x, a.y + b.y };
fn Vec2 subtract(Vec2 a, Vec2 b) @local => { a.x - b.x, a.y - b.y };
fn Vec2 multiply(Vec2 a, Vec2 b) @local => { a.x * b.x, a.y * b.y };
fn Vec2 divide(Vec2 a, Vec2 b) @local => { a.x / b.x, a.y / b.y };
fn Vec2 scale(Vec2 v, float factor) @local => { v.x * factor, v.y * factor };
fn float length(Vec2 v) @local => hypot(v.x, v.y);

fn int normalize(Lua* lua) @local
{
    Vec2 v = lua.unpack(Vec2, 1);
    float size = length(v);
    if (size == 0)
    {
        lua.push_nil();
    }
    else
    {
        lua.pack((Vec2){ v.x / size, v.y / size });
    }
    return 1;
}

fn int rect_new(Lua* lua) @local
{
    float x = lua.opt_float(1);
    float y = lua.opt_float(2);
    float w = lua.opt_float(3);
    float h = lua.opt_float(4);
    lua.create_table(4);
    lua.set("x", x);
    lua.set("y", y);
    lua.set("w", w);
    lua.set("h", h);
    return 1;
}

fn int channel(Lua* lua, int index) @local
{
    double value = lua.check_number(index);
    if (value < 0 || value > 255 || trunc(value) != value)
    {
        lua.arg_error(index, "expected color channel between 0 and 255");
    }
    return (int)value;
}

fn int push_color(Lua* lua, Color color) @local
{
    lua.create_table(4);
    lua.set("r", color.r);
    lua.set("g", color.g);
    lua.set("b", color.b);
    lua.set("a", color.a);
    return 1;
}

fn int color_new(Lua* lua) @local
{
    Color color;
    switch (lua.top())
    {
        case 0: break;
        case 1:
            double packed = lua.check_number(1);
            if (packed < int::min || packed > uint::max || trunc(packed) != packed)
            {
                lua.arg_error(1, "expected a packed RGBA integer");
            }
            uint hex = (uint)(long)packed;
            color = { (int)(hex >> 24), (int)(hex >> 16 & 255), (int)(hex >> 8 & 255), (int)(hex & 255) };
        case 3:
        case 4:
            color = { channel(lua, 1), channel(lua, 2), channel(lua, 3), lua.top() == 4 ? channel(lua, 4) : 255 };
        default: lua.raise("Color.new expects zero, one, three, or four arguments");
    }
    return push_color(lua, color);
}

<* A named color is a fresh mutable table on every read. *>
fn int color_index(Lua* lua) @local
{
    switch (lua.check_string(2))
    {
        case "lightgray": return push_color(lua, { 200, 200, 200, 255 });
        case "gray": return push_color(lua, { 130, 130, 130, 255 });
        case "darkgray": return push_color(lua, { 80, 80, 80, 255 });
        case "yellow": return push_color(lua, { 253, 249, 0, 255 });
        case "gold": return push_color(lua, { 255, 203, 0, 255 });
        case "orange": return push_color(lua, { 255, 161, 0, 255 });
        case "pink": return push_color(lua, { 255, 109, 194, 255 });
        case "red": return push_color(lua, { 230, 41, 55, 255 });
        case "maroon": return push_color(lua, { 190, 33, 55, 255 });
        case "green": return push_color(lua, { 0, 228, 48, 255 });
        case "lime": return push_color(lua, { 0, 158, 47, 255 });
        case "darkgreen": return push_color(lua, { 0, 117, 44, 255 });
        case "skyblue": return push_color(lua, { 102, 191, 255, 255 });
        case "blue": return push_color(lua, { 0, 121, 241, 255 });
        case "darkblue": return push_color(lua, { 0, 82, 172, 255 });
        case "purple": return push_color(lua, { 200, 122, 255, 255 });
        case "violet": return push_color(lua, { 135, 60, 190, 255 });
        case "darkpurple": return push_color(lua, { 112, 31, 126, 255 });
        case "beige": return push_color(lua, { 211, 176, 131, 255 });
        case "brown": return push_color(lua, { 127, 106, 79, 255 });
        case "darkbrown": return push_color(lua, { 76, 63, 47, 255 });
        case "white": return push_color(lua, { 255, 255, 255, 255 });
        case "black": return push_color(lua, { 0, 0, 0, 255 });
        case "blank": return push_color(lua, { 0, 0, 0, 0 });
        case "magenta": return push_color(lua, { 255, 0, 255, 255 });
        default: lua.push_nil();
    }
    return 1;
}
