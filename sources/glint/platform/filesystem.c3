module glint::platform::fs;

enum Result : int
{
    OK,
    UNAVAILABLE,
    ERROR,
    OOM,
}

alias EntryFn = fn bool(ZString name, void* user);

extern fn char* working_directory(Allocator* alloc) @cname("gfs_working_directory");
extern fn bool exists(Allocator* alloc, ZString path) @cname("gfs_exists");
extern fn Result read(Allocator* alloc, ZString path, void** out, usz* size) @cname("gfs_read");
extern fn Result list(Allocator* alloc, ZString path, EntryFn visit, void* user) @cname("gfs_list");
