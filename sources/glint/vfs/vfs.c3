module glint::vfs;
import glint::platform::fs;

typedef Vfs = void;
alias EntryFn = fn bool(ZString name, void* user);
alias PointsFn = fn bool(ZString point, void* user);
alias ListFn = fn bool(ZString path, void* user);

alias ExistsFn = fn bool(Allocator* alloc, void* context, ZString path);
alias ReadFn = fn void*(Allocator* alloc, void* context, ZString path, usz* size);
alias ListDirFn = fn bool(Allocator* alloc, void* context, ZString path, EntryFn visit, void* user);
alias RealPathFn = fn char*(Allocator* alloc, void* context, ZString path);
alias DestroyFsFn = fn void(Allocator* alloc, void* context);

struct Filesystem
{
    void* context;
    ExistsFn exists;
    ReadFn read;
    ListDirFn list;
    RealPathFn real_path;
    DestroyFsFn destroy;
}

fn char* get_working_directory(Allocator* alloc) @export("gvfs_get_working_directory")
{
    return fs::working_directory(alloc);
}

extern fn Vfs* create(Allocator* alloc) @cname("gvfs_create");
extern fn void destroy(Allocator* alloc, Vfs* vfs) @cname("gvfs_destroy");
extern fn bool mount(Allocator* alloc, Vfs* vfs, ZString point, ZString directory) @cname("gvfs_mount");
extern fn bool mount_filesystem(Allocator* alloc, Vfs* vfs, ZString point, Filesystem filesystem) @cname("gvfs_mount_filesystem");
extern fn void* read(Allocator* alloc, Vfs* vfs, ZString path, usz* size) @cname("gvfs_read");
extern fn char* read_str(Allocator* alloc, Vfs* vfs, ZString path) @cname("gvfs_read_str");
extern fn bool exists(Allocator* alloc, Vfs* vfs, ZString path) @cname("gvfs_exists");
extern fn bool points(Vfs* vfs, PointsFn visit, void* user) @cname("gvfs_points");
extern fn bool list(Allocator* alloc, Vfs* vfs, ZString path, ListFn visit, void* user) @cname("gvfs_list");
extern fn char* real_path(Allocator* alloc, Vfs* vfs, ZString path) @cname("gvfs_real_path");
