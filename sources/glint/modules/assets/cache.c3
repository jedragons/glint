module glint::modules::assets;

typedef Cache = void;

alias LoadFn = fn bool(Allocator* alloc, void* instance, ZString path, void* user);
alias ReloadFn = fn bool(Allocator* alloc, void* instance, ZString path, void* user);
alias UnloadFn = fn void(Allocator* alloc, void* instance, void* user);

extern fn Cache* create(Allocator* alloc) @cname("gasset_Cache_create");
extern fn void destroy(Allocator* alloc, Cache* cache) @cname("gasset_Cache_destroy");
extern fn bool busy(Cache* cache) @cname("gasset_Cache_busy");
extern fn bool register(
    Allocator* alloc,
    Cache* cache,
    ZString type,
    usz instance_size,
    LoadFn load,
    ReloadFn reload,
    UnloadFn unload,
    void* user
) @cname("gasset_Cache_register");
extern fn bool unregister(Allocator* alloc, Cache* cache, ZString type) @cname("gasset_Cache_unregister");
extern fn void* load(Allocator* alloc, Cache* cache, ZString type, ZString path) @cname("gasset_Cache_load");
extern fn void* get(Cache* cache, ZString type, ZString path) @cname("gasset_Cache_get");
extern fn bool contains(Cache* cache, ZString type, ZString path) @cname("gasset_Cache_contains");
extern fn bool reload(Allocator* alloc, Cache* cache, ZString type, ZString path) @cname("gasset_Cache_reload");
extern fn bool watch(Allocator* alloc, Cache* cache, ZString type, ZString path, ZString native_path) @cname("gasset_Cache_watch");
extern fn void poll(Allocator* alloc, Cache* cache) @cname("gasset_Cache_poll");
