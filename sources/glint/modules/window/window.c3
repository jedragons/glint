module glint::modules::window;
import glint::ecs, glint::meta, glint::modules::time, glint::platform::window, glint::runtime;

faultdef OPEN_FAILED;

struct Window meta::@Singleton(MODULE_NAME)
{
    World* world;
    bool open;
}

fn void? Window.init(&self, World* world) meta::@Constructor
{
    self.world = world;
    Config* config = world.get_context(world.find_context("glint_Config"));
    if (!config || config.headless)
    {
        return;
    }

    self.open = glint::platform::window::open(
        config.width > 0 ? config.width : 800,
        config.height > 0 ? config.height : 600,
        config.title ? config.title : (ZString)"glint",
        config.vsync,
        config.resizable,
        config.fps > 0 ? config.fps : 0
    );
    if (!self.open)
    {
        return OPEN_FAILED~;
    }
}

fn void Window.destroy(&self) meta::@Destructor
{
    if (self.open)
    {
        glint::platform::window::close();
    }
}

fn float Window.get_dt(&self) meta::@Get("dt")
    => time::frame_delta(self.world, &glint::platform::window::frame_time);

fn double Window.get_time(&self) meta::@Get("time") => glint::platform::window::time();

fn int Window.get_width(&self) meta::@Get("width") => glint::platform::window::width();

fn int Window.get_height(&self) meta::@Get("height") => glint::platform::window::height();
