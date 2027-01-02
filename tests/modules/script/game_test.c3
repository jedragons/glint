module glint::tests::script_game;
import glint, glint::core, glint::ecs, glint::meta, glint::modules::names, glint::runtime;
import std::io;

fn int run(int argc, char** argv) @export("gtest_script_game_run")
{
    if (argc != 2) return 1;
    bool passed = true;
    foreach (path : (ZString[]){ "/actor.luau", "/actor.js", "/actor.lua" })
    {
        if (!exercise((ZString)argv[1], path))
        {
            io::eprintfn("Behavior lifecycle failed for %s", path);
            passed = false;
        }
    }
    return passed ? 0 : 1;
}

fn bool exercise(ZString root, ZString path) @local
{
    Allocator* allocator = core::malloc_allocator();
    // This game module is deliberately absent from the offline built-in catalog.
    int calls;
    runtime::Module gameplay = {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = runtime::Module::size,
        .name = "game.play",
        .user = &calls,
        .bind = &bind_gameplay,
    };
    Config config = {
        .asset_root = root, .initial_script = path, .headless = true,
        .modules = &gameplay, .module_count = 1,
    };
    Game* game = glint::new_game(allocator, &config);
    if (!game) return false;

    World* world = glint::world(game);
    Entity native = names::find(world, "native");
    bool ready = calls == 1 && names::exists(world, "actor") && names::exists(world, "child") && native.alive();
    native.destroy();
    bool ok = ready && !native.alive() && names::exists(world, "detached") &&
        glint::frame(allocator, game, 0.1f) && names::exists(world, "updated") &&
        !names::exists(world, "child") && names::exists(world, "finished");
    return glint::destroy(allocator, game) && ok;
}

fn void bind_gameplay(Binder* binder, void* user) @local
{
    int* calls = user;
    (*calls)++;
    binder.@declare(Score);
}

struct Score meta::@Value("Score") meta::@FieldConstructor
{
    int points;
}
