module glint::platform::render;
import glint::math;

struct Texture
{
    uint id;
    int width;
    int height;
    int mipmaps;
    int format;
}

struct TextureDrawParams
{
    Rect source;
    Rect dest;
    Vec2 origin;
    float rotation;
    Color tint;
}

extern fn void begin_drawing() @cname("gplatform_begin_drawing");
extern fn void end_drawing() @cname("gplatform_end_drawing");
extern fn Texture texture_load(ZString filetype, void* data, usz size) @cname("gplatform_texture_load");
extern fn bool texture_valid(Texture texture) @cname("gplatform_texture_valid");
extern fn void texture_unload(Texture texture) @cname("gplatform_texture_unload");
extern fn void draw_texture(Texture texture, TextureDrawParams params) @cname("gplatform_draw_texture");
extern fn void clear_background(Color color) @cname("gplatform_clear_background");
