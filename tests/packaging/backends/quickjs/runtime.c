#include <quickjs.h>

int gtest_quickjs_runtime(void) {
    JSRuntime* runtime = JS_NewRuntime();
    if (runtime == NULL) {
        return 1;
    }
    JS_FreeRuntime(runtime);
    return 0;
}
