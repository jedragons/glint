module glint::platform::watch;

typedef Watcher = void;
alias ChangedFn = fn void(ZString path, void* user);

extern fn Watcher* create(Allocator* alloc) @cname("gwatch_create");
extern fn void destroy(Allocator* alloc, Watcher* watcher) @cname("gwatch_destroy");
extern fn bool add(Allocator* alloc, Watcher* watcher, ZString path) @cname("gwatch_add");
extern fn void poll(Watcher* watcher, ChangedFn changed, void* user) @cname("gwatch_poll");
