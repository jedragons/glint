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

### Luau modules and hot reload

Use `require` in a behavior or another module. For example, the timer imports
[a function](examples/basic/tickMessage.luau) that formats its log message:

```luau
local tickMessage = require("@game/tickMessage")
```

Two built-in **require aliases** work from any script:

- `@game/` starts at the virtual filesystem root (`/`), normally `asset_root`.
- `@glint/` starts at `/glint/`. Put shared Luau modules in `glint/` under the
  asset root or mount a separate directory at `/glint`.

For editor completion, mirror those paths in a [`.luaurc`](examples/basic/.luaurc)
at the asset root. If you use a separate mount, point the `glint` alias at its
directory. Glint resolves the aliases at runtime without reading `.luaurc`.

Relative imports (`./` and `../`) start at the calling file. Inside an `init`
file, `./` addresses siblings of the package and `@self/` addresses its children.
Glint tries `.luau`, `.lua`, `/init.luau`, then `/init.lua`. Each module returns
a non-nil value, cached by virtual path across relative and aliased imports.
Behavior scripts must return tables.

Edit `tickMessage.luau` while the basic example runs. The next tick uses the
new message without restarting the timer. Glint watches files backed by native
paths and re-evaluates changed modules and their importers before the next
update. Edits from the same frame are applied together. If initialization
fails, the previous exports and callbacks stay active until another watched
file changes. `setup` does not run again.

Keep persistent state on entities. Module locals are recreated, and values
saved elsewhere still refer to the old exports. Keep module initialization
free of side effects: changes to globals or game state cannot be rolled back.
Attach behaviors from callbacks; attachments are blocked during reload.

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
