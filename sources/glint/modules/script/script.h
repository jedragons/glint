#pragma once

#include <glint/core/alloc.h>
#include <glint/ecs/ecs.h>

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct gscript_Runtime gscript_Runtime;

// Return false and call gscript_fail to abort entity:destroy().
typedef bool (*gscript_DestroyFn)(gecs_Entity entity, void* user);

/// Create the default runtime (Luau). Keep the borrowed allocator handle alive until destruction.
gscript_Runtime* gscript_new(galloc_Allocator* alloc);

void gscript_destroy(galloc_Allocator* alloc, gscript_Runtime* script);

/// Compile and run a source chunk.
///
/// # Errors
///
/// Returns false on failure. Read the diagnostic with gscript_error.
bool gscript_run(
    galloc_Allocator* alloc,
    gscript_Runtime* script,
    const char* source,
    size_t length,
    const char* name
);

/// Borrow the last diagnostic until the next runtime operation.
const char* gscript_error(gscript_Runtime* script);

/// Record a diagnostic for a native callback and return false.
bool gscript_fail(gscript_Runtime* script, const char* message);

/// Copy and clear the last diagnostic.
void gscript_take_error(gscript_Runtime* script, char* error, size_t error_size);

/// Run before a script destroys an entity. Recursive calls on the same entity are suppressed.
/// NULL removes the callback.
void gscript_set_entity_destroy(gscript_Runtime* script, gscript_DestroyFn callback, void* user);

/// Load a chunk returning a behavior object; callbacks receive Entity handles.
///
/// # Errors
///
/// Returns zero on failure. Release positive references with gscript_release_module.
int gscript_load_module(
    galloc_Allocator* alloc,
    gscript_Runtime* script,
    const char* source,
    size_t length,
    const char* name
);

/// Call a behavior callback.
///
/// # Errors
///
/// Returns false on failure. Read the diagnostic with gscript_error.
bool gscript_call_module(gscript_Runtime* script, int module, const char* callback, gecs_Entity entity);

void gscript_release_module(galloc_Allocator* alloc, gscript_Runtime* script, int module);

#ifdef __cplusplus
}
#endif
