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
set(CMAKE_C_LINKER_LAUNCHER sh "${CMAKE_CURRENT_LIST_DIR}/GlintTinyCCLink.sh"
    "${GLINT_TCC_LINK_DRIVER}" "${tcc_runtime}")
# Targets that link Luau use the C++ driver and still contain TinyCC objects.
set(CMAKE_CXX_LINKER_LAUNCHER sh "${CMAKE_CURRENT_LIST_DIR}/GlintTinyCCLink.sh"
    "${CMAKE_CXX_COMPILER}" "${tcc_runtime}")
