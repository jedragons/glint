module glint::platform::log;

enum Level : int
{
    DEFAULT,
    NONE,
    TRACE,
    DEBUG,
    INFO,
    WARN,
    ERROR,
    FATAL,
}

alias Callback = fn void(Level level, ZString format, VaList args, void* user);

extern fn void set_level(Level level) @cname("glog_set_level");
extern fn Level get_level() @cname("glog_get_level");
extern fn void set_callback(Callback callback, void* user) @cname("glog_set_callback");
extern fn void log(Level level, ZString format, ...) @cname("glog_log");
extern fn void vlog(Level level, ZString format, VaList args) @cname("glog_vlog");
extern fn void trace(ZString format, ...) @cname("glog_trace");
extern fn void debug(ZString format, ...) @cname("glog_debug");
extern fn void info(ZString format, ...) @cname("glog_info");
extern fn void warn(ZString format, ...) @cname("glog_warn");
extern fn void error(ZString format, ...) @cname("glog_error");
extern fn void fatal(ZString format, ...) @cname("glog_fatal");

module glint::platform::log @feat(AARCH64) @feat(!WIN32) @feat(!DARWIN);

// AAPCS64 va_list layout (std::core::cinterop omits CVaList on Linux/Android ARM64).
struct VaList
{
    void* stack;
    void* gr_top;
    void* vr_top;
    int gr_offs;
    int vr_offs;
}

module glint::platform::log @feat(ARCH_32_BIT, WIN32, DARWIN & AARCH64);

alias VaList = CVaList;

module glint::platform::log @feat(X86_64) @feat(!WIN32);

alias VaList = CVaList;
