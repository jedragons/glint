module glint::modules::types;
import glint::math, luau;

struct LuaService
{
    Lua* lua;
}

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
    if (!lua)
    {
        return false;
    }
    lua.create_metatable(Vec2::get_tag("luau"));
    install_vec2_ops(allocator, lua, -1);
    lua.get_field(-1, "__vec2_methods");
    lua.set_field(-2, "__index");
    lua.pop();

    lua.set_global_table("Vec2", { { "new", luau::wrap(&vec_new) } });
    lua.set_global_table("Rect", { { "new", luau::wrap(&rect_new) } });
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
        { "__add", luau::wrap(&Vec2.add) },
        { "__sub", luau::wrap(&Vec2.sub) },
        { "__mul", luau::wrap(&Vec2.mul) },
        { "__div", luau::wrap(&Vec2.div) },
    });
    lua.create_table();
    lua.add_methods({
        { "scale", luau::wrap(&Vec2.scale) },
        { "length", luau::wrap(&Vec2.length) },
        { "normalize", luau::wrap(&normalize) },
    });
    lua.set_field(-2, "__vec2_methods");
    lua.pop();
}

fn void push_vec2(Allocator* allocator, Lua* lua, float x, float y) @export("gtypes_bindings_push_vec2")
{
    lua.pack((Vec2){ x, y });
}

fn Vec2 vec_new(Opt{float} x, Opt{float} y) @local => { x.or(0), y.or(0) };

fn Rect rect_new(Opt{float} x, Opt{float} y, Opt{float} w, Opt{float} h) @local
{
    return { x.or(0), y.or(0), w.or(0), h.or(0) };
}

fn Opt{Vec2} normalize(Vec2 v) @local
{
    Vec2 unit;
    if (!v.normalize(&unit))
    {
        return {};
    }
    return { .value = unit, .present = true };
}

fn char channel(Lua* lua, int index) @local
{
    double value = lua.check_number(index);
    if (value < 0 || value > 255 || trunc(value) != value)
    {
        lua.arg_error(index, "expected color channel between 0 and 255");
    }
    return (char)value;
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
            color = math::color_from_hex((uint)(long)packed);
        case 3:
        case 4:
            color = { channel(lua, 1), channel(lua, 2), channel(lua, 3), lua.top() == 4 ? channel(lua, 4) : 255 };
        default:
            lua.raise("Color.new expects zero, one, three, or four arguments");
    }
    lua.pack(color);
    return 1;
}

fn Opt{Color} named_color(String name) @local
{
    switch (name)
    {
        case "lightgray": return { math::COLOR_LIGHTGRAY, true };
        case "gray": return { math::COLOR_GRAY, true };
        case "darkgray": return { math::COLOR_DARKGRAY, true };
        case "yellow": return { math::COLOR_YELLOW, true };
        case "gold": return { math::COLOR_GOLD, true };
        case "orange": return { math::COLOR_ORANGE, true };
        case "pink": return { math::COLOR_PINK, true };
        case "red": return { math::COLOR_RED, true };
        case "maroon": return { math::COLOR_MAROON, true };
        case "green": return { math::COLOR_GREEN, true };
        case "lime": return { math::COLOR_LIME, true };
        case "darkgreen": return { math::COLOR_DARKGREEN, true };
        case "skyblue": return { math::COLOR_SKYBLUE, true };
        case "blue": return { math::COLOR_BLUE, true };
        case "darkblue": return { math::COLOR_DARKBLUE, true };
        case "purple": return { math::COLOR_PURPLE, true };
        case "violet": return { math::COLOR_VIOLET, true };
        case "darkpurple": return { math::COLOR_DARKPURPLE, true };
        case "beige": return { math::COLOR_BEIGE, true };
        case "brown": return { math::COLOR_BROWN, true };
        case "darkbrown": return { math::COLOR_DARKBROWN, true };
        case "white": return { math::COLOR_WHITE, true };
        case "black": return { math::COLOR_BLACK, true };
        case "blank": return { math::COLOR_BLANK, true };
        case "magenta": return { math::COLOR_MAGENTA, true };
        default: return {};
    }
}

<* A named color is a fresh mutable table on every read. *>
fn int color_index(Lua* lua) @local
{
    lua.pack(named_color(lua.check_string(2)));
    return 1;
}
