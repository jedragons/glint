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

Local changes in `VM/include/luaconf.h` and `Compiler/include/luacode.h` select
C linkage using `__cplusplus`. Keep these guards when updating Luau. Visual Studio
shares target-wide compile definitions between C and C++ sources.

The `Glint::luau` static library exposes the compiler and VM through `luacode.h`,
`lua.h` and `lualib.h`. [luau.c3/raw.c3](luau.c3/raw.c3) binds those headers as `luau::raw`.
Compile it alongside the importing C3 files and link the target to `Glint::luau`.
The module has no engine dependencies.

```c3
import luau::raw;

fn bool check_vm()
{
    State* l = raw::luaL_newstate();
    if (!l) return false;
    defer raw::lua_close(l);
    return raw::lua_gettop(l) == 0;
}
```

Functions, constants and macro equivalents keep their C names. Types use C3
names such as `State`, `Reg` and `CompileOptions` for `lua_State`, `luaL_Reg` and
`lua_CompileOptions`. Keep the constants and layouts in sync with `luaconf.h`
when updating Luau. This build uses three-component float vectors and
`LUA_USE_LONGJMP=1`.

Protect calls that can raise VM errors with `lua_pcall` or `lua_cpcall`.
A jump skips C3 `defer` statements in the frames it exits. Keep cleanup in
the caller of the protected operation. Release each non-null `luau_compile`
result with `libc::free` after loading it, including on a failed load.

See the [C smoke test](../tests/modules/script/luau_test.c) and
[C3 binding tests](../tests/modules/script/luau_raw_test.c3) for examples.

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
