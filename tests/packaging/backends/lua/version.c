struct lua_State;
extern double glint_lua_version(struct lua_State* state);

int gtest_lua_version(void) {
    return glint_lua_version(0) != 505.0;
}
