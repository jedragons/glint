# compile-only names its output after the C3 module. Isolate each target
# and configuration, then move the single object to CMake's declared output.
cmake_minimum_required(VERSION 3.25)
get_filename_component(directory "${object}" DIRECTORY)
set(scratch "${directory}/compiler")
file(REMOVE_RECURSE "${scratch}")
file(MAKE_DIRECTORY "${scratch}")
if(config STREQUAL "Debug")
    set(optimization -O0)
elseif(config STREQUAL "MinSizeRel")
    set(optimization -Os)
else()
    set(optimization -O2)
endif()
# C3 0.8.8 added default arguments to attrmacro. Keep 0.8.7 source-compatible
# until the minimum compiler version catches up.
execute_process(COMMAND "${compiler}" --version OUTPUT_VARIABLE version COMMAND_ERROR_IS_FATAL ANY)
string(REGEX MATCH "[0-9]+\\.[0-9]+\\.[0-9]+" version "${version}")
if(version VERSION_GREATER_EQUAL "0.8.8")
    set(features -D GLINT_ATTR_DEFAULTS)
endif()
# --obj-out alone still makes c3c create a system temp directory. Parallel
# Windows builds can race there, so use the target's private working directory.
execute_process(COMMAND "${compiler}" compile-only --target "${triple}" ${optimization} ${features}
    --build-dir . --obj-out . --single-module=yes --no-entry --reloc=pic ${inputs}
    WORKING_DIRECTORY "${scratch}" COMMAND_ERROR_IS_FATAL ANY)
file(GLOB objects "${scratch}/*.o" "${scratch}/*.obj")
list(LENGTH objects count)
if(NOT count EQUAL 1)
    message(FATAL_ERROR "Expected one C3 object for ${object}, got: ${objects}")
endif()
file(RENAME "${objects}" "${object}")
