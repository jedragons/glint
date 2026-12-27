module glint::modules::window;
import luau;

alias FrameTimeFn = fn float(void* user);

struct Clock @local
{
    FrameTimeFn frame_time;
    void* user;
}

struct WindowHandle @local luau::@Type("glint.Window")
{
    char reserved;
}

fn float WindowHandle.get_dt(&self, Ctx{Clock} ctx) luau::@Get("dt")
{
    return ctx.ptr.frame_time ? ctx.ptr.frame_time(ctx.ptr.user) : frame_time();
}

fn double WindowHandle.get_time(&self) luau::@Get("time") => time();
fn int WindowHandle.get_width(&self) luau::@Get("width") => width();
fn int WindowHandle.get_height(&self) luau::@Get("height") => height();

extern fn float frame_time() @local @cname("gplatform_frame_time");
extern fn double time() @local @cname("gplatform_time");
extern fn int width() @local @cname("gplatform_width");
extern fn int height() @local @cname("gplatform_height");

<* The clock and user data must outlive the VM. A null clock selects platform timing. *>
fn bool bind(Allocator* allocator, Lua* lua, FrameTimeFn clock, void* user) @export("gwindow_bindings_bind")
{
    if (!lua) return false;
    Clock* ctx = lua.create_userdata(Clock);
    *ctx = { clock, user };
    lua.register_type(WindowHandle, lua.top());
    lua.pop();
    lua.create_userdata(WindowHandle);
    lua.set_global("window");
    lua.create_table();
    lua.set_global("Window");
    return true;
}

<* Leave one VM diagnostic on a failed installation. *>
fn bool install(Allocator* allocator, Lua* lua, FrameTimeFn clock, void* user) @export("gwindow_bindings_install")
{
    Clock ctx = { clock, user };
    return lua && @ok(lua.exec_raw(&install_protected, &ctx));
}

fn int install_protected(Lua* lua) @local
{
    Clock* ctx = lua.context();
    bind(null, lua, ctx.frame_time, ctx.user);
    return 0;
}
