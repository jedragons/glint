# glint

> /ɡlɪnt/ \[*noun*] &mdash; a small, bright flash of light

Simple Game Engine with ECS and Luau Scripting

## Building

Building Glint requires CMake, a C compiler, a C++17 compiler for Luau and `c3c` (tested with 0.8.7).
The presets use Ninja.

Glint bundles Luau and raylib under `vendor/`. To test the Luau compiler, VM
and [raw C3 bindings](vendor/README.md#luau) independently, run

```bash
just configure luau
just build luau
just test luau
```

The script preset runs the C runtime, entity lifecycle and behavior tests against
the C3 script module, ECS, asset cache and virtual filesystem.

```bash
just configure script
just build script
just test script
```

The full engine commands are

```bash
just configure
just build
just test
```

These commands default to `build/default/`. To debug one engine suite directly, run
for example `build/default/tests/glint_suites_test ecs`.

- On Linux, the bundled GLFW builds both Wayland and X11 backends. Install `wayland-scanner`,
  `pkg-config`, and the development files for Wayland, xkbcommon and X11.
- On macOS, use Clang. The vendored Cocoa code uses Apple Blocks, which Homebrew GCC cannot compile.
- Cross builds need the target SDK and libraries. The Windows ARM64 MinGW preset uses LLVM-MinGW.
  Set `CMAKE_CROSSCOMPILING_EMULATOR` to run cross-built tests with a custom runner.

## Examples

Building the project also builds the examples under `examples/` (`basic`, `2d/atlas`).
Run one directly from the build output:

```bash
./build/default/examples/glint_basic
```

or through just, which also makes sure it is built first:

```bash
just run-example glint_basic
```

## Checking Luau scripts

Both examples use strict Luau and return a typed `Behavior` table.
The [basic example](examples/basic/game.luau) ticks a repeating timer.
The [atlas example](examples/2d/atlas/game.luau) loads one atlas for a static sprite and an animation.
Run `just luau-check` with [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp)
(tested with 1.70.1). This check also runs as part of `just check`.

The VS Code workspace configures luau-lsp for the examples. In other editors,
select the standard platform and load [Glint's definitions](definitions/glint.d.luau)
as a global definition file. The 2D globals require the 2D module at runtime.

## Using glint in your own project

The C API takes a borrowed `galloc_Allocator*` handle. Use
`galloc_Allocator* alloc = galloc_malloc_allocator();` for the default heap.
Pass the same handle to game creation, frame and loop calls, and destruction.
If you supply a C3 allocator, keep its handle and backing state alive for that entire time.

### CMake

Enable C and C++ in your project, add glint as a subdirectory and link against the `glint` target.

```cmake
add_subdirectory(path/to/glint)
target_link_libraries(your-app PRIVATE glint)
```

### Xmake

The root `xmake.lua` exposes a package that wraps this repository's own CMake build, so xmake based
projects can depend on it directly, without going through xmake-repo.

```lua
includes("path/to/glint")
add_requires("glint")

target("your-app")
    add_packages("glint")
```
