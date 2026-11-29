include_guard(DIRECTORY)

# TinyCC can compile the C sources. Use the system linker for LLVM TLS
# relocations and glibc's nonshared objects in the C3 runtime.
if(CMAKE_CROSSCOMPILING)
    set(gcc_name "${CMAKE_SYSTEM_PROCESSOR}-linux-gnu-gcc")
else()
    set(gcc_name gcc)
endif()
find_program(GLINT_TCC_LINK_DRIVER NAMES "${gcc_name}" REQUIRED NO_CMAKE_FIND_ROOT_PATH)
execute_process(COMMAND "${CMAKE_C_COMPILER}" -print-search-dirs
    OUTPUT_VARIABLE tcc_dirs COMMAND_ERROR_IS_FATAL ANY)
string(REGEX MATCH "libtcc1:[ \t]*\n[ \t]*([^\r\n]+)" tcc_runtime "${tcc_dirs}")
set(tcc_runtime "${CMAKE_MATCH_1}")
if(NOT EXISTS "${tcc_runtime}")
    message(FATAL_ERROR "Could not locate the TinyCC runtime in ${CMAKE_C_COMPILER} -print-search-dirs")
endif()

# TinyCC objects may have overlapping frame descriptions. Keep .eh_frame
# itself but omit the optional lookup table that GNU ld cannot construct.
set(tcc_link "\"${GLINT_TCC_LINK_DRIVER}\" -Wl,--no-eh-frame-hdr")
set(CMAKE_C_LINK_EXECUTABLE
    "${tcc_link} <FLAGS> <LINK_FLAGS> <OBJECTS> -o <TARGET> <LINK_LIBRARIES> \"${tcc_runtime}\"")
set(CMAKE_C_CREATE_SHARED_LIBRARY
    "${tcc_link} <CMAKE_SHARED_LIBRARY_C_FLAGS> <LANGUAGE_COMPILE_FLAGS> <LINK_FLAGS> <SONAME_FLAG><TARGET_SONAME> -o <TARGET> <OBJECTS> <LINK_LIBRARIES> \"${tcc_runtime}\"")
set(CMAKE_C_CREATE_SHARED_MODULE "${CMAKE_C_CREATE_SHARED_LIBRARY}")
