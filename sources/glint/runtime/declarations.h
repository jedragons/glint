#pragma once

#include <glint/meta/meta.h>
#include <glint/runtime/modules.h>

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct gdecl_Registry gdecl_Registry;

typedef struct gdecl_Declaration {
    const char* module_name;
    const char* name;
    const gmeta_TypeDesc* type;
    /// Optional public name of the singleton instance, distinct from its type name.
    const char* global_name;
} gdecl_Declaration;

/// Create an empty registry. Keep the allocator and defining libraries alive until free.
gdecl_Registry* gdecl_Registry_new(galloc_Allocator* alloc);

void gdecl_Registry_free(gdecl_Registry* registry);

/// Call only the selected module's bind hook. A missing hook succeeds without adding anything.
/// A module with a hook may bind once per registry. A failed bind leaves no declarations
/// from that call and can be retried. Do not mutate the registry from inside the hook.
bool gdecl_Registry_bind(gdecl_Registry* registry, const gmod_Module* module);

/// Add a public type inside a bind hook. Pass NULL for global_name unless exposing a singleton.
/// Copies names and borrows the immutable descriptor and its contents until registry destruction.
/// Any failure fails the entire bind, even if the hook ignores the return value.
bool gdecl_declare(gdecl_Binder* binder, const char* name, const gmeta_TypeDesc* type, const char* global_name);

/// Sort by public type name, reject duplicate names and descriptors, then check field,
/// parameter and result references by descriptor identity. Scalars are intrinsic; enums
/// and other named types need declarations. May be repeated after binding more modules.
bool gdecl_Registry_resolve(gdecl_Registry* registry);

size_t gdecl_Registry_count(const gdecl_Registry* registry);

/// Borrow a declaration until the next bind, resolve or free. Returns NULL out of bounds.
const gdecl_Declaration* gdecl_Registry_at(const gdecl_Registry* registry, size_t index);

/// Look up the public declaration for a signature's descriptor. Same lifetime as `at`.
const gdecl_Declaration* gdecl_Registry_find(const gdecl_Registry* registry, const gmeta_TypeDesc* type);

/// First diagnostic from the last bind or resolve. Empty on success.
const char* gdecl_Registry_error(const gdecl_Registry* registry);

#ifdef __cplusplus
}
#endif
