module glint::vfs;

// Matches galloc_Allocator in glint/core/alloc.h.
struct Allocator
{
    void* data;
    void* ftable;
}

extern fn char* gfs_working_directory(Allocator alloc);

fn char* gvfs_get_working_directory(Allocator alloc) @export("gvfs_get_working_directory")
{
    return gfs_working_directory(alloc);
}
