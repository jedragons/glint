module glint::math;
import glint::meta, luau;

struct Rect meta::@Value("Rect") luau::@Table
{
    float x;
    float y;
    float w;
    float h;
}

macro Rect.statics(Rect* $unused = null) => meta::@statics(rect_new);

fn Rect rect_new(float x = 0, float y = 0, float w = 0, float h = 0) meta::@Name("new") meta::@ZeroDefaults
{
    return { x, y, w, h };
}
