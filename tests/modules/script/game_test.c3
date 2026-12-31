module glint::tests::script_game;
import glint, glint::core, glint::ecs, glint::modules::names, glint::runtime;
import std::io;

fn int run(int argc, char** argv) @export("gtest_script_game_run")
{
    if (argc != 2) return 1;
    foreach (path : (ZString[]){ "/actor.js", "/actor.lua" })
    {
        if (!exercise((ZString)argv[1], path))
        {
            io::eprintfn("Behavior lifecycle failed for %s", path);
            return 1;
        }
    }
    return 0;
}

fn bool exercise(ZString root, ZString path) @local
{
    Allocator* allocator = core::malloc_allocator();
    Config config = { .asset_root = root, .initial_script = path, .headless = true };
    Game* game = glint::new_game(allocator, &config);
    if (!game) return false;

    World* world = glint::world(game);
    bool ok = names::exists(world, "actor") && names::exists(world, "child") &&
        glint::frame(allocator, game, 0.1f) && names::exists(world, "updated") &&
        !names::exists(world, "child") && names::exists(world, "finished");
    return glint::destroy(allocator, game) && ok;
}
