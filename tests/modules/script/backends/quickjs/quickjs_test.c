#include <glint/unit/unit.h>

#include <quickjs.h>

extern bool gtest_quickjs_bindings(size_t value_size, size_t functions_size);

GUNIT_TEST(quickjs_bindings,
    gunit_assert(
        "QuickJS ABI, C3 callback, evaluation and exception recovery",
        gtest_quickjs_bindings(sizeof(JSValue), sizeof(JSMallocFunctions))
    );
)

gunit_main();
