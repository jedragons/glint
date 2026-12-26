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
fn bool install(Allocator* allocator, State* l) @export("gtypes_bindings_install")
{
    return l && @ok(l.protect(&install_protected, allocator));
}

fn int install_protected(State* l) @local
{
    bind(l.context(), l);
    return 0;
}

<* Install constructors and the Vec2 metatable. Call under VM protection. *>
fn bool bind(Allocator* allocator, State* l) @export("gtypes_bindings_bind")
{
    if (!l) return false;
    l.new_metatable(VEC2_META);
    install_vec2_ops(allocator, l, -1);
    l.get_field(-1, "__vec2_methods");
    l.set_field(-2, "__index");
    l.pop();

    l.namespace("Vec2", { { "new", &vec_new } });
    l.namespace("Rect", { { "new", &rect_new } });
    l.new_table();
    l.methods({ { "new", &color_new } });
    l.new_table();
    l.methods({ { "__index", &color_index } });
    l.set_metatable();
    l.set_global("Color");
    return true;
}

<* Share arithmetic between standalone Vec2 tables and live transform vector views. *>
fn void install_vec2_ops(Allocator* allocator, State* l, int index) @export("gtypes_bindings_install_vec2_ops")
{
    l.duplicate(index);
    l.methods({
        { "__add", luau::wrap(&add) }, { "__sub", luau::wrap(&subtract) },
        { "__mul", luau::wrap(&multiply) }, { "__div", luau::wrap(&divide) },
    });
    l.new_table();
    l.methods({ { "scale", luau::wrap(&scale) }, { "length", luau::wrap(&length) }, { "normalize", &normalize } });
    l.set_field(-2, "__vec2_methods");
    l.pop();
}

fn void push_vec2(Allocator* allocator, State* l, float x, float y) @export("gtypes_bindings_push_vec2")
{
    l.push((Vec2){ x, y });
}

fn void Vec2.push_luau(self, State* l)
{
    l.new_table(2);
    l.field("x", self.x);
    l.field("y", self.y);
    l.apply_metatable(VEC2_META);
}

<* Read both fields before pushing a result. Indexing a view can invoke its metamethod. *>
fn void Vec2.read_luau(&self, State* l, int index)
{
    index = l.absolute(index);
    if (!l.is_table(index) && !l.is_userdata(index)) l.arg_error(index, "expected a Vec2");
    l.get_field(index, "x");
    self.x = l.check_float(-1);
    l.pop();
    l.get_field(index, "y");
    self.y = l.check_float(-1);
    l.pop();
}

fn int vec_new(State* l) @local
{
    l.push((Vec2){ l.opt_float(1), l.opt_float(2) });
    return 1;
}

fn Vec2 add(Vec2 a, Vec2 b) @local => { a.x + b.x, a.y + b.y };
fn Vec2 subtract(Vec2 a, Vec2 b) @local => { a.x - b.x, a.y - b.y };
fn Vec2 multiply(Vec2 a, Vec2 b) @local => { a.x * b.x, a.y * b.y };
fn Vec2 divide(Vec2 a, Vec2 b) @local => { a.x / b.x, a.y / b.y };
fn Vec2 scale(Vec2 v, float factor) @local => { v.x * factor, v.y * factor };
fn float length(Vec2 v) @local => hypot(v.x, v.y);

fn int normalize(State* l) @local
{
    Vec2 v = l.check(Vec2, 1);
    float size = length(v);
    if (size == 0)
    {
        l.push_nil();
    }
    else
    {
        l.push((Vec2){ v.x / size, v.y / size });
    }
    return 1;
}

fn int rect_new(State* l) @local
{
    float x = l.opt_float(1);
    float y = l.opt_float(2);
    float w = l.opt_float(3);
    float h = l.opt_float(4);
    l.new_table(4);
    l.field("x", x);
    l.field("y", y);
    l.field("w", w);
    l.field("h", h);
    return 1;
}

fn int channel(State* l, int index) @local
{
    double value = l.check_number(index);
    if (value < 0 || value > 255 || trunc(value) != value)
    {
        l.arg_error(index, "expected color channel between 0 and 255");
    }
    return (int)value;
}

fn int push_color(State* l, Color color) @local
{
    l.new_table(4);
    l.field("r", color.r);
    l.field("g", color.g);
    l.field("b", color.b);
    l.field("a", color.a);
    return 1;
}

fn int color_new(State* l) @local
{
    Color color;
    switch (l.top())
    {
        case 0: break;
        case 1:
            double packed = l.check_number(1);
            if (packed < int::min || packed > uint::max || trunc(packed) != packed)
            {
                l.arg_error(1, "expected a packed RGBA integer");
            }
            uint hex = (uint)(long)packed;
            color = { (int)(hex >> 24), (int)(hex >> 16 & 255), (int)(hex >> 8 & 255), (int)(hex & 255) };
        case 3:
        case 4:
            color = { channel(l, 1), channel(l, 2), channel(l, 3), l.top() == 4 ? channel(l, 4) : 255 };
        default: l.raise("Color.new expects zero, one, three, or four arguments");
    }
    return push_color(l, color);
}

<* A named color is a fresh mutable table on every read. *>
fn int color_index(State* l) @local
{
    switch (l.check_string(2))
    {
        case "lightgray": return push_color(l, { 200, 200, 200, 255 });
        case "gray": return push_color(l, { 130, 130, 130, 255 });
        case "darkgray": return push_color(l, { 80, 80, 80, 255 });
        case "yellow": return push_color(l, { 253, 249, 0, 255 });
        case "gold": return push_color(l, { 255, 203, 0, 255 });
        case "orange": return push_color(l, { 255, 161, 0, 255 });
        case "pink": return push_color(l, { 255, 109, 194, 255 });
        case "red": return push_color(l, { 230, 41, 55, 255 });
        case "maroon": return push_color(l, { 190, 33, 55, 255 });
        case "green": return push_color(l, { 0, 228, 48, 255 });
        case "lime": return push_color(l, { 0, 158, 47, 255 });
        case "darkgreen": return push_color(l, { 0, 117, 44, 255 });
        case "skyblue": return push_color(l, { 102, 191, 255, 255 });
        case "blue": return push_color(l, { 0, 121, 241, 255 });
        case "darkblue": return push_color(l, { 0, 82, 172, 255 });
        case "purple": return push_color(l, { 200, 122, 255, 255 });
        case "violet": return push_color(l, { 135, 60, 190, 255 });
        case "darkpurple": return push_color(l, { 112, 31, 126, 255 });
        case "beige": return push_color(l, { 211, 176, 131, 255 });
        case "brown": return push_color(l, { 127, 106, 79, 255 });
        case "darkbrown": return push_color(l, { 76, 63, 47, 255 });
        case "white": return push_color(l, { 255, 255, 255, 255 });
        case "black": return push_color(l, { 0, 0, 0, 255 });
        case "blank": return push_color(l, { 0, 0, 0, 0 });
        case "magenta": return push_color(l, { 255, 0, 255, 255 });
        default: l.push_nil();
    }
    return 1;
}
