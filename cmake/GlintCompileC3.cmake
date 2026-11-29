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
execute_process(COMMAND "${compiler}" compile-only --target "${triple}" ${optimization}
    --obj-out . --single-module=yes --no-entry --use-stdlib=no --reloc=pic ${inputs}
    WORKING_DIRECTORY "${scratch}" COMMAND_ERROR_IS_FATAL ANY)
file(GLOB objects "${scratch}/*.o" "${scratch}/*.obj")
list(LENGTH objects count)
if(NOT count EQUAL 1)
    message(FATAL_ERROR "Expected one C3 object for ${object}, got: ${objects}")
endif()
if(objcopy)
    # TinyCC creates this empty ELF marker as SHT_NOTE and rejects LLVM's
    # SHT_PROGBITS marker during linking. Preserve its non-executable flags.
    execute_process(COMMAND "${objcopy}" --set-section-type=.note.GNU-stack=7 "${objects}"
        COMMAND_ERROR_IS_FATAL ANY)
endif()
file(RENAME "${objects}" "${object}")
