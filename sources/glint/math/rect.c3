module glint::math;
import glint::meta;

struct Rect @Value("glint.Rect") @FieldConstructor
{
    float x;
    float y;
    float w;
    float h;
}
