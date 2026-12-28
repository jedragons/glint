module glint::modules::render;
import glint::math, glint::runtime;

alias DrawTextureFn = fn void(Texture, TextureDrawParams);
alias ClearBackgroundFn = fn void(Color);

struct Service
{
    DrawTextureFn draw_texture;
    ClearBackgroundFn clear_background;
    bool module_owned;
}

extern fn Module descriptor() @cname("grender_module");
