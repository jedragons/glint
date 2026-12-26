module glint::modules::window;
import luau;

alias FrameTimeFn = fn float(void* user);

struct Clock @local
{
    FrameTimeFn frame_time;
    void* user;
}

struct WindowHandle @local @tag("luau", "glint.Window")
{
    char reserved;
}

extern fn float frame_time() @local @cname("gplatform_frame_time");
extern fn double time() @local @cname("gplatform_time");
extern fn int width() @local @cname("gplatform_width");
extern fn int height() @local @cname("gplatform_height");

<* The clock and user data must outlive the VM. A null clock selects platform timing. *>
fn bool bind(Allocator* allocator, State* l, FrameTimeFn clock, void* user) @export("gwindow_bindings_bind")
{
    if (!l) return false;
    Clock* ctx = l.new_userdata(Clock);
    *ctx = { clock, user };
    l.register_type(WindowHandle, { { "__index", &window_index }, { "__newindex", &window_newindex } }, l.top());
    l.pop();
    l.new_userdata(WindowHandle);
    l.set_global("window");
    l.new_table();
    l.set_global("Window");
    return true;
}

<* Leave one VM diagnostic on a failed installation. *>
fn bool install(Allocator* allocator, State* l, FrameTimeFn clock, void* user) @export("gwindow_bindings_install")
{
    Clock ctx = { clock, user };
    return l && @ok(l.protect(&install_protected, &ctx));
}

fn int install_protected(State* l) @local
{
    Clock* ctx = l.context();
    bind(null, l, ctx.frame_time, ctx.user);
    return 0;
}

fn int window_index(State* l) @local
{
    Clock* ctx = l.capture();
    switch (l.check_string(2))
    {
        case "dt": l.push(ctx.frame_time ? ctx.frame_time(ctx.user) : frame_time());
        case "time": l.push(time());
        case "width": l.push(width());
        case "height": l.push(height());
        default: l.push_nil();
    }
    return 1;
}

fn int window_newindex(State* l) @local
{
    l.check_string(2);
    l.raise("Window properties are read-only");
}
