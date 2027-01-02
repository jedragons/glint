#include <glint/platform/rendering.h>

int gtest_dim2_bindings(const char* root, const char* cache);
void gtest_dim2_draw(gplatform_Texture texture, gplatform_TextureDrawParams params);
void gtest_dim2_unload(gplatform_Texture texture);
gplatform_Texture gtest_dim2_load(const char* type, const void* bytes, size_t size);

int main(int argc, char** argv) {
    return argc == 3 ? gtest_dim2_bindings(argv[1], argv[2]) : 1;
}

gplatform_Texture gplatform_texture_load(const char* type, const void* bytes, size_t size) {
    return gtest_dim2_load(type, bytes, size);
}

bool gplatform_texture_valid(gplatform_Texture texture) {
    return texture.id != 0;
}

void gplatform_texture_unload(gplatform_Texture texture) {
    gtest_dim2_unload(texture);
}

void gplatform_draw_texture(gplatform_Texture texture, gplatform_TextureDrawParams params) {
    gtest_dim2_draw(texture, params);
}

void gplatform_clear_background(gcolor_Color color) {
    (void)color;
}
