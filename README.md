# glint

> /ɡlɪnt/ \[*noun*] &mdash; a small, bright flash of light

A small game engine with an ECS and Luau scripting.

## Building

Install [Baursak](https://github.com/jedragons/baursak) (`bk`), CMake 3.25+, Ninja, C11 and C++17 compilers, and `c3c` (tested with 0.8.7).
Luau and raylib are bundled in [vendor/](vendor/README.md).

```sh
bk configure
bk build
bk test
```

The default build goes into `build/default/`. Pass `release` to all three commands
for an optimized build.

- On Linux, install `wayland-scanner`, `pkg-config`, and the development packages
  for Wayland, xkbcommon, X11, and OpenGL.
- On macOS, use Clang. On Windows with MSVC, use a Visual Studio developer shell.

## Examples

```sh
bk example:run glint_basic
bk example:run glint_atlas
```

See the Luau scripts for the [timer](examples/basic/game.luau) and
[sprite atlas](examples/2d/atlas/game.luau) examples.

## Using Glint in your project

### CMake

Enable C and C++ in your project.

```cmake
add_subdirectory(path/to/glint)
target_link_libraries(your_app PRIVATE Glint::glint)
```

### Xmake

```lua
includes("path/to/glint")
add_requires("glint")

target("your_app")
    add_packages("glint")
```
