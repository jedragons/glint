module glint::math;
import glint::meta;
import std::math;

struct Vec2 @Value("glint.Vec2") @FieldConstructor
{
    float x;
    float y;
}

macro Vec2.statics(
    Vec2* $unused = null
) => meta::@statics(
    vec_zero,
    vec_dot,
);

fn Vec2 vec_zero() @Name("zero") => {};

fn float vec_dot(Vec2 a, Vec2 b) @Name("dot") => a.x * b.x + a.y * b.y;

fn Vec2 Vec2.add(self, Vec2 other) @Add => { self.x + other.x, self.y + other.y };

fn Vec2 Vec2.sub(self, Vec2 other) @Sub => { self.x - other.x, self.y - other.y };

fn Vec2 Vec2.mul(self, Vec2 other) @Mul => { self.x * other.x, self.y * other.y };

fn Vec2 Vec2.div(self, Vec2 other) @Div => { self.x / other.x, self.y / other.y };

fn Vec2 Vec2.scale(self, float factor) @Method => { self.x * factor, self.y * factor };

fn float Vec2.length(self) @Method => std::math::sqrt(self.length_squared());

fn float Vec2.length_squared(self) @Method => self.x * self.x + self.y * self.y;

fn Vec2? Vec2.normalize(self) @Method @NilOn(meta::NIL)
{
    float len = self.length();

    if (len == 0.0f)
    {
        return meta::NIL~;
    }

    return (Vec2){ self.x / len, self.y / len };
}
