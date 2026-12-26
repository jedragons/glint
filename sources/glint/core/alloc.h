#pragma once

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct galloc_Allocator galloc_Allocator;

/// Borrow the process-wide C3 libc allocator. The handle never needs to be released.
galloc_Allocator* galloc_malloc_allocator(void);

/// Compare two borrowed handles, including copies held by an ECS world.
bool galloc_same(const galloc_Allocator* a, const galloc_Allocator* b);

void* galloc_alloc(galloc_Allocator* allocator, size_t bytes);

/// A null pointer is a no-op, even when the allocator is null.
void galloc_free(galloc_Allocator* allocator, void* ptr);

void* galloc_calloc(galloc_Allocator* allocator, size_t count, size_t size);

void* galloc_realloc(galloc_Allocator* allocator, void* ptr, size_t new_size);

#ifdef __cplusplus
}
#endif
