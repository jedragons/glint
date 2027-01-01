module glint;
import glint::core, glint::ecs, glint::runtime, glint::vfs;
import glint::modules::core, glint::modules::script, glint::modules::time, glint::modules::vfs;
import glint::modules::window, glint::platform::log, glint::platform::render, glint::platform::window;
import libc, std::io;

struct Game
{
    World* world;
    Modules* modules;
    bool headless;
    char[512] diagnostic;
    Allocator* loop_allocator;
    RunEndFn end;
    void* user;
}

fn Game* new_game(Allocator* alloc, Config* config) @export("glint_new")
{
    if (!alloc || !config || (config.module_count && !config.modules) || (config.mount_count && !config.mounts))
    {
        return null;
    }
    if ((int)config.log_level < 0 || (int)config.log_level > (int)log::Level.FATAL)
    {
        return null;
    }

    Game* game = glint::core::calloc(alloc, 1, Game::size);
    if (!game)
    {
        return null;
    }
    game.headless = config.headless;
    if (config.log_level != DEFAULT)
    {
        log::set_level(config.log_level);
    }
    if (!initialize(game, alloc, config))
    {
        io::eprintfn("glint: %s", error(game));
        destroy(alloc, game);
        return null;
    }
    return game;
}

fn bool destroy(Allocator* alloc, Game* game) @export("glint_destroy")
{
    if (!game)
    {
        return true;
    }
    if (game.modules && !runtime::shutdown(alloc, game.modules))
    {
        return false;
    }

    glint::platform::window::cancel_loop(game);
    if (game.modules && !runtime::free_modules(alloc, game.modules))
    {
        return false;
    }
    if (game.world)
    {
        game.world.free();
    }
    glint::core::free(alloc, game);
    return true;
}

fn bool run(Allocator* alloc, Game* game) @export("glint_run")
    => run_with_completion(alloc, game, null, null);

fn bool run_with_completion(Allocator* alloc, Game* game, RunEndFn end, void* user) @export("glint_run_with_completion")
{
    if (!game)
    {
        return false;
    }
    window::Window* window = game.world.@singleton(window::Window) ?? null;
    if (game.headless || !window || !window.open || glint::platform::window::loop_running())
    {
        fail(game, "could not start game loop");
        if (end)
        {
            end(alloc, game, false, user);
        }
        return false;
    }

    game.loop_allocator = alloc;
    game.end = end;
    game.user = user;
    game.diagnostic[0] = 0;
    return glint::platform::window::run_loop(&run_frame, &run_end, game);
}

fn bool frame(Allocator* alloc, Game* game, float delta_time) @export("glint_frame")
{
    if (!game)
    {
        return false;
    }
    game.diagnostic[0] = 0;
    defer runtime::end_frame(game.modules);

    if (!time::set_frame_delta(game.world, delta_time))
    {
        return fail(game, "could not update frame clock");
    }
    if (!runtime::update(alloc, game.modules))
    {
        return fail(game, runtime::error(game.modules));
    }

    if (!game.headless)
    {
        render::begin_drawing();
        render::clear_background({ 0, 0, 0, 255 });
    }
    bool ok = runtime::render(alloc, game.modules);
    if (!game.headless)
    {
        render::end_drawing();
    }
    return ok || fail(game, runtime::error(game.modules));
}

fn ZString error(Game* game) @export("glint_error")
    => game ? (ZString)&game.diagnostic[0] : "invalid game";

fn World* world(Game* game) @export("glint_world") => game ? game.world : null;

fn Runtime* script(Game* game) @export("glint_script")
{
    if (!game || !game.world)
    {
        return null;
    }
    script::Service* service = game.world.get_context(game.world.find_context("gscript_Service"));
    return service ? service.rt : null;
}

fn Vfs* vfs(Game* game) @export("glint_vfs")
{
    if (!game || !game.world)
    {
        return null;
    }
    glint::modules::vfs::Service* service = game.world.get_context(game.world.find_context("gvfsmod_Service"));
    return service ? service.vfs : null;
}

fn bool initialize(Game* game, Allocator* alloc, Config* config) @local
{
    game.world = ecs::new_world(alloc);
    if (!game.world)
    {
        return fail(game, "could not create world");
    }

    Component settings = game.world.register_context("glint_Config", Config::size, null);
    if (!settings || !game.world.set_context(settings, config) || !time::set_frame_delta(game.world, 0.0f))
    {
        return fail(game, "could not register game configuration");
    }

    game.modules = runtime::new_modules(game.world);
    if (!game.modules)
    {
        return fail(game, "could not initialize game modules");
    }
    if (!runtime::import_module(alloc, game.modules, glint::modules::core::descriptor()))
    {
        return fail(game, "could not import default modules");
    }
    for (usz i = 0; i < config.module_count; i++)
    {
        if (!runtime::import_module(alloc, game.modules, config.modules[i]))
        {
            return fail(game, "could not import module");
        }
    }
    if (!runtime::load(alloc, game.modules))
    {
        return fail(game, runtime::error(game.modules));
    }
    game.world.remove_context(settings);
    return true;
}

fn bool fail(Game* game, ZString message) @local
{
    if (!message)
    {
        message = "unknown error";
    }
    libc::snprintf(&game.diagnostic[0], game.diagnostic.len, "%s", message);
    return false;
}

fn bool run_frame(void* user, float delta) @local
{
    Game* game = user;
    return frame(game.loop_allocator, game, delta);
}

fn void run_end(void* user, bool ok) @local
{
    Game* game = user;
    // Completion can destroy the game synchronously.
    if (game.end)
    {
        game.end(game.loop_allocator, game, ok, game.user);
    }
}
