module glint::math;
import glint::meta, luau;

struct Vec2 meta::@Value("Vec2") luau::@Table luau::@Type("glint.Vec2")
{
    float x luau::@Field;
    float y luau::@Field;
}

macro Vec2.statics(Vec2* $unused = null) => meta::@statics(vec_new, vec_zero, vec_dot);

fn Vec2 vec_new(float x = 0, float y = 0) meta::@Name("new") meta::@ZeroDefaults => { x, y };
fn Vec2 vec_zero() meta::@Name("zero") => {};
fn float vec_dot(Vec2 a, Vec2 b) meta::@Name("dot") => a.x * b.x + a.y * b.y;

extern fn float hypotf(float x, float y) @local @cname("hypotf");

fn Vec2 Vec2.add(self, Vec2 other) => { self.x + other.x, self.y + other.y };
fn Vec2 Vec2.sub(self, Vec2 other) => { self.x - other.x, self.y - other.y };
fn Vec2 Vec2.mul(self, Vec2 other) => { self.x * other.x, self.y * other.y };
fn Vec2 Vec2.div(self, Vec2 other) => { self.x / other.x, self.y / other.y };
fn Vec2 Vec2.scale(self, float factor) => { self.x * factor, self.y * factor };
fn float Vec2.length(self) => hypotf(self.x, self.y);

fn bool Vec2.normalize(self, Vec2* out)
{
    float len = self.length();
    if (len == 0.0f || out == null)
    {
        return false;
    }
    *out = { self.x / len, self.y / len };
    return true;
}

<* Read both fields before pushing a result. Indexing a view can invoke its metamethod. *>
fn void Vec2.from_lua(&self, Lua* lua, int index)
{
    index = lua.absolute(index);
    if (!lua.is_table(index) && !lua.is_userdata(index))
    {
        lua.arg_error(index, "expected a Vec2");
    }
    lua.get_field(index, "x");
    self.x = lua.check_float(-1);
    lua.pop();
    lua.get_field(index, "y");
    self.y = lua.check_float(-1);
    lua.pop();
}
