#include "../modules/script/runtime_test.h"

#include <glint/modules/script/bindings.h>
#include <glint/modules/script/module.h>
#include <glint/platform/logging.h>
#include <glint/unit/unit.h>

#include <stdio.h>
#include <string.h>

typedef struct glog_test__Sink {
    glog_Level level;
    size_t count;
    int length;
    char message[8192];
} glog_test__Sink;

static bool glog_test__received(const glog_test__Sink* sink, glog_Level level, const char* message);
static void glog_test__capture(glog_Level level, const char* format, va_list args, void* user);

typedef struct glog_test__Context {
    glog_test__Sink sink;
    glog_Level previous_level;
    galloc_Allocator* alloc;
    gecs_World* world;
    gscript_Runtime* script;
} glog_test__Context;

static bool glog_test__create(glog_test__Context* context, bool script);
static void glog_test__free(void* user);
static bool glog_test__lua(glog_test__Context* context, const char* source);

GUNIT_TEST(logging_native_helpers,
    glog_test__Context context = {0};

    GUNIT_SETUP({
        gunit_defer(glog_test__free, &context);
        gunit_assert("create logging fixture", glog_test__create(&context, false));
    })

    GUNIT_SECTION("trace forwards trace severity", {
        glog_trace("trace %d", 1);
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_TRACE, "trace 1"));
    })

    GUNIT_SECTION("debug forwards debug severity", {
        glog_debug("debug %d", 2);
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_DEBUG, "debug 2"));
    })

    GUNIT_SECTION("info preserves percent signs in string arguments", {
        glog_info("info %s", "100%");
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_INFO, "info 100%"));
    })

    GUNIT_SECTION("warn forwards warning severity", {
        glog_warn("warning");
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_WARN, "warning"));
    })

    GUNIT_SECTION("error forwards error severity", {
        glog_error("error");
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_ERROR, "error"));
    })

    GUNIT_SECTION("the callback receives the full length of a long message", {
        char message[4096];
        memset(message, 'x', sizeof(message) - 1);
        message[sizeof(message) - 1] = '\0';
        glog_info("%s", message);
        gunit_assert("callback receives full message", strcmp(context.sink.message, message) == 0);
    })
)

GUNIT_TEST(logging_threshold,
    glog_test__Context context = {0};

    GUNIT_SETUP({
        gunit_defer(glog_test__free, &context);
        gunit_assert("create logging fixture", glog_test__create(&context, false));
        glog_set_level(GLOG_WARN);
    })

    GUNIT_SECTION("the default preserves the configured threshold", {
        glog_set_level(GLOG_DEFAULT);
        gunit_assert("default preserves configured level", glog_get_level() == GLOG_WARN);
    })

    GUNIT_SECTION("messages below the threshold are filtered", {
        glog_info("filtered");
        gunit_assert("below threshold message filtered", context.sink.count == 0);
    })

    GUNIT_SECTION("messages at the threshold reach the sink", {
        glog_warn("accepted");
        gunit_assert("sink receives the warning", glog_test__received(&context.sink, GLOG_WARN, "accepted"));
    })

    GUNIT_SECTION("disabling logging suppresses even fatal severity", {
        glog_set_level(GLOG_NONE);
        glog_log(GLOG_FATAL, "filtered fatal severity");
        gunit_assert("none suppresses every severity", context.sink.count == 0);
    })
)

GUNIT_TEST(logging_singleton,
    glog_test__Context context = {0};

    GUNIT_SETUP({
        gunit_defer(glog_test__free, &context);
        gunit_assert("create logging fixture", glog_test__create(&context, true));
    })

    GUNIT_SECTION("trace forwards trace severity", {
        gunit_assert("call Lua logger", glog_test__lua(&context, "log.trace('trace')"));
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_TRACE, "trace"));
    })

    GUNIT_SECTION("debug forwards debug severity", {
        gunit_assert("call Lua logger", glog_test__lua(&context, "log.debug('debug')"));
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_DEBUG, "debug"));
    })

    GUNIT_SECTION("info preserves percent signs", {
        gunit_assert("call Lua logger", glog_test__lua(&context, "log.info('100% safe')"));
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_INFO, "100% safe"));
    })

    GUNIT_SECTION("warn forwards warning severity", {
        gunit_assert("call Lua logger", glog_test__lua(&context, "log.warn('warning')"));
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_WARN, "warning"));
    })

    GUNIT_SECTION("error forwards error severity", {
        gunit_assert("call Lua logger", glog_test__lua(&context, "log.error('error')"));
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_ERROR, "error"));
    })

    GUNIT_SECTION("fatal reaches the error sink and raises a Lua error", {
        gunit_assert(
            "Lua fatal logger raises the expected error",
            glog_test__lua(
                &context,
                "local ok, err = pcall(log.fatal, 'fatal')\n"
                "assert(not ok and err:find('LOG_FATAL'))"
            )
        );
        gunit_assert("sink receives the log entry", glog_test__received(&context.sink, GLOG_ERROR, "fatal"));
    })

    GUNIT_SECTION("the callback receives the full length of a long Lua message", {
        gunit_assert("call Lua logger", glog_test__lua(&context, "log.info(string.rep('x', 16384) .. ' 100%')"));
        gunit_assert("sink receives one Lua message", context.sink.count == 1);
        gunit_assert("Lua message has info severity", context.sink.level == GLOG_INFO);
        gunit_assert("Lua buffering preserves full message", context.sink.length == 16389);
    })
)

gunit_main();

static bool glog_test__received(const glog_test__Sink* sink, glog_Level level, const char* message) {
    if (!gunit_check("sink receives one message", sink->count == 1)) {
        return false;
    }
    if (!gunit_check("sink receives the expected severity", sink->level == level)) {
        return false;
    }
    return gunit_check("sink receives the formatted message", strcmp(sink->message, message) == 0);
}

static bool glog_test__create(glog_test__Context* context, bool script) {
    context->previous_level = glog_get_level();
    context->alloc = galloc_malloc_allocator();
    glog_set_callback(glog_test__capture, &context->sink);
    glog_set_level(GLOG_TRACE);
    if (script) {
        context->world = gecs_World_new(context->alloc);
        if (!gunit_check("create world", context->world != NULL)) {
            return false;
        }
        context->script = gscript_new(context->alloc);
        if (!gunit_check("create script runtime", context->script != NULL)) {
            return false;
        }
        return gunit_check("bind world", gscript_bindings_bind_world(context->script, context->world)) &&
               gunit_check("publish Log", gtest_luau_install_module(context->script, gscript_module()));
    }
    return true;
}

static void glog_test__free(void* user) {
    glog_test__Context* context = user;
    if (context->script != NULL) {
        gscript_destroy(context->alloc, context->script);
    }
    if (context->world != NULL) {
        gecs_World_free(context->world);
    }
    glog_set_callback(NULL, NULL);
    glog_set_level(context->previous_level);
}

static bool glog_test__lua(glog_test__Context* context, const char* source) {
    return gscript_run(context->alloc, context->script, source, strlen(source), "log");
}

static void glog_test__capture(glog_Level level, const char* format, va_list args, void* user) {
    glog_test__Sink* sink = user;
    sink->level = level;
    sink->count += 1;
    sink->length = vsnprintf(sink->message, sizeof(sink->message), format, args);
}
