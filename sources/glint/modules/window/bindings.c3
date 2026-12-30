module glint::modules::window;
import glint::ecs, glint::meta, glint::modules::script, glint::modules::time, glint::platform::window, luau;

// Keep standalone Lua states on the same property declarations as the ECS module.
attrmacro @Property(name) @local = meta::@Get(name), @LuauGet(name);
attrmacro @LuauGet(name) @local = luau::@Get(name);

struct Window meta::@Singleton("glint.window") luau::@Type("glint.Window")
{
    FrameTimeFn frame_time;
    void* user;
    World* world;
    Component clock;
}

fn void Window.init(&self, World* world) meta::@Constructor
{
    Host* host = world.get_context(world.find_context("gwindow_Host"));
    if (host)
    {
        self.frame_time = host.frame_time;
        self.user = host.user;
    }
    else if (world.get_context(world.find_context("glint_Config")))
    {
        self.world = world;
        self.clock = world.find_context("gtime_FrameTime");
    }
}

fn float Window.get_dt(&self) @Property("dt")
{
    if (self.frame_time) return self.frame_time(self.user);
    if (self.world)
    {
        FrameTime* clock = self.world.get_context(self.clock);
        if (clock) return clock.delta;
    }
    return glint::platform::window::frame_time();
}

fn double Window.get_time(&self) @Property("time") => glint::platform::window::time();
fn int Window.get_width(&self) @Property("width") => glint::platform::window::width();
fn int Window.get_height(&self) @Property("height") => glint::platform::window::height();

fn bool install_world(World* world, Lua* lua) @export("gwindow_bindings_install_world")
{
    if (!world || !lua) return false;
    if (catch world.@bind_singleton(Window)) return false;
    if (@ok(lua.exec_raw(&publish_window, world))) return true;
    world.remove_context(world.find_context(MODULE_NAME));
    return false;
}

fn int publish_window(Lua* lua) @local
{
    World* world = lua.context();
    script::push_singleton(lua, world, world.find_context(MODULE_NAME));
    lua.set_global("window");
    lua.create_table();
    lua.set_global("Window");
    return 0;
}

<* The clock and user data must outlive the VM. A null clock selects platform timing. *>
fn bool bind(Allocator* allocator, Lua* lua, FrameTimeFn clock, void* user) @export("gwindow_bindings_bind")
{
    if (!lua) return false;
    lua.register_type(Window);
    Window* ctx = lua.create_userdata(Window);
    *ctx = { .frame_time = clock, .user = user };
    lua.set_global("window");
    lua.create_table();
    lua.set_global("Window");
    return true;
}

<* Leave one VM diagnostic on a failed installation. *>
fn bool install(Allocator* allocator, Lua* lua, FrameTimeFn clock, void* user) @export("gwindow_bindings_install")
{
    Window ctx = { .frame_time = clock, .user = user };
    return lua && @ok(lua.exec_raw(&install_protected, &ctx));
}

fn int install_protected(Lua* lua) @local
{
    Window* ctx = lua.context();
    bind(null, lua, ctx.frame_time, ctx.user);
    return 0;
}
