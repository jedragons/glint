set windows-shell := ["powershell.exe", "-NoLogo", "-NoProfile", "-Command"]

# Each preset writes compile_commands.json to build/<preset>/.
configure preset='default':
    {{ if preset =~ '^emscripten(-(debug|release))?$' { 'emcmake cmake -G Ninja' } else { 'cmake' } }} --preset "{{ preset }}"

build preset='default':
    cmake --build --preset "{{ preset }}"

test preset='default': (build preset)
    ctest --preset "{{ preset }}"

check: tidy luau-check

check-fix: tidy-fix luau-check

tidy *args: configure build
    run-clang-tidy -quiet -p build/default 'sources/.*\.c$' 'sources/.*\.h$' {{ args }}

tidy-fix: (tidy "-fix")

luau-check:
    luau-lsp analyze --platform=standard --flag:LuauSolverV2=true --definitions=@glint=definitions/glint.d.luau examples

fmt:
    #!/usr/bin/env sh
    set -eu

    find sources tests \( -iname '*.c' -o -iname '*.h' \) -exec clang-format -i {} +
    stylua --syntax Luau examples

precommit: fmt check-fix

run-example name: configure
    cmake --build --preset default --target {{ name }}
    {{ "." / "build" / "default" / "examples" / name }}

[unix]
test-example name: configure
    cmake --build --preset default --target {{ name }}
    timeout 2 {{ "." / "build" / "default" / "examples" / name }}

[windows]
test-example name: configure
    cmake --build --preset default --target {{ name }}
    $proc = Start-Process -FilePath "{{ "." / "build" / "default" / "examples" / name }}.exe" -PassThru
    Start-Sleep -Seconds 2
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue

test-all-examples:
    -just test-example glint_basic
    -just test-example glint_atlas
