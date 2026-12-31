#include <glint/glint.h>
#include <lualib.h>
#include <quickjs.h>

extern int gtest_load_chunk(lua_State* lua);
extern double glint_lua_version(lua_State* state);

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

    JSRuntime* runtime = JS_NewRuntime();
    if (runtime == NULL) {
        return 1;
    }
    JS_FreeRuntime(runtime);

    // Pull Lua and Luau into this executable to catch symbol collisions.
    if (glint_lua_version(NULL) != 505.0) {
        return 1;
    }

    lua_State* lua = luaL_newstate();
    if (lua == NULL) {
        return 1;
    }
    const int status = gtest_load_chunk(lua);
    lua_close(lua);
    return status;
}
