module glint::modules::dim2;
import glint::vfs;

extern fn char* asset_texture_path(Allocator* alloc, ZString path) @private @cname("gdim2__asset_texture_path");
extern fn bool asset_read(Allocator* alloc, Vfs* vfs, ZString path, Atlas* atlas) @private @cname("gdim2__asset_read");
