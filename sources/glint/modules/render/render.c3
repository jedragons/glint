module glint::modules::render;
import glint::math, glint::vfs;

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

extern fn Texture texture_load_memory(ZString filetype, void* data, usz size) @cname("grender_Texture_load_memory");
extern fn Texture texture_load_vfs(Allocator* alloc, Vfs* vfs, ZString path) @cname("grender_Texture_load_vfs");
extern fn bool texture_valid(Texture* texture) @cname("grender_Texture_valid");
extern fn void texture_unload(Texture* texture) @cname("grender_Texture_unload");
extern fn void draw_texture(Texture texture, Vec2 position, Color tint) @cname("grender_draw_texture");
extern fn void draw_texture_params(Texture texture, TextureDrawParams params) @cname("grender_draw_texture_params");
extern fn void clear_background(Color color) @cname("grender_clear_background");
