#pragma once

#include <glint/core/alloc.h>
#include <glint/meta/meta.h>

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// IDs are local to a world; zero is always invalid. Entities include a
// generation so that a deleted entity cannot accidentally address a new one.
typedef uint64_t gecs_ID;
typedef uint32_t gecs_Component;
typedef struct gecs_World gecs_World;

typedef struct gecs_Entity {
    gecs_World* world;
    gecs_ID id;
} gecs_Entity;

/// A non-owning reference to one component attachment. The world must outlive
/// all uses of the reference. A zero-initialized reference is invalid.
typedef struct gecs_ComponentRef {
    gecs_Entity entity;
    gecs_Component component;
    uint64_t instance;
} gecs_ComponentRef;

typedef void (*gecs_DestroyFn)(void* value);
typedef void (*gecs_EntityPredestroyFn)(gecs_Entity entity, void* user);

typedef struct gecs_ComponentDesc {
    const char* name;
    size_t size;
    size_t alignment;
    gecs_DestroyFn destroy;
} gecs_ComponentDesc;

/// The backing allocator must outlive the world.
gecs_World* gecs_World_new(galloc_Allocator* alloc);

galloc_Allocator* glint_allocator(const gecs_World* world);

/// Borrow the world's temporary allocator. Allocations expire at frame end.
galloc_Allocator* glint_temp_allocator(gecs_World* world);

/// Invalidate the world's temporary allocations for reuse
void gecs_World_reset_temp(gecs_World* world);

/// Clear the world while preserving specified contexts for staged shutdown.
void gecs_World_clear_except_many(gecs_World* world, const gecs_Component* contexts, size_t count);

/// Clear the world while preserving one context for staged shutdown.
void gecs_World_clear_except(gecs_World* world, gecs_Component context);

/// Destroy entities while leaving world contexts available.
void gecs_World_clear_entities(gecs_World* world);

/// Destroy all entities and context values
void gecs_World_clear(gecs_World* world);

/// Prevent new entities, registrations, and values
void gecs_World_freeze(gecs_World* world);

void gecs_World_free(gecs_World* world);

/// Spawn an entity; a zero ID indicates failure.
gecs_Entity gecs_spawn(gecs_World* world);

bool gecs_Entity_alive(gecs_Entity entity);

bool gecs_World_observe_destroy(gecs_World* world, gecs_EntityPredestroyFn callback, void* user);

void gecs_World_unobserve_destroy(gecs_World* world, gecs_EntityPredestroyFn callback, void* user);

void gecs_Entity_destroy(gecs_Entity entity);

/// Register with the allocator's default alignment. Existing registrations
/// must match the size and destructor. Prefer GECS_COMPONENT for native types.
///
/// # Errors
///
/// Returns zero on allocation failure or incompatible registration.
gecs_Component gecs_Component_register(gecs_World* world, const char* name, size_t size, gecs_DestroyFn destroy);

/// Register a component and copy its name. Size includes tail padding and
/// must be a nonzero multiple of the requested power-of-two alignment.
/// A size-only registration can acquire an explicit alignment up to the
/// allocator's default before the world is frozen.
/// Returns zero for invalid or conflicting descriptors, a new type in a
/// frozen world, or allocation failure.
gecs_Component gecs_Component_register_desc(gecs_World* world, gecs_ComponentDesc desc);

/// Return a snapshot, or a zero descriptor for an unknown component.
/// The world owns the name until teardown. Alignment zero means that only
/// the size was supplied at registration.
gecs_ComponentDesc gecs_Component_desc(const gecs_World* world, gecs_Component component);

/// Borrow the reflected type (see glint/meta/meta.h), or NULL for an unknown
/// or layout-only component. The defining module must outlive the world.
const gmeta_TypeDesc* gecs_Component_meta(const gecs_World* world, gecs_Component component);

gecs_Component gecs_Component_find(const gecs_World* world, const char* name);

/// Copy the component value, or zero-initialize it when `value` is NULL.
/// A successful write transfers ownership. A failed attach preserves the old
/// value and leaves ownership with the caller. During replacement the new
/// value becomes visible before the old value is detached and destroyed.
void* gecs_Component_set(gecs_Entity entity, gecs_Component component, const void* value);

/// Borrow the value until removal, pool relocation or world teardown.
void* gecs_Component_get(gecs_Entity entity, gecs_Component component);

/// Return a zero reference if the entity is stale or the component is absent.
/// Replacement and pool relocation preserve references. Removal invalidates
/// them permanently, even if the same entity receives the component again.
gecs_ComponentRef gecs_Component_ref(gecs_Entity entity, gecs_Component component);

/// Borrow the current value with the same lifetime as gecs_Component_get.
/// Returns NULL if the reference is stale.
void* gecs_ComponentRef_resolve(gecs_ComponentRef ref);

bool gecs_ComponentRef_alive(gecs_ComponentRef ref);

/// Resolve the attachment immediately before invoking a reflected method.
/// A removed attachment yields GMETA_STALE_RECEIVER even after reattachment.
/// The method must keep the receiver's storage valid until it returns.
gmeta_CallStatus gecs_ComponentRef_invoke(
    gecs_ComponentRef ref,
    const gmeta_Method* method,
    const gmeta_CallSlot* args,
    size_t count,
    gmeta_CallSlot* result
);

bool gecs_Component_remove(gecs_Entity entity, gecs_Component component);

size_t gecs_Component_count(const gecs_World* world, gecs_Component component);

/// Get the entity at a component's dense index
gecs_Entity gecs_Component_entity(gecs_World* world, gecs_Component component, size_t dense_index);

/// Register a world context type
///
/// Contexts and components have separate registries. A reflected singleton
/// reserves its context name; it can only be constructed by its typed binding.
gecs_Component gecs_context_register(gecs_World* world, const char* name, size_t size, gecs_DestroyFn destroy);

/// Look up a registered context, including while the world is frozen.
gecs_Component gecs_context_find(const gecs_World* world, const char* name);

/// Returns NULL for a reflected singleton. Use gecs_context_remove to unload it.
void* gecs_context_set(gecs_World* world, gecs_Component context, const void* value);

void* gecs_context_get(const gecs_World* world, gecs_Component context);

bool gecs_context_remove(gecs_World* world, gecs_Component context);

#ifdef __cplusplus
#   define GECS_COMPONENT(world, type) \
    gecs_Component_register_desc((world), gecs_ComponentDesc {#type, sizeof(type), alignof(type), nullptr})
#else
#   define GECS_COMPONENT(world, type) \
    gecs_Component_register_desc((world), (gecs_ComponentDesc) {#type, sizeof(type), _Alignof(type), NULL})
#endif
#define GECS_CONTEXT(world, type) gecs_context_register((world), #type, sizeof(type), NULL)

#ifdef __cplusplus
}
#endif
