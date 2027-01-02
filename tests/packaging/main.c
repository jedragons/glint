#include <glint/glint.h>

extern int gtest_load_chunk(void);
extern int gtest_lua_version(void);
extern int gtest_quickjs_runtime(void);

int main(int argc, char** argv) {
    (void)argv;
    grender_Texture texture = {0};
    gjson_Value value = {0};
    (void)texture;
    (void)value;
    // Exercise the full static link without opening a window when run normally.
    if (argc > 1) {
        galloc_Allocator* alloc = galloc_malloc_allocator();
        glint_Config config = {0};
        glint_Game* game = glint_new(alloc, &config);
        glint_destroy(alloc, game);
    }

    // Pull all three VMs into this executable to catch symbol collisions.
    return gtest_quickjs_runtime() || gtest_lua_version() || gtest_load_chunk();
}
