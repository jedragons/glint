add_library(quickjs STATIC
    dtoa.c
    libregexp.c
    libunicode.c
    quickjs.c
)
add_library(Glint::quickjs ALIAS quickjs)
set_target_properties(quickjs PROPERTIES UNITY_BUILD OFF)
target_compile_features(quickjs PRIVATE c_std_11)
target_include_directories(quickjs SYSTEM PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}/quickjs>"
)
target_compile_definitions(quickjs PRIVATE _GNU_SOURCE)
if(WIN32)
    target_compile_definitions(quickjs PRIVATE WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0601)
else()
    target_link_libraries(quickjs PUBLIC m)
    if(NOT EMSCRIPTEN)
        find_package(Threads REQUIRED)
        target_link_libraries(quickjs PUBLIC Threads::Threads)
    endif()
endif()

install(TARGETS quickjs EXPORT GlintTargets ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}")
install(FILES quickjs.h DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/quickjs")
install(FILES LICENSE DESTINATION "${CMAKE_INSTALL_DATADIR}/licenses/quickjs")
