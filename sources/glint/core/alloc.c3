module glint::core;
import std::core::mem::alloc, std::core::mem::allocators;

Allocator heap @local = &allocators::LIBC_ALLOCATOR;

<* Borrow a stable handle to the standard library's libc allocator across frames and callbacks. *>
fn Allocator* malloc_allocator() @export("galloc_malloc_allocator") => &heap;

fn void* alloc(Allocator* allocator, usz bytes) @export("galloc_alloc")
{
    if (bytes > (usz)sz::max)
    {
        return null;
    }

    return alloc::malloc_try(*allocator, (sz)bytes) ?? null;
}

<*
 Free a block, allowing cleanup of an uninitialized handle when the block is null.
 @require !ptr || allocator != null : "A live allocation requires its allocator."
*>
fn void free(Allocator* allocator, void* ptr) @export("galloc_free")
{
    if (!ptr) return;
    alloc::free(*allocator, ptr);
}

fn void* calloc(Allocator* allocator, usz count, usz size) @export("galloc_calloc")
{
    if (count == 0 || size == 0 || count > (usz)sz::max / size)
    {
        return null;
    }

    return allocator.acquire((sz)(count * size), ZERO) ?? null;
}

fn void* realloc(Allocator* allocator, void* ptr, usz new_size) @export("galloc_realloc")
{
    if (new_size > (usz)sz::max)
    {
        return null;
    }

    return alloc::realloc_try(*allocator, ptr, (sz)new_size) ?? null;
}

<* A world copies its allocator interface, so handle addresses alone cannot identify the allocator. *>
fn bool same(Allocator* a, Allocator* b) @export("galloc_same")
{
    return a && b && *a == *b;
}
