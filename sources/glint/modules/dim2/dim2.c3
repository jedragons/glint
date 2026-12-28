module glint::modules::dim2;
import glint::ecs, glint::math, glint::modules::assets, glint::vfs, luau;

struct Transform
{
    Vec2 position;
    Vec2 scale;
    Vec2 origin;
    float rotation luau::@Field;
}

extern fn Dim2* new_dim2(World* world, Vfs* vfs, Cache* assets) @cname("gdim2_new");
extern fn bool destroy(Allocator* alloc, Dim2* dim2) @cname("gdim2_destroy");
extern fn bool busy(Dim2* dim2) @cname("gdim2_busy");
extern fn void update(Allocator* alloc, Dim2* dim2, float delta) @cname("gdim2_update");
extern fn void render(Dim2* dim2) @cname("gdim2_render");
