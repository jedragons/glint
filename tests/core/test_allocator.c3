module glint::tests::allocator;
import std::core::mem, std::core::mem::alloc;

<* Matches gtest_Allocations. A zero failure index disables that injection point. *>
struct Allocations
{
    usz calls;
    usz live;
    usz denied;
    usz fail_at;
    usz fail_from;
    bool fail_next;
    bool fail_all;
    bool fail_realloc;
}

struct TestAllocator (Allocator) @private
{
    Allocator handle;
    TrackingAllocator tracker;
    Allocations* counters;
}

<*
 Create a tracked allocator for one C fixture. The fixture owns the counters.
 @require counters != null : "Pass the fixture's failure controls and allocation counters."
 @ensure return != null : "The fixture needs an allocator handle."
*>
fn Allocator* new_test_allocator(Allocations* counters) @export("gtest_allocator_new")
{
    TestAllocator* state = alloc::new(mem, TestAllocator);
    state.handle = state;
    state.counters = counters;
    state.tracker.init(mem);
    return &state.handle;
}

<* Report outstanding allocations and release tracking state after fixture teardown. *>
fn usz free_test_allocator(Allocator* handle) @export("gtest_allocator_free")
{
    if (!handle)
    {
        return 0;
    }

    TestAllocator* state = handle.ptr;
    usz live = (usz)state.tracker.allocation_count();
    if (live)
    {
        state.tracker.print_report();
    }

    state.tracker.free();
    alloc::free(mem, state);
    return live;
}

fn bool deny(Allocations* counters, bool resize) @local
{
    usz call = ++counters.calls;
    bool denied = counters.fail_all || counters.fail_next || (resize && counters.fail_realloc) ||
        call == counters.fail_at || (counters.fail_from && call >= counters.fail_from);
    counters.fail_next = false;
    if (denied)
    {
        counters.denied++;
    }

    return denied;
}

<* Track successful allocations only. *>
fn void*? TestAllocator.acquire(&self, sz size, AllocInitType init_type, sz alignment) @dynamic
{
    if (deny(self.counters, false))
    {
        return mem::OUT_OF_MEMORY~;
    }

    void* ptr = self.tracker.acquire(size, init_type, alignment)!;
    self.counters.live++;
    return ptr;
}

<* A failed resize preserves the original pointer and live count. *>
fn void*? TestAllocator.resize(&self, void* ptr, sz size, sz alignment) @dynamic
{
    if (deny(self.counters, true))
    {
        return mem::OUT_OF_MEMORY~;
    }

    return self.tracker.resize(ptr, size, alignment);
}

<*
 Release tracked allocations even while simulating failure.
 @require self.counters.live > 0 : "A release must correspond to a live allocation."
*>
fn void TestAllocator.release(&self, void* ptr, bool aligned) @dynamic
{
    self.tracker.release(ptr, aligned);
    self.counters.live--;
}
