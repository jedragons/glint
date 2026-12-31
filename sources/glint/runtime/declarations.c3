module glint::runtime;
import glint::meta;

typedef Binder = void;
typedef Registry = void;

struct Declaration
{
    ZString module_name;
    ZString name;
    TypeDesc* type;
    ZString global_name;
}

extern fn Registry* new_registry(Allocator* alloc) @cname("gdecl_Registry_new");
extern fn void free_registry(Registry* registry) @cname("gdecl_Registry_free");
extern fn bool bind_module(Registry* registry, Module* descriptor) @cname("gdecl_Registry_bind");
extern fn bool declare_type(Binder* binder, ZString name, TypeDesc* type, ZString global_name = null)
    @cname("gdecl_declare");
extern fn bool resolve_declarations(Registry* registry) @cname("gdecl_Registry_resolve");
extern fn usz declaration_count(Registry* registry) @cname("gdecl_Registry_count");
extern fn Declaration* declaration_at(Registry* registry, usz index) @cname("gdecl_Registry_at");
extern fn Declaration* find_declaration(Registry* registry, TypeDesc* type) @cname("gdecl_Registry_find");
extern fn ZString registry_error(Registry* registry) @cname("gdecl_Registry_error");
