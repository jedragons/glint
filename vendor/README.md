# Vendored Third-party Libraries

Please keep categories (`##` level) listed alphabetically and matching their
respective folder names.

## Luau

- Upstream: https://github.com/luau-lang/luau
- Version: [0.751](https://github.com/luau-lang/luau/releases/tag/0.751) (`658989e5a686c2983fc47bbf28c20a4733aef232`)
- License: MIT

Files extracted:

- Ast/
- Bytecode/
- Common/
- Compiler/
- VM/
- LICENSE.txt
- lua_LICENSE.txt

Files added:

- CMakeLists.txt

Keep the C linkage guards in `VM/include/luaconf.h` and `Compiler/include/luacode.h`
when updating Luau. Check the [C3 bindings](luau.c3/raw.c3) against the new headers.

## QuickJS

- Upstream: https://github.com/quickjs-ng/quickjs
- Version: [v0.19.0](https://github.com/quickjs-ng/quickjs/releases/tag/v0.19.0) (`1be9d97be830a174ac53ff64fa3d819d264c62df`)
- License: MIT

Files extracted:

- `quickjs.c`, `dtoa.c`, `libregexp.c`, `libunicode.c`
- All top-level headers except `quickjs-libc.h` and `unicode_gen_def.h`
- LICENSE

Files added:

- CMakeLists.txt

## Raylib

- Upstream: https://github.com/raysan5/raylib
- Version: [raylib v6.0](https://github.com/raysan5/raylib/releases/tag/6.0)
- License: Zlib

Files extracted:

- cmake/
- src/
- CMakeLists.txt
- CMakeOptions.txt
- LICENSE
- README.md
- raylib.pc.in
