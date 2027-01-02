Follow [STYLEGUIDE.md](STYLEGUIDE.md) when writing C and C3 code.
Keep handwritten Luau declarations at the top of `definitions/glint.d.luau`.
When migrating a type, remove its handwritten declaration and declare it in the
owning `Module` descriptor's `bind` hook. Game startup binds imported modules.
Use fully qualified component tags such as `meta::@Component("game.Health")`.
`binder.@declare(Health)` exposes `Health` to scripts and keeps `game.Health` in the ECS.
List new built-ins in `sources/glint/modules/catalog.c3` for offline export. Run `bk definitions`
to refresh the generated section for editors and `bk luau:check` to check examples.

Declare all reflected methods of a type in one `.c3` file, in the intended API
order. Include property accessors and `@Alive` in that file. C3 can enumerate
methods from separate files in different orders, changing the generated definitions.

Keep concrete VM imports, headers and API names in the matching
`sources/glint/modules/script/backends/{lua,luau,quickjs}/` directory. Put direct
VM tests in the corresponding `backends/` directory under `tests/modules/script/`
or `tests/packaging/`. Use the scripting runtime elsewhere. `glint_vm_boundary`
checks `sources/`, `tools/` and `tests/` in CI.

## Working with C3

When changing a system implemented in C, migrate it to C3. There is no requirement
to preserve its C API. Migrate affected C callers and tests to C3 as well.
At remaining C boundaries, use `extern fn` to call C and `@export("c_symbol_name")`
to implement the symbol named in the header.
Pass matching structs by value when the header does. Preserve field order, field types,
and the caller's allocator and ownership rules. See [vfs.c3](sources/glint/vfs/vfs.c3)
and its [C header](sources/glint/vfs/vfs.h).

The [C3 project](project.json) discovers engine files under `sources/` and
test-only files under `tests/`. Use `dir/**` or individual paths for new roots.
`c3c build glint` builds the C3 object alone; `bk build` also links the native
dependencies. Keep project target names in sync with `glint_compile_c3(target)`.

