add_library(luau STATIC
    Ast/src/Allocator.cpp
    Ast/src/Ast.cpp
    Ast/src/Confusables.cpp
    Ast/src/Cst.cpp
    Ast/src/Lexer.cpp
    Ast/src/Location.cpp
    Ast/src/Parser.cpp
    Ast/src/PrettyPrinter.cpp
    Bytecode/src/BytecodeBuilder.cpp
    Bytecode/src/BytecodeDump.cpp
    Bytecode/src/BytecodeGraph.cpp
    Bytecode/src/Sccp.cpp
    Common/src/BytecodeWire.cpp
    Common/src/StringUtils.cpp
    Common/src/TimeTrace.cpp
    Compiler/src/BuiltinFolding.cpp
    Compiler/src/Builtins.cpp
    Compiler/src/Compiler.cpp
    Compiler/src/ConstantFolding.cpp
    Compiler/src/CostModel.cpp
    Compiler/src/TableShape.cpp
    Compiler/src/Types.cpp
    Compiler/src/ValueTracking.cpp
    Compiler/src/lcode.cpp
    VM/src/lapi.cpp
    VM/src/laux.cpp
    VM/src/lbaselib.cpp
    VM/src/lbitlib.cpp
    VM/src/lbuffer.cpp
    VM/src/lbuflib.cpp
    VM/src/lbuiltins.cpp
    VM/src/lclass.cpp
    VM/src/lclasslib.cpp
    VM/src/lcorolib.cpp
    VM/src/ldblib.cpp
    VM/src/ldebug.cpp
    VM/src/ldo.cpp
    VM/src/lfunc.cpp
    VM/src/lgc.cpp
    VM/src/lgcdebug.cpp
    VM/src/linit.cpp
    VM/src/lmathlib.cpp
    VM/src/lmem.cpp
    VM/src/lnumprint.cpp
    VM/src/lobject.cpp
    VM/src/loslib.cpp
    VM/src/lperf.cpp
    VM/src/lstate.cpp
    VM/src/lstring.cpp
    VM/src/lstrlib.cpp
    VM/src/ltable.cpp
    VM/src/ltablib.cpp
    VM/src/ltm.cpp
    VM/src/ludata.cpp
    VM/src/lutf8lib.cpp
    VM/src/lveclib.cpp
    VM/src/lvmexecute.cpp
    VM/src/lvmload.cpp
    VM/src/lvmutils.cpp
)
add_library(Glint::luau ALIAS luau)

target_compile_features(luau PRIVATE cxx_std_17)
target_include_directories(luau
    PRIVATE Ast/include Bytecode/include Common/include
    PUBLIC
        "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/Compiler/include>"
        "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/VM/include>"
        "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}/luau>"
)

# Use Luau's C ABI and keep VM errors from throwing through C frames.
target_compile_definitions(luau PUBLIC
    LUA_USE_LONGJMP=1
    "$<$<COMPILE_LANGUAGE:CXX>:LUA_API=extern \"C\">"
    "$<$<COMPILE_LANGUAGE:CXX>:LUACODE_API=extern \"C\">"
)

if(MSVC)
    target_compile_definitions(luau PRIVATE _CRT_SECURE_NO_WARNINGS)
else()
    target_compile_options(luau PRIVATE -fno-math-errno)
endif()
if(EMSCRIPTEN)
    # The compiler uses C++ exceptions to report syntax errors.
    target_compile_options(luau PRIVATE -fexceptions)
    target_link_options(luau INTERFACE -fexceptions)
elseif(MINGW AND CMAKE_CROSSCOMPILING AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    # Wine needs self-contained executables without MinGW's C++ and pthread DLLs.
    target_link_options(luau INTERFACE "$<BUILD_INTERFACE:-static>")
endif()

install(TARGETS luau EXPORT GlintTargets ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES Compiler/include/luacode.h VM/include/lua.h VM/include/luaconf.h VM/include/lualib.h
    DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/luau")
install(FILES LICENSE.txt lua_LICENSE.txt DESTINATION "${CMAKE_INSTALL_DATADIR}/licenses/luau")
