#pragma once

#include <glint/core/alloc.h>

#include <stdbool.h>
#include <stddef.h>

/// Zero-initialize before use. Failure indices are one-based and zero disables them.
typedef struct gtest_Allocations {
    size_t calls;
    size_t live;
    size_t denied;
    size_t fail_at;
    size_t fail_from;
    bool fail_next;
    bool fail_all;
    bool fail_realloc;
} gtest_Allocations;

/// Keep the counters alive until the allocator is released.
galloc_Allocator* gtest_allocator_new(gtest_Allocations* counters);

/// Report leaks and release the tracker. Returns the number of outstanding allocations.
size_t gtest_allocator_free(galloc_Allocator* allocator);
