#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Native descriptors and their contents are read-only and live with the
/// defining module. Method signatures can refer back to the enclosing type.
typedef struct gmeta_TypeDesc gmeta_TypeDesc;
typedef struct gmeta_Field gmeta_Field;
typedef struct gmeta_Method gmeta_Method;
struct gecs_World;
struct gecs_Entity;

typedef uint32_t gmeta_Kind;

enum {
    GMETA_BOOL,
    GMETA_SIGNED_INT,
    GMETA_UNSIGNED_INT,
    GMETA_FLOAT,
    GMETA_ENUM,
    GMETA_VALUE,
    GMETA_COMPONENT,
    GMETA_RESOURCE,
    GMETA_SINGLETON,
    GMETA_CONTEXT,
    GMETA_STRING,
    GMETA_ZSTRING,
    GMETA_OBJECT,
    GMETA_HANDLE,
};

typedef struct gmeta_Constant {
    const char* name;
    const void* data;
} gmeta_Constant;

struct gmeta_TypeDesc {
    const char* name;
    gmeta_Kind kind;
    size_t size;
    size_t alignment;
    const gmeta_Field* fields;
    size_t field_count;
    const gmeta_Method* methods;
    size_t method_count;
    /// Enum names indexed by ordinal. Empty for other types.
    const char* const* enum_names;
    size_t enum_count;
    const gmeta_Constant* constants;
    size_t constant_count;
    bool (*alive)(void* data);
    void (*retain)(void* data);
    void (*destroy)(void* data);
    /// For copied handles, check world identity before invoking alive.
    bool (*matches_world)(void* data, struct gecs_World* world);
    bool (*on_attach)(void* data, struct gecs_Entity entity);
    void (*on_detach)(void* data, struct gecs_Entity entity);
};

struct gmeta_Field {
    const char* name;
    const gmeta_TypeDesc* type;
    size_t offset;
    bool readonly;
    bool view;
};

typedef uint32_t gmeta_MethodKind;

enum {
    GMETA_METHOD = 1,
    GMETA_GETTER,
    GMETA_SETTER,
    GMETA_STATIC,
};

typedef uint32_t gmeta_ConstructorKind;

enum {
    GMETA_CONSTRUCTOR_NONE,
    GMETA_CONSTRUCTOR_DEFAULT,
    GMETA_CONSTRUCTOR_GENERAL,
};

typedef uint32_t gmeta_OperatorKind;

enum {
    GMETA_OPERATOR_NONE,
    GMETA_OPERATOR_ADD,
    GMETA_OPERATOR_SUB,
    GMETA_OPERATOR_MUL,
    GMETA_OPERATOR_DIV,
};

typedef struct gmeta_Parameter {
    const char* name;
    const gmeta_TypeDesc* type;
    /// Omitted arguments still occupy a slot with NULL data.
    bool optional;
} gmeta_Parameter;

typedef struct gmeta_CallContext {
    struct gecs_World* world;
    void* user;
} gmeta_CallContext;

typedef struct gmeta_String {
    const char* data;
    size_t length;
} gmeta_String;

/// Borrowed storage for one native value. Use the exact descriptor from the
/// signature, a suitably aligned address and the available size in bytes.
typedef struct gmeta_CallSlot {
    const gmeta_TypeDesc* type;
    void* data;
    size_t size;
    /// Borrowed native fault description on GMETA_CALL_FAILED.
    const char* fault_name;
} gmeta_CallSlot;

typedef uint32_t gmeta_CallStatus;

enum {
    GMETA_OK,
    GMETA_INVALID_METHOD,
    GMETA_STALE_RECEIVER,
    GMETA_INVALID_RECEIVER,
    GMETA_INVALID_ARITY,
    GMETA_INVALID_ARGUMENT,
    GMETA_INVALID_RESULT,
    GMETA_INVALID_SELF,
    GMETA_CALL_FAILED,
    GMETA_ABSENT,
};

/// Pass one slot per parameter in declaration order. Pass NULL for result
/// on void and fluent methods; otherwise supply writable result storage.
/// Fallible void calls also accept an empty slot to receive fault_name.
/// GMETA_OBJECT getters write a borrowed pointer to pointer-sized storage.
/// GMETA_HANDLE values are non-owning copies. Check matches_world (if set)
/// before alive on each use. Script valid() reports that combined check.
/// For GMETA_STATIC, pass a zero-initialized receiver. All arguments are explicit.
/// The caller keeps all storage live and supplies valid native values. For
/// ECS attachments use gecs_ComponentRef_invoke to check liveness first.
/// GMETA_INVALID_SELF means a fluent method ran but returned another pointer.
/// Only GMETA_OK writes the value at result->data. GMETA_ABSENT denotes nil.
typedef gmeta_CallStatus (*gmeta_InvokeFn)(
    gmeta_CallSlot receiver,
    const gmeta_CallSlot* args,
    size_t count,
    gmeta_CallSlot* result
);

/// A getter and setter with the same name describe one property. Parameters
/// exclude the receiver. A NULL result means void. A fluent method's result
/// points to the enclosing descriptor and returns_self is true.
struct gmeta_Method {
    const char* name;
    gmeta_MethodKind kind;
    /// Constructors are GMETA_STATIC. Field parameters follow visible declaration order.
    gmeta_ConstructorKind constructor;
    /// Arithmetic is an additional role on a named GMETA_METHOD taking and returning its value type.
    gmeta_OperatorKind operator_kind;
    const gmeta_Parameter* parameters;
    size_t parameter_count;
    const gmeta_TypeDesc* result;
    bool pointer_receiver;
    bool returns_self;
    /// A native fault raises an error unless explicitly mapped to absence.
    bool fallible;
    /// Only nullable results can return GMETA_ABSENT. Expose these as T? in scripts.
    bool nullable;
    /// Bindings may fill omitted or nil arguments with zeroes before invoking.
    bool zero_defaults;
    gmeta_InvokeFn invoke;
};

/// Look up a public field or method by name. Missing entries return NULL.
const gmeta_Field* gmeta_TypeDesc_field(const gmeta_TypeDesc* type, const char* name);

const gmeta_Method* gmeta_TypeDesc_method(const gmeta_TypeDesc* type, const char* name, gmeta_MethodKind kind);

/// Both constructors use "new". Look them up by role to distinguish the two signatures.
const gmeta_Method* gmeta_TypeDesc_constructor(const gmeta_TypeDesc* type, gmeta_ConstructorKind role);

#ifdef __cplusplus
}
#endif
