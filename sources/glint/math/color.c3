module glint::math;
import glint::meta;

struct Color @Value("glint.Color")
{
    char r;
    char g;
    char b;
    char a;
}

macro Color.statics(
    Color* $unused = null,
) => meta::@statics(
    color_from_hex,
    color_from_rgb,
    color_from_rgba,
    color_from_hsv,
);

macro Color.constants(
    Color* $unused = null
) => {
    { "lightgray", &math::COLOR_LIGHTGRAY },
    { "gray", &math::COLOR_GRAY },
    { "darkgray", &math::COLOR_DARKGRAY },
    { "yellow", &math::COLOR_YELLOW },
    { "gold", &math::COLOR_GOLD },
    { "orange", &math::COLOR_ORANGE },
    { "pink", &math::COLOR_PINK },
    { "red", &math::COLOR_RED },
    { "maroon", &math::COLOR_MAROON },
    { "green", &math::COLOR_GREEN },
    { "lime", &math::COLOR_LIME },
    { "darkgreen", &math::COLOR_DARKGREEN },
    { "skyblue", &math::COLOR_SKYBLUE },
    { "blue", &math::COLOR_BLUE },
    { "darkblue", &math::COLOR_DARKBLUE },
    { "purple", &math::COLOR_PURPLE },
    { "violet", &math::COLOR_VIOLET },
    { "darkpurple", &math::COLOR_DARKPURPLE },
    { "beige", &math::COLOR_BEIGE },
    { "brown", &math::COLOR_BROWN },
    { "darkbrown", &math::COLOR_DARKBROWN },
    { "white", &math::COLOR_WHITE },
    { "black", &math::COLOR_BLACK },
    { "blank", &math::COLOR_BLANK },
    { "magenta", &math::COLOR_MAGENTA },
};

<* Unpack 0xRRGGBBAA. *>
fn Color color_from_hex(uint hex) @Name("hex")
{
    return {
        .r = (char)((hex >> 24) & 0xff),
        .g = (char)((hex >> 16) & 0xff),
        .b = (char)((hex >> 8) & 0xff),
        .a = (char)(hex & 0xff),
    };
}

<* Construct from r, g, b, setting a=255 *>
fn Color color_from_rgb(char r, char g, char b) @Name("rgb")
{
    return {
        .r = r,
        .g = g,
        .b = b,
        .a = 255,
    };
}

<* Construct from r, g, b, a *>
fn Color color_from_rgba(char r, char g, char b, char a) @Name("rgba")
{
    return {
        .r = r,
        .g = g,
        .b = b,
        .a = a,
    };
}

<* Convert HSV into Color *>
fn Color color_from_hsv(float hue, float saturation, float value) @Name("hsv")
{
    hue %= 360.0f;
    if (hue < 0.0f) hue += 360.0f;

    Color color = { .r = 0, .g = 0, .b = 0, .a = 255 };

    // Red channel
    float k = (5.0f + hue / 60.0f) % 6.0f;
    float t = 4.0f - k;
    k = (t < k) ? t : k;
    k = (k < 1) ? k : 1;
    k = (k > 0) ? k : 0;
    color.r = (char)((value - value * saturation * k) * 255.0f);

    // Green channel
    k = (3.0f + hue / 60.0f) % 6;
    t = 4.0f - k;
    k = (t < k) ? t : k;
    k = (k < 1) ? k : 1;
    k = (k > 0) ? k : 0;
    color.g = (char)((value - value * saturation * k) * 255.0f);

    // Blue channel
    k = (1.0f + hue / 60.0f) % 6;
    t = 4.0f - k;
    k = (t < k) ? t : k;
    k = (k < 1) ? k : 1;
    k = (k > 0) ? k : 0;
    color.b = (char)((value - value * saturation * k) * 255.0f);

    return color;
}

const Color COLOR_BEIGE      = { 211, 176, 131, 255 };
const Color COLOR_BLACK      = { 0, 0, 0, 255 };
const Color COLOR_BLANK      = { 0, 0, 0, 0 };
const Color COLOR_BLUE       = { 0, 121, 241, 255 };
const Color COLOR_BROWN      = { 127, 106, 79, 255 };
const Color COLOR_DARKBLUE   = { 0, 82, 172, 255 };
const Color COLOR_DARKBROWN  = { 76, 63, 47, 255 };
const Color COLOR_DARKGRAY   = { 80, 80, 80, 255 };
const Color COLOR_DARKGREEN  = { 0, 117, 44, 255 };
const Color COLOR_DARKPURPLE = { 112, 31, 126, 255 };
const Color COLOR_GOLD       = { 255, 203, 0, 255 };
const Color COLOR_GRAY       = { 130, 130, 130, 255 };
const Color COLOR_GREEN      = { 0, 228, 48, 255 };
const Color COLOR_LIGHTGRAY  = { 200, 200, 200, 255 };
const Color COLOR_LIME       = { 0, 158, 47, 255 };
const Color COLOR_MAGENTA    = { 255, 0, 255, 255 };
const Color COLOR_MAROON     = { 190, 33, 55, 255 };
const Color COLOR_ORANGE     = { 255, 161, 0, 255 };
const Color COLOR_PINK       = { 255, 109, 194, 255 };
const Color COLOR_PURPLE     = { 200, 122, 255, 255 };
const Color COLOR_RED        = { 230, 41, 55, 255 };
const Color COLOR_SKYBLUE    = { 102, 191, 255, 255 };
const Color COLOR_VIOLET     = { 135, 60, 190, 255 };
const Color COLOR_WHITE      = { 255, 255, 255, 255 };
const Color COLOR_YELLOW     = { 253, 249, 0, 255 };
