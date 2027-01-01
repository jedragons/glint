module glint::runtime;
import glint::ecs;

const uint ABI_VERSION = 6;

typedef Modules = void;

struct Host
{
    bool headless;
    bool allow_unavailable_devices;
}

alias ModuleImport = fn bool(Modules* modules, World* world, void* user);
alias ModuleBind = fn void(Binder* binder, void* user);
alias ModuleRun = fn bool(World* world, void* user, char* error, usz error_size);
alias ModuleCanUnload = fn bool(World* world, void* user);
alias ModuleHook = fn void(World* world, void* user);

enum ModuleValueKind : int
{
    NULL,
    BOOL,
    STRING,
    INT,
    DOUBLE,
}

struct ModuleConfigEntry
{
    ZString key;
    ModuleValueKind kind;

    union value
    {
        bool boolean;
        ZString string;
        long integer;
        double real;
    }
}

struct ModuleConfig
{
    ModuleConfigEntry* entries;
    usz count;
}

struct Module
{
    uint abi_version;
    uint struct_size;
    ZString name;
    void* user;
    ModuleImport import_deps;
    ModuleRun load;
    ModuleRun start;
    ModuleHook unload;
    ModuleRun update;
    ModuleRun render;
    int update_order;
    int render_order;
    ModuleConfig config;
    ModuleCanUnload can_unload;
    // Declare types for both game startup and offline export, without a world or VM.
    ModuleBind bind;
}

alias DescriptorFn = fn Module*();

extern fn Modules* new_modules(World* world) @cname("gmod_Modules_new");
extern fn bool free_modules(Allocator* alloc, Modules* modules) @cname("gmod_Modules_free");
extern fn bool import_module(Allocator* alloc, Modules* modules, Module descriptor) @cname("gmod_Modules_import");
extern fn Module* find_module(Modules* modules, ZString name) @cname("gmod_Modules_find");
extern fn Module* module_at(Modules* modules, usz index) @cname("gmod_Modules_at");
extern fn ModuleConfig* modules_config(Modules* modules, ZString name) @cname("gmod_Modules_config");
extern fn ModuleConfigEntry* config_get(ModuleConfig* config, ZString key) @cname("gmod_ModuleConfig_get");
extern fn bool load(Allocator* alloc, Modules* modules) @cname("gmod_Modules_load");
extern fn bool can_unload(Allocator* alloc, Modules* modules) @cname("gmod_Modules_can_unload");
extern fn bool unload(Allocator* alloc, Modules* modules) @cname("gmod_Modules_unload");
extern fn bool shutdown(Allocator* alloc, Modules* modules) @cname("gmod_Modules_shutdown");
extern fn bool import_active(Allocator* alloc, Modules* modules, Module descriptor) @cname("gmod_Modules_import_active");
extern fn bool load_pending(Allocator* alloc, Modules* modules) @cname("gmod_Modules_load_pending");
extern fn bool unload_except(Allocator* alloc, Modules* modules, ZString name) @cname("gmod_Modules_unload_except");
extern fn bool unload_except_many(Allocator* alloc, Modules* modules, ZString* names, usz count) @cname("gmod_Modules_unload_except_many");
extern fn bool unload_except_two(Allocator* alloc, Modules* modules, ZString name, ZString other) @cname("gmod_Modules_unload_except_two");
extern fn bool update(Allocator* alloc, Modules* modules) @cname("gmod_Modules_update");
extern fn bool render(Allocator* alloc, Modules* modules) @cname("gmod_Modules_render");
extern fn bool frame(Allocator* alloc, Modules* modules) @cname("gmod_Modules_frame");
extern fn ZString error(Modules* modules) @cname("gmod_Modules_error");
extern fn void end_frame(Modules* modules) @cname("gmod_Modules_end_frame");
