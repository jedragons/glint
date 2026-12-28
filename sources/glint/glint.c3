module glint;
import glint::ecs, glint::modules::script, glint::runtime, glint::vfs;

typedef Game = void;

alias RunEndFn = fn void(Allocator* alloc, Game* game, bool ok, void* user);

extern fn Config entry(int argc, char** argv) @cname("glint_main");
extern fn Game* new_game(Allocator* alloc, Config* config) @cname("glint_new");
extern fn bool destroy(Allocator* alloc, Game* game) @cname("glint_destroy");
extern fn bool frame(Allocator* alloc, Game* game, float delta_time) @cname("glint_frame");
extern fn ZString error(Game* game) @cname("glint_error");
extern fn World* world(Game* game) @cname("glint_world");
extern fn Runtime* script(Game* game) @cname("glint_script");
extern fn Vfs* vfs(Game* game) @cname("glint_vfs");
extern fn bool run(Allocator* alloc, Game* game) @cname("glint_run");
extern fn bool run_with_completion(Allocator* alloc, Game* game, RunEndFn end, void* user) @cname("glint_run_with_completion");
