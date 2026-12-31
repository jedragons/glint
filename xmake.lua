package("glint")
    set_sourcedir(os.scriptdir())
    set_kind("library")

    add_deps("cmake")

    add_syslinks("glint", "raylib", "luau", "quickjs", "glint_lua", {group = true})

    -- Static archives do not propagate CMake's platform dependencies.
    if is_plat("linux") then
        add_syslinks("stdc++", "X11", "GL", "pthread", "dl", "m")
    elseif is_plat("macosx") then
        add_syslinks("c++")
        add_frameworks("Cocoa", "IOKit", "CoreFoundation", "OpenGL")
    elseif is_plat("windows", "mingw") then
        if is_plat("mingw") then
            add_syslinks("stdc++")
        end
        add_syslinks("opengl32", "gdi32", "winmm")
    end

    on_install(function (package)
        import("package.tools.cmake")
        local configs = {}
        table.insert(configs, "-DCMAKE_BUILD_TYPE=" .. (package:debug() and "Debug" or "Release"))

        cmake.build(package, configs, {target = "glint"})
        cmake.install(package, configs)
    end)