Engine C3 code can use the C3 standard library. Keep C strings as pointers
at the ABI boundary. A C3 slice carries a length as well as a pointer.
Check platform-dependent integer widths when translating declarations. For example,
C3 `long` is 64 bits, while C `long` is 32 bits on 64-bit Windows.
See the [C interoperability reference](https://c3-lang.org/language-common/cinterop/)
and [guide for C programmers](https://c3-lang.org/c-to-c3/a-guide-for-c-programmers/).

## Target platforms

Consider these targets when making platform and ABI decisions.

### Tier 1: Working toward support now

- Linux: x86_64 and arm64
- macOS: arm64
- Windows: x86_64 and arm64
- Android: arm64
- Emscripten: wasm32

### Tier 2: Planned in the near future

- iOS/iPadOS: arm64

### Tier 3: Planned in the distant future

- PS4/PS5: x86_64
- Xbox Series S/X: x86_64
- Nintendo Switch: arm64

## Build and test commands

Use `bk` (Baursak, configured in [baursak.lua](baursak.lua)) from the repository root for configuring, building and testing.
Use these tasks instead of invoking CMake or CTest directly.
Configure first, then build and test with the same preset name:

```sh
bk configure
bk build
bk test

bk configure release
bk build release
bk test release
```

All three tasks accept an optional preset, defaulting to `default`.
Unsuffixed names and `-debug` use Debug. `-release` uses RelWithDebInfo,
except Emscripten, which uses MinSizeRel. `debug` and `release` use the host compiler.
Each preset writes to `build/<preset>/`, including `compile_commands.json`.
Clangd and `bk tidy` use `build/default/`.

Preset names describe the target, not the host. Conditions gate compatible hosts.
Linux and macOS native presets require that host OS. Windows MSVC/GCC presets
require Windows. Windows MinGW and Emscripten presets work on Linux, macOS and
Windows with the matching toolchain installed. These lists cover Tier 1 except Android.
See the [build notes](README.md#building) for platform requirements.

### Host defaults

| Configure | Build |
| --- | --- |
| `bk configure default` | `bk build default` |
| `bk configure default-debug` | `bk build default-debug` |
| `bk configure default-release` | `bk build default-release` |
| `bk configure debug` | `bk build debug` |
| `bk configure release` | `bk build release` |

### Linux targets

| Configure | Build |
| --- | --- |
| `bk configure linux-gcc-x86_64` | `bk build linux-gcc-x86_64` |
| `bk configure linux-gcc-x86_64-debug` | `bk build linux-gcc-x86_64-debug` |
| `bk configure linux-gcc-x86_64-release` | `bk build linux-gcc-x86_64-release` |
| `bk configure linux-gcc-arm64` | `bk build linux-gcc-arm64` |
| `bk configure linux-gcc-arm64-debug` | `bk build linux-gcc-arm64-debug` |
| `bk configure linux-gcc-arm64-release` | `bk build linux-gcc-arm64-release` |
| `bk configure linux-clang-x86_64` | `bk build linux-clang-x86_64` |
| `bk configure linux-clang-x86_64-debug` | `bk build linux-clang-x86_64-debug` |
| `bk configure linux-clang-x86_64-release` | `bk build linux-clang-x86_64-release` |
| `bk configure linux-clang-arm64` | `bk build linux-clang-arm64` |
| `bk configure linux-clang-arm64-debug` | `bk build linux-clang-arm64-debug` |
| `bk configure linux-clang-arm64-release` | `bk build linux-clang-arm64-release` |

### macOS targets

| Configure | Build |
| --- | --- |
| `bk configure macos-gcc` | `bk build macos-gcc` |
| `bk configure macos-gcc-debug` | `bk build macos-gcc-debug` |
| `bk configure macos-gcc-release` | `bk build macos-gcc-release` |
| `bk configure macos-homebrew-clang` | `bk build macos-homebrew-clang` |
| `bk configure macos-homebrew-clang-debug` | `bk build macos-homebrew-clang-debug` |
| `bk configure macos-homebrew-clang-release` | `bk build macos-homebrew-clang-release` |
| `bk configure macos-clang` | `bk build macos-clang` |
| `bk configure macos-clang-debug` | `bk build macos-clang-debug` |
| `bk configure macos-clang-release` | `bk build macos-clang-release` |

### Windows targets

MSVC requires the matching Visual Studio developer shell. MinGW presets select
the Windows target on any supported desktop host; x86_64 cross tests use Wine.

| Configure | Build |
| --- | --- |
| `bk configure windows-mingw-x86_64` | `bk build windows-mingw-x86_64` |
| `bk configure windows-mingw-x86_64-debug` | `bk build windows-mingw-x86_64-debug` |
| `bk configure windows-mingw-x86_64-release` | `bk build windows-mingw-x86_64-release` |
| `bk configure windows-mingw-arm64` | `bk build windows-mingw-arm64` |
| `bk configure windows-mingw-arm64-debug` | `bk build windows-mingw-arm64-debug` |
| `bk configure windows-mingw-arm64-release` | `bk build windows-mingw-arm64-release` |
| `bk configure windows-msvc-x86_64` | `bk build windows-msvc-x86_64` |
| `bk configure windows-msvc-x86_64-debug` | `bk build windows-msvc-x86_64-debug` |
| `bk configure windows-msvc-x86_64-release` | `bk build windows-msvc-x86_64-release` |
| `bk configure windows-gcc-x86_64` | `bk build windows-gcc-x86_64` |
| `bk configure windows-gcc-x86_64-debug` | `bk build windows-gcc-x86_64-debug` |
| `bk configure windows-gcc-x86_64-release` | `bk build windows-gcc-x86_64-release` |
| `bk configure windows-msvc-arm64` | `bk build windows-msvc-arm64` |
| `bk configure windows-msvc-arm64-debug` | `bk build windows-msvc-arm64-debug` |
| `bk configure windows-msvc-arm64-release` | `bk build windows-msvc-arm64-release` |
| `bk configure windows-gcc-arm64` | `bk build windows-gcc-arm64` |
| `bk configure windows-gcc-arm64-debug` | `bk build windows-gcc-arm64-debug` |
| `bk configure windows-gcc-arm64-release` | `bk build windows-gcc-arm64-release` |

### Emscripten wasm32

The configure task invokes `emcmake` automatically. Native tests are disabled.

| Configure | Build |
| --- | --- |
| `bk configure emscripten` | `bk build emscripten` |
| `bk configure emscripten-debug` | `bk build emscripten-debug` |
| `bk configure emscripten-release` | `bk build emscripten-release` |

### Tests and other checks

Use `bk test <preset>` after building. Every non-Emscripten preset above has
a matching test preset, including `-debug` and `-release` variants. MinGW
x86_64 cross builds discover Wine automatically on Linux and macOS, with its
graphical crash debugger disabled. Start a persistent server once with
`wineserver -p` in the same `WINEPREFIX` used by the tests. If a persistent
server is already running for that prefix, run `bk test` for the preset
directly. On the development Mac, the x86_64 suite takes about 4 seconds
with a persistent server and has taken about 140 seconds with repeated Wine
startup between CTest processes.

ARM64 cross tests require an explicitly configured compatible runner.
Native Windows tests run directly.

```sh
bk test default
bk test debug
bk test release
bk test macos-clang-debug
bk test linux-gcc-arm64-release
bk test windows-msvc-x86_64-debug

bk configure windows-mingw-x86_64
bk build windows-mingw-x86_64
wineserver -p
bk test windows-mingw-x86_64
```

Use `bk fmt` for formatting and `bk check` for static checks.
Do not run graphical example tasks during automated checks; they open real windows.
