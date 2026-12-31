tool("cmake", { version = ">=3.25.0" })
tool("ctest")
tool("ninja")
tool("c3c")
tool("clang-format")
tool("stylua")
tool("run-clang-tidy")
tool("luau-lsp")

local function is_emscripten_preset(preset)
	return preset == "emscripten" or preset == "emscripten-debug" or preset == "emscripten-release"
end

local function example_binary(name)
	local filename = is_plat("windows") and (name .. ".exe") or name
	return fs.path("build") / "default" / "examples" / filename
end

--- Configure a CMake preset (writes compile_commands.json to build/<preset>/)
task("configure", {
	args = { { name = "preset", default = "default" } },
	tools = { "cmake", "ninja", "c3c" },
	run = function(args)
		if is_emscripten_preset(args.preset) then
			local emcmake = is_plat("windows") and has_cmd("emcmake.bat") and "emcmake.bat" or "emcmake"
			sh({ emcmake, "cmake", "-G", "Ninja", "--preset", args.preset })
		else
			sh({ "cmake", "--preset", args.preset })
		end
	end,
})

--- Build a CMake preset
task("build", {
	args = { { name = "preset", default = "default" } },
	tools = { "cmake", "ninja", "c3c" },
	run = function(args)
		sh({ "cmake", "--build", "--preset", args.preset })
	end,
})

--- Build and run tests for a CMake preset
task("test", {
	args = { { name = "preset", default = "default" } },
	tools = { "cmake", "ninja", "c3c", "ctest" },
	run = function(args)
		run("build", { preset = args.preset })
		sh({ "ctest", "--preset", args.preset })
	end,
})

--- Run static checks (clang-tidy and luau-lsp)
task("check", {
	depends = { "tidy", "luau:check" },
})

--- Apply clang-tidy fixes and run Luau checks
task("check:fix", {
	depends = { "tidy:fix", "luau:check" },
})

--- Share one configured host build between the analyzer and the definition exporter
task("build:host", {
	run = function()
		run("configure")
		run("build")
	end,
})

--- Run clang-tidy on engine C sources and headers
task("tidy", {
	args = { { name = "args", optional = true } },
	tools = { "cmake", "ninja", "c3c", "run-clang-tidy" },
	depends = { "build:host" },
	run = function(args)
		local cmd = {
			"run-clang-tidy",
			"-quiet",
			"-checks=clang-analyzer-*,clang-diagnostic-*",
			"-p",
			"build/default",
			"sources/.*\\.c$",
			"sources/.*\\.h$",
		}
		if args.args and args.args ~= "" then
			for arg in args.args:gmatch("%S+") do
				table.insert(cmd, arg)
			end
		end
		sh(cmd)
	end,
})

--- Run clang-tidy with -fix on engine C sources and headers
task("tidy:fix", {
	tools = { "cmake", "ninja", "c3c", "run-clang-tidy" },
	run = function()
		run("tidy", { "-fix" })
	end,
})

--- Generate a temporary definition file for checks without editing the source tree
task("definitions:build", {
	depends = { "build:host" },
	run = function()
		local bin = is_plat("windows") and "glint_definitions.exe" or "glint_definitions"
		sh({
			tostring(fs.path("build") / "default" / "sources" / bin),
			"build/default/glint.d.luau",
			"definitions/glint.d.luau",
		})
	end,
})

--- Refresh the generated section used by editors
task("definitions", {
	depends = { "definitions:build" },
	run = function()
		sh({ "cmake", "-E", "copy_if_different", "build/default/glint.d.luau", "definitions/glint.d.luau" })
	end,
})

--- Type-check Luau examples with luau-lsp
task("luau:check", {
	depends = { "definitions:build" },
	tools = { "luau-lsp" },
	run = function()
		sh({
			"luau-lsp",
			"analyze",
			"--platform=standard",
			"--flag:LuauSolverV2=true",
			"--definitions=@glint=build/default/glint.d.luau",
			"examples",
		})
	end,
})

--- Format C and Luau files
task("fmt", {
	tools = { "clang-format", "stylua" },
	run = function()
		local cmd = { "clang-format", "-i" }
		for path in fs.glob({ "sources/**/*.[chCH]", "tests/**/*.[chCH]" }) do
			table.insert(cmd, path)
		end
		if #cmd > 2 then
			sh(cmd)
		end
		sh({ "stylua", "--syntax", "Luau", "examples" })
	end,
})

--- Format code and run checks with fixes
task("precommit", {
	tools = { "clang-format", "stylua", "cmake", "ninja", "c3c", "run-clang-tidy", "luau-lsp" },
	run = function()
		run("fmt")
		run("check:fix")
	end,
})

--- Build and run an example target
task("example:run", {
	args = { "name" },
	depends = { "configure" },
	run = function(args)
		sh({ "cmake", "--build", "--preset", "default", "--target", args.name })
		sh({ example_binary(args.name) })
	end,
})

--- Build and smoke-test an example target for 2 seconds
task("example:test", {
	args = { "name" },
	depends = { "configure" },
	run = function(args)
		sh({ "cmake", "--build", "--preset", "default", "--target", args.name })
		local result = sh({ example_binary(args.name) }, { timeout = 2, check = false })
		if not result.ok and not result.timed_out then
			error(result.error or ("example failed: " .. args.name))
		end
	end,
})

--- Smoke-test all example targets
task("example:test:all", {
	tools = { "cmake", "ninja", "c3c" },
	run = function()
		run("example:test", { "glint_basic" })
		run("example:test", { "glint_atlas" })
	end,
})
