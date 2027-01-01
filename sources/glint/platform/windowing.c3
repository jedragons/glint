module glint::platform::window;

alias FrameFn = fn bool(void* user, float delta);
alias LoopEndFn = fn void(void* user, bool ok);

extern fn bool run_loop(FrameFn frame, LoopEndFn end, void* user) @cname("gplatform_run_loop");
extern fn bool loop_running() @cname("gplatform_loop_running");
extern fn void cancel_loop(void* user) @cname("gplatform_cancel_loop");
extern fn bool open(int width, int height, ZString title, bool vsync, bool resizable, int fps) @cname("gplatform_window_open");
extern fn void close() @cname("gplatform_window_close");
extern fn bool ready() @cname("IsWindowReady");
extern fn bool should_close() @cname("gplatform_window_should_close");
extern fn float frame_time() @cname("gplatform_frame_time");
extern fn double time() @cname("gplatform_time");
extern fn int width() @cname("gplatform_width");
extern fn int height() @cname("gplatform_height");
