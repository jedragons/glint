# glint

> /ɡlɪnt/ \[*noun*] &mdash; a small, bright flash of light

Glint is a small game engine written in C and C3. It uses an entity component
system (ECS) for game state, Luau for scripting, and raylib for graphics and audio.

## Building

Install [just](https://github.com/casey/just), CMake 3.25 or newer, Ninja, a C11
compiler, a C++17 compiler, and `c3c` (tested with 0.8.7). Glint bundles
[Luau and raylib](vendor/README.md).

Run these commands from the repository root.

```sh
just configure
just build
just test
```

The default build writes the engine, examples, and tests to `build/default/`.
Pass `release` to all three commands for an optimized build in `build/release/`.

### Platform notes

- **Linux** — GLFW builds both Wayland and X11 backends. Install `wayland-scanner`,
  `pkg-config`, and the development packages for Wayland, xkbcommon, X11, and OpenGL.
- **macOS** — Use Clang for the Apple Blocks support required by the Cocoa backend.
- **Windows** — Run MSVC presets from a Visual Studio developer shell.
  The ARM64 MinGW preset uses LLVM-MinGW.
- **Cross-compilation** — Install the target SDK and libraries. Set
  `CMAKE_CROSSCOMPILING_EMULATOR` to use a custom test runner.

## Examples

Each command builds and launches a graphical example. The C entry point selects
the initial script. The script returns a `Behavior` table with the hooks it uses.

| Run | Luau source |
| --- | --- |
| `just run-example glint_basic` | [Tick a repeating timer every two seconds](examples/basic/game.luau) |
| `just run-example glint_atlas` | [Draw a static sprite and an animation from one atlas](examples/2d/atlas/game.luau) |

Run `just luau-check` to type-check both examples with
[luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) (tested with 1.70.1).
The [VS Code settings](.vscode/settings.json) configure the standard platform
and load [Glint's global definitions](definitions/glint.d.luau). Use the same
settings in other editors. The 2D globals require the 2D module at runtime.

## Using Glint in your project

### CMake

Enable C and C++ in your project. To build Glint alongside your application,
add its directory and link your executable.

```cmake
add_subdirectory(path/to/glint)
target_link_libraries(your_app PRIVATE Glint::glint)
```

For an installed package, replace `add_subdirectory(...)` with
`find_package(Glint CONFIG REQUIRED)`.

- Link `Glint::glint` if your application provides `main` and manages the game
  through the [C API](sources/glint/glint.h).
- Link `Glint::main` for Glint's graphical game loop. Implement `glint_main`
  to return the game configuration, as in the [basic example](examples/basic/main.c).

When managing the game yourself, pass the same `galloc_Allocator*` to all game
operations. Use `galloc_malloc_allocator()` for the default heap. Keep a custom
allocator and its backing state alive through callbacks and game destruction.

### Xmake

The [local Xmake package](xmake.lua) builds Glint through CMake.

```lua
includes("path/to/glint")
add_requires("glint")

target("your_app")
    add_packages("glint")
```

## Development

Use the same [preset](CMakePresets.json) for all three steps to run a subset of tests.

```sh
just configure script
just build script
just test script
```

| Preset | Coverage |
| --- | --- |
| `ecs` | Entity and component management |
| `script` | Script runtime, entity lifecycle, and behaviors |
| `luau` | Luau compiler, VM, and [raw C3 bindings](vendor/README.md#luau) |

To debug one suite from a full build, run `build/default/tests/glint_suites_test ecs`.
Use `just check` for clang-tidy and Luau checks, and `just fmt` to format C and Luau.
