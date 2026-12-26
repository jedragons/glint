module glint::vfs;

extern fn char* gfs_working_directory(Allocator* alloc);

fn char* gvfs_get_working_directory(Allocator* alloc) @export("gvfs_get_working_directory")
{
    return gfs_working_directory(alloc);
}
