#pragma once

#include "glint/ecs/ecs.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct gbridge_Host gbridge_Host;
typedef struct gbridge_Handle gbridge_Handle;

enum {
    GBRIDGE_VOID,
    GBRIDGE_NIL,
    GBRIDGE_BOOL,
    GBRIDGE_NUMBER,
    GBRIDGE_STRING,
    GBRIDGE_OBJECT,
    GBRIDGE_METHOD,
    GBRIDGE_STATIC,
    GBRIDGE_DYNAMIC,
};

typedef struct gbridge_Value {
    unsigned kind;
    double number;
    const char* text;
    size_t length;
    gbridge_Handle* handle;
} gbridge_Value;

/// Register one owned handle per public type, singleton and Entity/Component namespace.
/// The VM consumes the handle even if the callback fails.
typedef bool (*gbridge_Publish)(void* vm, const char* name, gbridge_Handle* handle);
bool gbridge_publish(gbridge_Host* host, void* vm, gbridge_Publish publish);

/// A successful read may identify a method (bind the receiver), a static
/// function (no implicit receiver), or dynamic entity state (stored in the VM).
/// Keys are NUL-terminated and must have no embedded NULs.
bool gbridge_get(gbridge_Handle* self, const char* key, gbridge_Value* out);
bool gbridge_set(gbridge_Handle* self, const char* key, const gbridge_Value* value, bool* dynamic);
/// For globals use NULL self. Arguments are borrowed and exclude the receiver.
/// BOOL uses number 0 or 1. Input strings have a trailing NUL beyond length.
/// For logging, pass one string containing the formatted message.
bool gbridge_call(gbridge_Host* host, gbridge_Handle* self, const char* key, const gbridge_Value* args,
                  size_t count, gbridge_Value* out);
/// Read immediately after failure. The returned message is borrowed.
const char* gbridge_error(gbridge_Host* host);
/// A result owns its string or handle. Transfer a handle to VM userdata by
/// clearing the handle pointer before disposing of the result.
void gbridge_dispose(gbridge_Host* host, gbridge_Value* value);
void gbridge_release(gbridge_Handle* handle);
/// Wrap an entity for a behavior callback. Returns an owned handle.
gbridge_Handle* gbridge_entity(gbridge_Host* host, gecs_Entity entity);
/// Nonzero only for entities. Includes generation for keying dynamic fields.
gecs_ID gbridge_id(gbridge_Handle* handle);
/// Resolve Lua arithmetic metamethods to reflected method names, or NULL.
const char* gbridge_operator(gbridge_Handle* handle, unsigned op);

#ifdef __cplusplus
}
#endif
