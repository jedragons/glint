# Vendored Third-party Libraries

Please keep categories (`##` level) listed alphabetically and matching their
respective folder names.

## Lua

Disabled during the migration to Luau.

- Upstream: https://www.lua.org/
- Version: [5.4.8](https://www.lua.org/ftp/lua-5.4.8.tar.gz)
- License: MIT

Files extracted:

- src/

Files added:

- CMakeLists.txt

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

The `Glint::luau` static library exposes the compiler and VM through their C
headers. See [the C smoke test](../tests/modules/script/luau_test.c) for the
compile, load and call sequence.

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
