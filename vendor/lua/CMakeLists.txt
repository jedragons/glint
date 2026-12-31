add_library(glint_lua STATIC onelua.c)
add_library(Glint::lua ALIAS glint_lua)
set_target_properties(glint_lua PROPERTIES EXPORT_NAME lua)
target_compile_features(glint_lua PRIVATE c_std_11)
target_compile_definitions(glint_lua PRIVATE MAKE_LIB)
target_include_directories(glint_lua PRIVATE "${CMAKE_CURRENT_BINARY_DIR}")
if(NOT WIN32)
    target_link_libraries(glint_lua PRIVATE m)
endif()

# onelua.c makes internals static. Rename the public ABI at preprocessing
# time so both VMs can coexist even on platforms without linker symbol maps.
set(prefixes "#define lua_ident glint_lua_ident\n")
foreach(header lua.h lauxlib.h lualib.h)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/${header}")
    file(STRINGS "${header}" declarations REGEX "^LUA(LIB|MOD)?_API ")
    foreach(line IN LISTS declarations)
        # Return types such as lua_Number start with an uppercase letter.
        if(NOT line MATCHES "(lua(L|open)?_[a-z][a-zA-Z0-9_]*)\\)? +\\(")
            message(FATAL_ERROR "Unrecognized Lua API declaration: ${line}")
        endif()
        string(APPEND prefixes "#define ${CMAKE_MATCH_1} glint_${CMAKE_MATCH_1}\n")
    endforeach()
endforeach()
file(CONFIGURE OUTPUT glint_lua_prefix.h CONTENT "${prefixes}")

install(TARGETS glint_lua EXPORT GlintTargets ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES LICENSE.txt DESTINATION "${CMAKE_INSTALL_DATADIR}/licenses/lua")
