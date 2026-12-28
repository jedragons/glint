module glint::math;
import luau;

struct Color luau::@Table
{
    char r;
    char g;
    char b;
    char a;
}

<* Unpack 0xRRGGBBAA. *>
fn Color color_from_hex(uint hex)
{
    return {
        .r = (char)((hex >> 24) & 0xff),
        .g = (char)((hex >> 16) & 0xff),
        .b = (char)((hex >> 8) & 0xff),
        .a = (char)(hex & 0xff),
    };
}

const Color COLOR_BEIGE      = { 211, 176, 131, 255 };
const Color COLOR_BLACK      = {   0,   0,   0, 255 };
const Color COLOR_BLANK      = {   0,   0,   0,   0 };
const Color COLOR_BLUE       = {   0, 121, 241, 255 };
const Color COLOR_BROWN      = { 127, 106,  79, 255 };
const Color COLOR_DARKBLUE   = {   0,  82, 172, 255 };
const Color COLOR_DARKBROWN  = {  76,  63,  47, 255 };
const Color COLOR_DARKGRAY   = {  80,  80,  80, 255 };
const Color COLOR_DARKGREEN  = {   0, 117,  44, 255 };
const Color COLOR_DARKPURPLE = { 112,  31, 126, 255 };
const Color COLOR_GOLD       = { 255, 203,   0, 255 };
const Color COLOR_GRAY       = { 130, 130, 130, 255 };
const Color COLOR_GREEN      = {   0, 228,  48, 255 };
const Color COLOR_LIGHTGRAY  = { 200, 200, 200, 255 };
const Color COLOR_LIME       = {   0, 158,  47, 255 };
const Color COLOR_MAGENTA    = { 255,   0, 255, 255 };
const Color COLOR_MAROON     = { 190,  33,  55, 255 };
const Color COLOR_ORANGE     = { 255, 161,   0, 255 };
const Color COLOR_PINK       = { 255, 109, 194, 255 };
const Color COLOR_PURPLE     = { 200, 122, 255, 255 };
const Color COLOR_RED        = { 230,  41,  55, 255 };
const Color COLOR_SKYBLUE    = { 102, 191, 255, 255 };
const Color COLOR_VIOLET     = { 135,  60, 190, 255 };
const Color COLOR_WHITE      = { 255, 255, 255, 255 };
const Color COLOR_YELLOW     = { 253, 249,   0, 255 };
