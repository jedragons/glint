module glint;
import glint::runtime;

alias RunEndFn = fn void(Allocator* alloc, Game* game, bool ok, void* user);

extern fn Config entry(int argc, char** argv) @cname("glint_main");
