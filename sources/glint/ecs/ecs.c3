module glint::ecs;
import glint::meta;
import std::collections::list;
import std::core::mem, std::core::mem::alloc;

<*
 A world-local entity ID. The high 32 bits hold the generation and the low 32 bits hold the slot index.
 Zero is reserved for invalid handles.
*>
typedef Id = ulong;

<*
 One-based index into a world's component or context registry. The two registries assign IDs independently.
*>
typedef Component = uint;

<*
 Release resources owned by one value before replacement or removal. The ECS owns the storage at value.
*>
alias DestroyFn = fn void(void* value);

<* The size includes any tail padding needed to align consecutive values. *>
struct ComponentDesc
{
    ZString name;
    usz size;
    usz alignment;
    DestroyFn destroy;
}

<*
 Called while the entity and its components are still accessible, before component destructors run.
*>
alias EntityPredestroyFn = fn void(Entity entity, void* user);

<*
 Owns entity slots, component pools, singleton contexts and a resettable frame allocator.
 Create the world with new_world and keep it at a stable address until free.
*>
struct World
{
    Allocator allocator;
    DynamicArenaAllocator temp_allocator;
    Allocator temp_handle;

    List{Slot} slots;
    List{Pool} pools;
    List{Context} contexts;

    uint free_head;

    bool frozen;
    bool clearing;

    sz destroying;
    Mutation* mutation;
    EntityPredestroyFn predestroy;
    void* predestroy_user;
}

<*
 A borrowed world pointer and a generation-checked ID. The world must outlive every use of this handle.
*>
struct Entity meta::@Handle("glint.ecs.Entity")
{
    World* world meta::@Ignore;
    Id id meta::@Ignore;
}

<*
 A reference to one component attachment. The world must outlive every use of the reference.
*>
struct ComponentRef
{
    Entity entity;
    Component component;
    ulong instance;
}

<*
 Create an empty world with slot zero reserved. Release it with World.free.

 @param allocator : "The backing allocator must remain usable until the world is freed."
 @return "An owned world, or null if the world or its initial slots could not be allocated."
 @require allocator != null : "Pass a pointer to an allocator handle."
 @require *allocator != null : "Initialize the backing allocator before creating a world."
*>
fn World* new_world(Allocator* allocator) @export("gecs_World_new")
{
    World* w = alloc::new_try(*allocator, World) ?? null;
    if (!w) return null;

    w.allocator = *allocator;
    w.temp_allocator.init(w.allocator, 4096);
    w.temp_handle = &w.temp_allocator;
    w.slots.init(w.allocator, 0);
    w.pools.init(w.allocator, 0);
    w.contexts.init(w.allocator, 0);

    // Keep slot zero invalid, including after the first clear.
    if (!try_push{Slot}(&w.slots, {}))
    {
        alloc::free(w.allocator, w);
        return null;
    }
    return w;
}

<*
 Borrow the world's persistent allocator handle. The handle expires when the world is freed.

 @require self != null : "A world is required to borrow its allocator."
 @require self.allocator != null : "The world has no backing allocator."
*>
fn Allocator* World.mem(World* self) @export("glint_allocator")
{
    return &self.allocator;
}

<*
 Borrow the frame allocator. Its handle survives resets, but its allocations expire at reset or world teardown.

 @require self != null : "A world is required to borrow its frame allocator."
 @require self.temp_handle != null : "The frame allocator has not been initialized."
*>
fn Allocator* World.tmem(World* self) @export("glint_temp_allocator")
{
    return &self.temp_handle;
}

<*
 Invalidate all outstanding frame allocations and make their storage available for reuse.

 @require self != null : "A world is required to reset frame storage."
 @require self.temp_handle != null : "Initialize the frame allocator before resetting it."
*>
fn void World.reset_tmem(World* self) @export("gecs_World_reset_temp")
{
    self.temp_allocator.reset();
}

<*
 Destroy entities first, then remove all context values outside the retained set.
 Registrations survive. Recursive clears during teardown have no effect.

 @param contexts : "An array of count context IDs to retain, or null for an empty set."
 @require self != null : "A world is required for staged shutdown."
 @require count == 0 || contexts != null : "A nonempty retention list requires a context array."
*>
fn void World.clear_except_many(World* self, Component* contexts, usz count) @export("gecs_World_clear_except_many")
{
    if (self.clearing || self.destroying > 0 || self.mutation != null || (count && !contexts))
    {
        return;
    }

    self.clear_entities();

    self.clearing = true;
    defer self.clearing = false;
    for (sz i = 0; i < self.contexts.len(); i++)
    {
        bool retained = false;
        Component comp = (Component)(i + 1);

        for (usz j = 0; j < count; j++)
        {
            if (comp == contexts[j])
            {
                retained = true;
                break;
            }
        }

        if (!retained)
        {
            self.remove_context(comp);
        }
    }
}

<*
 Destroy entities and remove all context values except the selected singleton.

 @require self != null : "A world is required for staged shutdown."
*>
fn void World.clear_except(World* self, Component context) @export("gecs_World_clear_except")
{
    self.clear_except_many(&context, 1);
}

<*
 Destroy every live entity while keeping all context values available to callbacks.
 Calls during clearing or entity destruction have no effect.

 @require self != null : "A world is required to clear entities."
 @require self.slots.len() > 0 : "The world must reserve slot zero."
*>
fn void World.clear_entities(World* self) @export("gecs_World_clear_entities")
{
    if (self.clearing || self.destroying > 0 || self.mutation != null)
    {
        return;
    }

    self.clearing = true;
    defer self.clearing = false;
    for (sz i = 1; i < self.slots.len(); i++)
    {
        if (self.slots[i].alive)
        {
            Id id = make_entity((uint)i, self.slots[i].generation);
            Entity entity = { .id = id, .world = self };
            entity.destroy();
        }
    }
}

<*
 Destroy entities and context values, retaining registered types and the world's frozen state.

 @require self != null : "A world is required to clear its contents."
*>
fn void World.clear(World* self) @export("gecs_World_clear")
{
    self.clear_except_many(null, 0);
}

<*
 Permanently prevent spawning, new registrations and value writes.
 Reads, compatible registrations, removals and teardown remain available.

 @require self != null : "A world is required to freeze the registry."
 @ensure self.frozen : "The world must stay frozen."
*>
fn void World.freeze(World* self) @export("gecs_World_freeze")
{
    self.frozen = true;
}

<*
 Destroy all values and release the world, including its frame storage and allocator handles.
 Passing null or calling free during a clear or entity destruction has no effect.

 @require self == null || self.allocator != null : "A world must retain its backing allocator until teardown."
*>
fn void World.free(World* self) @export("gecs_World_free")
{
    if (self == null)
    {
        return;
    }

    if (self.clearing || self.destroying > 0 || self.mutation != null)
    {
        return;
    }

    Allocator allocator = self.allocator;
    self.clear();

    foreach (&pool : self.pools)
    {
        alloc::free(allocator, pool.name);
        alloc::free(allocator, pool.sparse.ptr);
        alloc::free(allocator, pool.rows.ptr);
        pool.free_data(allocator);
    }
    foreach (&context : self.contexts)
    {
        alloc::free(allocator, context.name);
    }

    self.pools.free();
    self.contexts.free();
    self.slots.free();
    self.temp_allocator.free();
    alloc::free(allocator, self);
}

<*
 Reuse a free slot or allocate a new one. Recycled slots carry a new generation.

 @return "A live entity, or a zero handle if frozen, clearing, out of slots or out of memory."
 @require self != null : "A world is required to spawn an entity."
 @require self.slots.len() > 0 : "The world must reserve slot zero."
 @require self.free_head < (usz)self.slots.len() : "The free list points outside the slot array."
 @require !self.slots[(sz)self.free_head].alive : "A live entity cannot be on the free list."
 @ensure return.id == (Id)0 || return.alive() : "A successful spawn must return a live entity."
*>
fn Entity World.spawn(World* self) @export("gecs_spawn")
{
    if (self.frozen || self.clearing)
    {
        return {};
    }

    uint index = self.free_head;
    if (index)
    {
        self.free_head = self.slots[(sz)index].next;
    }
    else
    {
        if ((usz)self.slots.len() >= uint::max) return {};
        index = (uint)self.slots.len();
        if (!try_push{Slot}(&self.slots, { .generation = 1 })) return {};
    }

    Slot* slot = &self.slots[(sz)index];
    slot.alive = true;
    return { self, make_entity(index, slot.generation) };
}

<*
 Tracks a slot's generation and lifetime. A reusable dead slot links to the next free slot through next.
 The destroying flag prevents recursive destruction of the same entity.
*>
struct Slot @private
{
    uint generation;
    uint next;
    bool alive;
    bool destroying;
}

<* Hooks may change other components or entities, including other rows in the same pool. *>
struct Mutation @private
{
    Id entity;
    Component component;
    Mutation* previous;
}

<*
 Stores one registered component type. Each live dense row pairs an entity ID with size bytes of data.
 For a live row i, sparse[rows[i].entity.index()] equals i + 1. Zero marks an absent component.
*>
struct Pool @private
{
    ZString name;
    sz size;
    sz alignment;
    DestroyFn destroy;
    TypeDesc* metadata;
    // Hook receivers must survive nested changes that move the dense buffers.
    bool indirect;

    // Slot to dense index plus one. Zero means absent.
    uint[] sparse;
    // These slices span capacity. Only the first count rows are live.
    Row[] rows;
    char[] data;

    sz count;
    ulong last_instance;
}

<*
 Both IDs move with the value during swap removal. Replacement keeps the same instance.
*>
struct Row @private
{
    Id entity;
    ulong instance;
}

<*
 A registered singleton type. The world owns the name even when the value has been removed.
*>
struct Context @private
{
    ZString name;
    sz size;
    DestroyFn destroy;
    void* value;
    TypeDesc* metadata;
    bool singleton;
    bool busy;
}

<*
 Pack a slot and its generation into a world-local ID.

 @require index != 0 : "Slot zero is reserved for invalid entities."
 @require generation != 0 : "A slot with a wrapped generation must never be reused."
*>
fn Id make_entity(uint index, uint generation) @private
{
    return (Id)(((ulong)generation << 32) | index);
}

<*
 Extract the slot index without checking whether the entity is alive.
*>
fn uint Id.index(self) => (uint)self;

<*
 Extract the generation used to reject handles from earlier uses of the same slot.
*>
fn uint Id.generation(self) => (uint)((ulong)self >> 32);

<*
 Check the world, slot and generation. Empty handles and stale IDs return false.
 An entity remains live while its pre-destroy observer runs.
*>
fn bool Entity.alive(self) meta::@Alive @export("gecs_Entity_alive")
{
    uint index = self.id.index();
    if (!self.world || !index || index >= (usz)self.world.slots.len()) return false;
    Slot* slot = &self.world.slots[(sz)index];
    return slot.alive && slot.generation == self.id.generation();
}

<*
 Install the world's single pre-destroy observer. Keep user data alive until the observer is removed.

 @return "False if the callback is null or an observer is already registered."
 @require self != null : "A world is required to install an observer."
 @ensure !return || self.predestroy == callback : "A successful registration must install the supplied callback."
*>
fn bool World.observe_destroy(&self, EntityPredestroyFn callback, void* user) @export("gecs_World_observe_destroy")
{
    if (!callback || self.predestroy) return false;
    self.predestroy = callback;
    self.predestroy_user = user;
    return true;
}

<* Borrow a registered observer's user data. The registration survives world clears. *>
fn void* World.destroy_observer_data(&self, EntityPredestroyFn callback)
{
    return self.predestroy == callback ? self.predestroy_user : null;
}

<*
 Remove the observer only if both its callback and user pointer match.

 @require self != null : "A world is required to remove an observer."
*>
fn void World.unobserve_destroy(&self, EntityPredestroyFn callback, void* user) @export("gecs_World_unobserve_destroy")
{
    if (self.predestroy == callback && self.predestroy_user == user)
    {
        self.predestroy = null;
        self.predestroy_user = null;
    }
}

<*
 Notify the observer, remove components and invalidate the handle before recycling its slot.
 Stale handles and recursive calls for the same entity have no effect.
*>
fn void Entity.destroy(self) meta::@Method @export("gecs_Entity_destroy")
{
    World* w = self.world;
    uint index = self.id.index();
    if (!self.alive() || w.slots[(sz)index].destroying || mutating(self))
    {
        return;
    }

    w.slots[(sz)index].destroying = true;
    w.destroying++;
    if (w.predestroy) w.predestroy(self, w.predestroy_user);
    for (sz i = 0; i < w.pools.len(); i++)
    {
        self.remove((Component)(i + 1));
    }

    // Callbacks can spawn entities and relocate the slot array.
    Slot* slot = &w.slots[(sz)index];
    slot.alive = false;
    slot.destroying = false;
    w.destroying--;

    // Retire the slot permanently if its generation wraps.
    slot.generation++;
    if (slot.generation)
    {
        slot.next = w.free_head;
        w.free_head = index;
    }
}

<*
 Look up a component by name, including in a frozen world. Return zero if it is absent.

 @require self != null : "A world is required for component lookup."
 @require name != null : "Pass a null-terminated component name."
*>
fn Component World.find_component(&self, ZString name) @export("gecs_Component_find")
{
    return find_type{Pool}(&self.pools, name);
}

<*
 Register a component type by copying its name. Repeated registrations must match the size and destructor.

 @param size : "Number of bytes in one component value."
 @param destroy : "Optional callback that releases resources held by each stored value."
 @return "The component ID, or zero if registration fails. Existing types still resolve after freezing."
 @require self != null : "A world is required to register a component."
*>
fn Component World.register_component(&self, ZString name, usz size, DestroyFn destroy) @export("gecs_Component_register")
{
    return register_type{Pool}(&self.pools, self.frozen, name, size, destroy);
}

<*
 Register a runtime layout. Every row must satisfy the alignment, including after pool growth.
 Return zero for invalid layouts and incompatible re-registrations.
*>
fn Component World.register_component_desc(&self, ComponentDesc desc) @export("gecs_Component_register_desc")
{
    if (!desc.alignment || !mem::is_valid_alignment(desc.alignment) || desc.size % desc.alignment)
    {
        return (Component)0;
    }
    return register_type{Pool}(&self.pools, self.frozen, desc.name, desc.size, desc.destroy, (sz)desc.alignment);
}

<*
 Copy the layout so that later registrations can move the pool array.
 The name belongs to the world. Size-only registration leaves alignment unspecified (zero).
*>
fn ComponentDesc World.component_desc(&self, Component component) @export("gecs_Component_desc")
{
    Pool* pool = self.pool(component);
    if (!pool) return {};
    return { pool.name, (usz)pool.size, (usz)pool.alignment, pool.destroy };
}

<* The type belongs to its defining module, independent of pool and row relocation. *>
fn TypeDesc* World.component_meta(&self, Component component) @export("gecs_Component_meta")
{
    Pool* pool = self.pool(component);
    return pool ? pool.metadata : null;
}

<*
 Borrow a component until removal, pool relocation or world teardown.
 Return null for a stale handle, unknown component or absent value.
*>
fn void* Entity.get(self, Component component) @export("gecs_Component_get")
{
    sz row;
    Pool* pool = lookup_component(self, component, &row);
    return pool ? pool.at(row) : null;
}

<*
 Capture the current attachment without retaining its address. Return a zero reference if absent.
*>
fn ComponentRef Entity.ref(self, Component component) @export("gecs_Component_ref")
{
    sz row;
    Pool* pool = lookup_component(self, component, &row);
    if (!pool) return {};
    return { self, component, pool.rows[row].instance };
}

<*
 Borrow the current value as with Entity.get. Removing and reattaching a component
 leaves old references stale even when the entity and dense index are unchanged.
*>
fn void* ComponentRef.resolve(self) @export("gecs_ComponentRef_resolve")
{
    sz row;
    Pool* pool = lookup_attachment(self, &row);
    return pool ? pool.at(row) : null;
}

fn bool ComponentRef.alive(self) @export("gecs_ComponentRef_alive") => self.resolve() != null;

<* Resolve once, using the pool's actual descriptor and storage for the receiver. *>
fn CallStatus ComponentRef.invoke(self, Method* method, CallSlot* args, usz count, CallSlot* result)
    @export("gecs_ComponentRef_invoke")
{
    sz row;
    Pool* pool = lookup_attachment(self, &row);
    if (!pool)
    {
        return STALE_RECEIVER;
    }
    if (!method || !method.invoke)
    {
        return INVALID_METHOD;
    }

    return method.invoke({ pool.metadata, pool.at(row), (usz)pool.size, null }, args, count, result);
}

<*
 Insert or replace a component. Self-assignment leaves the value intact.
 An allocation or attach failure preserves any existing value and leaves ownership with the caller.
 The new value is visible during attach. On success, the old value is detached and destroyed.
 Hooks may change other attachments but cannot recursively change this one or destroy its owner.

 @param value : "A full component to copy, including from the same pool, or null to zero-initialize."
 @return "The stored value, or null for a stale handle, unknown type, frozen world or allocation failure."
 @ensure return == null || return == self.get(component) : "The stored component must be reachable by its owner."
*>
fn void* Entity.set(self, Component component, void* value) @export("gecs_Component_set")
{
    if (!self.alive() || self.world.frozen || self.world.slots[(sz)self.id.index()].destroying)
    {
        return null;
    }
    Pool* pool = self.world.pool(component);
    if (!pool) return null;

    Allocator allocator = self.world.allocator;
    uint index = self.id.index();
    uint pos = pool.position(index);
    if (pool.indirect)
    {
        return set_hooked(self, component, pool, pos, value);
    }
    if (pos) return pool.replace(allocator, (sz)pos - 1, value);

    if (!pool.ensure_slot(allocator, index)) return null;
    return pool.append(allocator, self.id, value);
}

<*
 Destroy the component and fill its row with the last live row. This can change iteration order.

 @return "False if the handle is stale or the entity has no such component."
 @ensure !return || self.get(component) == null : "A removed component must no longer be reachable."
*>
fn bool Entity.remove(self, Component component) @export("gecs_Component_remove")
{
    if (!self.alive()) return false;
    Pool* pool = self.world.pool(component);
    if (!pool) return false;

    uint index = self.id.index();
    uint pos = pool.position(index);
    if (!pos) return false;

    if (pool.indirect)
    {
        return remove_hooked(self, component, pool, pos);
    }

    // Invalidate references before invoking a destructor.
    pool.count -= 1;
    pool.sparse[index] = 0;
    if (pool.destroy)
    {
        pool.destroy(pool.at((sz)pos - 1));
        // A destructor can register a new type and relocate the registry.
        pool = self.world.pool(component);
    }
    pool.fill_hole(pos);
    return true;
}

<*
 Count the live rows of a component pool. An unknown type has zero rows.

 @require self != null : "A world is required to count components."
*>
fn usz World.component_count(&self, Component component) @export("gecs_Component_count")
{
    Pool* pool = self.pool(component);
    return pool ? (usz)pool.count : 0;
}

<*
 Get the owner of a zero-based dense row. Removal can change which entity occupies a row.

 @return "A world-bound entity, or a zero handle for an unknown type or out-of-range row."
 @require self != null : "A world is required to enumerate a component pool."
*>
fn Entity World.component_entity(&self, Component component, usz row) @export("gecs_Component_entity")
{
    Pool* pool = self.pool(component);
    if (!pool || row >= (usz)pool.count) return {};
    return { self, pool.rows[row].entity };
}

<*
 Look up a context type by name even if it has no stored value. Return zero if unregistered.

 @require self != null : "A world is required for context lookup."
 @require name != null : "Pass a null-terminated context name."
*>
fn Component World.find_context(&self, ZString name) @export("gecs_context_find")
{
    return find_type{Context}(&self.contexts, name);
}

<*
 Register a singleton independently of entity components. The registry owns a copy of the name.
 Repeated registrations must match the size and destructor.

 @return "The context ID, or zero if registration fails. Existing types still resolve after freezing."
 @require self != null : "A world is required to register a context."
 @require name != null : "Pass a null-terminated context name."
*>
fn Component World.register_context(&self, ZString name, usz size, DestroyFn destroy) @export("gecs_context_register")
{
    return register_type{Context}(&self.contexts, self.frozen, name, size, destroy);
}

<*
 Store a singleton, copying the input before destroying any previous value.
 Self-assignment and allocation failure preserve the original value.

 @param value : "A complete context value to copy, or null to zero-initialize."
 @return "The stored value, or null for an unknown type, frozen world or allocation failure."
 @require self != null : "A world is required to store a context."
 @ensure return == null || return == self.get_context(id) : "The context must expose the stored value."
*>
fn void* World.set_context(&self, Component id, void* value) @export("gecs_context_set")
{
    Context* context = self.context(id);
    if (!context || context.singleton || self.frozen) return null;
    if (value && context.value == value) return value;

    void* copy = alloc::malloc_try(self.allocator, context.size) ?? null;
    if (!copy) return null;
    copy_value(copy, value, context.size);
    self.remove_context(id);
    self.context(id).value = copy;
    return copy;
}

<*
 Borrow a singleton until replacement, removal or world teardown. An unset or unknown context returns null.

 @require self != null : "A world is required to borrow a context."
*>
fn void* World.get_context(&self, Component id) @export("gecs_context_get")
{
    Context* context = self.context(id);
    return context ? context.value : null;
}

<*
 Run the singleton's destructor and release its storage while keeping its registration.

 @return "True if the context had a value to remove."
 @require self != null : "A world is required to remove a context."
 @ensure self.get_context(id) == null : "A removed context must have no stored value."
*>
fn bool World.remove_context(&self, Component id) @export("gecs_context_remove")
{
    Context* context = self.context(id);
    if (!context || !context.value) return false;

    void* value = context.value;
    if (context.singleton)
    {
        release_singleton(self, id, context);
        return true;
    }
    if (context.destroy) context.destroy(value);
    alloc::free(self.allocator, value);
    self.context(id).value = null;
    return true;
}

<*
 Grow a world registry or slot list before calling List.push so allocation failure is recoverable.

 @return "False if the list cannot grow. Existing entries remain valid on failure."
 @require items != null : "Pass the list to extend."
 @require items.allocator != null : "Initialize the list with the world's allocator."
 @require items.len() >= 0 && items.len() <= items.capacity : "The list length is outside its capacity."
*>
fn bool try_push(List{Type}* items, Type value) <Type> @private
{
    if (items.len() == items.capacity)
    {
        if (items.capacity > sz::max / Type::size / 2) return false;
        sz capacity = items.capacity ? items.capacity * 2 : 8;
        Type* entries = alloc::realloc_try(items.allocator, items.entries, capacity * Type::size) ?? null;
        if (!entries) return false;
        items.entries = entries;
        items.capacity = capacity;
    }
    items.push(value);
    return true;
}

<*
 Search one registry by name and convert the matching index to a one-based ID.

 @require entries != null : "Pass the registry to search."
 @require name != null : "A registry lookup needs a name."
 @ensure (uint)return <= (usz)entries.len() : "The type ID must belong to this registry."
*>
fn Component find_type(List{Entry}* entries, ZString name) <Entry> @private
{
    foreach (i, &entry : *entries)
    {
        if (entry.name == name) return (Component)(i + 1);
    }
    return (Component)0;
}

<*
 Resolve compatible types before checking the freeze flag. Publish a new ID only after copying the name.

 @require entries != null : "Pass the destination registry."
 @require entries.allocator != null : "Initialize the registry with the world's allocator."
 @ensure (uint)return <= (usz)entries.len() : "A registered ID must have a registry entry."
*>
fn Component register_type(List{Entry}* entries, bool frozen, ZString name, usz size,
                           DestroyFn destroy, sz alignment = 0, TypeDesc* metadata = null) <Entry> @private
{
    if (!name || !name[0] || !size || size > (usz)sz::max) return (Component)0;
    Component id = find_type{Entry}(entries, name);
    if (id)
    {
        Entry* entry = &(*entries)[(sz)id - 1];
        $if Entry == Context:
            if (entry.singleton) return (Component)0;
        $endif
        if (entry.size != (sz)size || entry.destroy != destroy) return (Component)0;
        $if Entry == Pool:
            // A layout-only registration can acquire metadata once, before freeze.
            if (metadata && entry.metadata != metadata && (entry.metadata || frozen)) return (Component)0;
            bool indirect = metadata && (metadata.on_attach || metadata.on_detach);
            if (indirect && !entry.indirect && entry.rows.len != 0)
            {
                return (Component)0;
            }
            if (alignment && entry.alignment != alignment)
            {
                // A size-only registration already has ordinary allocator alignment.
                if (frozen || entry.alignment || alignment > mem::DEFAULT_MEM_ALIGNMENT) return (Component)0;
                entry.alignment = alignment;
            }
            if (!entry.metadata && metadata)
            {
                entry.metadata = metadata;
                entry.indirect = indirect;
            }
        $endif
        return id;
    }
    if (frozen || (usz)entries.len() >= uint::max) return (Component)0;

    sz bytes = name.len() + 1;
    char* copy = alloc::malloc_try(entries.allocator, bytes) ?? null;
    if (!copy) return (Component)0;
    mem::copy(copy, name, bytes);
    Entry entry = { .name = (ZString)copy, .size = (sz)size, .destroy = destroy };
    $if Entry == Pool:
        entry.alignment = alignment;
        entry.metadata = metadata;
        entry.indirect = metadata && (metadata.on_attach || metadata.on_detach);
    $endif
    if (!try_push{Entry}(entries, entry))
    {
        alloc::free(entries.allocator, copy);
        return (Component)0;
    }
    return (Component)entries.len();
}

fn Pool* lookup_attachment(ComponentRef ref, sz* row) @private
{
    Pool* pool = lookup_component(ref.entity, ref.component, row);
    if (!pool || pool.rows[*row].instance != ref.instance) return null;
    return pool;
}

<* Find a live component in one sparse lookup. The dense row is valid only on success. *>
fn Pool* lookup_component(Entity entity, Component component, sz* row) @private
{
    if (!entity.alive()) return null;
    Pool* pool = entity.world.pool(component);
    if (!pool) return null;
    uint pos = pool.position(entity.id.index());
    if (!pos) return null;
    *row = (sz)pos - 1;
    return pool;
}

<*
 Resolve a one-based component ID, or return null if unknown. Registering a type may move the pool.

 @require self != null : "A world is required to resolve a component ID."
*>
fn Pool* World.pool(&self, Component id)
{
    if (!id || (uint)id > (usz)self.pools.len()) return null;
    return &self.pools[(sz)id - 1];
}

<*
 Resolve a one-based context ID, or return null if unknown. Registration may move the entry.

 @require self != null : "A world is required to resolve a context ID."
*>
fn Context* World.context(&self, Component id)
{
    if (!id || (uint)id > (usz)self.contexts.len()) return null;
    return &self.contexts[(sz)id - 1];
}

<*
 Look up a slot's dense row plus one. Slots outside the sparse array have no component.

 @require self != null : "A pool is required for sparse lookup."
 @ensure return <= (usz)self.rows.len : "A sparse entry points beyond dense storage."
*>
fn uint Pool.position(&self, uint index)
{
    return index < (usz)self.sparse.len ? self.sparse[index] : 0;
}

fn bool mutating(Entity self, Component component = (Component)0) @private
{
    for (Mutation* frame = self.world.mutation; frame != null; frame = frame.previous)
    {
        if (frame.entity == self.id && (!component || frame.component == component))
        {
            return true;
        }
    }
    return false;
}

<* Keep the old value until attach succeeds. No allocation can fail after that point. *>
fn void* set_hooked(Entity self, Component component, Pool* pool, uint pos, void* value) @private
{
    if (mutating(self, component))
    {
        return null;
    }
    void* previous = pos ? pool.at((sz)pos - 1) : null;
    if (previous != null && previous == value)
    {
        return previous;
    }
    Allocator allocator = self.world.allocator;
    void* next = alloc::calloc_aligned(allocator, pool.size, pool.alignment) ?? null;
    if (next == null)
    {
        return null;
    }
    if (value != null)
    {
        mem::copy(next, value, pool.size);
    }
    uint index = self.id.index();
    if (pos)
    {
        *(void**)pool.cell((sz)pos - 1) = next;
    }
    else if (!pool.ensure_slot(allocator, index) || !pool.append(allocator, self.id, &next))
    {
        alloc::free_aligned(allocator, next);
        return null;
    }

    Mutation frame = { self.id, component, self.world.mutation };
    self.world.mutation = &frame;
    defer self.world.mutation = frame.previous;
    TypeDesc* type = pool.metadata;
    DestroyFn destroy = pool.destroy;
    if (type.on_attach && !type.on_attach(next, self))
    {
        pool = self.world.pool(component);
        if (previous != null)
        {
            *(void**)pool.cell((sz)pool.position(index) - 1) = previous;
        }
        else
        {
            pool.erase(index);
        }
        alloc::free_aligned(allocator, next);
        return null;
    }
    if (previous != null)
    {
        if (type.on_detach)
        {
            type.on_detach(previous, self);
        }
        if (destroy)
        {
            destroy(previous);
        }
        alloc::free_aligned(allocator, previous);
    }
    return next;
}

fn bool remove_hooked(Entity self, Component component, Pool* pool, uint pos) @private
{
    if (mutating(self, component))
    {
        return false;
    }
    Mutation frame = { self.id, component, self.world.mutation };
    self.world.mutation = &frame;
    defer self.world.mutation = frame.previous;
    void* value = pool.at((sz)pos - 1);
    if (pool.metadata.on_detach)
    {
        pool.metadata.on_detach(value, self);
    }
    pool = self.world.pool(component);
    pool.erase(self.id.index());
    if (pool.destroy)
    {
        pool.destroy(value);
    }
    alloc::free_aligned(self.world.allocator, value);
    return true;
}

fn void Pool.erase(&self, uint index)
{
    uint pos = self.sparse[index];
    self.count -= 1;
    self.sparse[index] = 0;
    self.fill_hole(pos);
}

fn void Pool.fill_hole(&self, uint pos)
{
    sz row = (sz)pos - 1;
    if (row != self.count)
    {
        mem::copy(self.cell(row), self.cell(self.count), self.stride());
        Row moved = self.rows[self.count];
        self.rows[row] = moved;
        self.sparse[moved.entity.index()] = pos;
    }
}

fn sz Pool.stride(&self) => self.indirect ? void*::size : self.size;

fn void* Pool.at(&self, sz row)
{
    char* cell = self.cell(row);
    return self.indirect ? *(void**)cell : cell;
}

<*
 Address an allocated row. During removal the old last row is still readable after count decreases.

 @require self != null : "A pool is required to address a row."
 @require self.size > 0 : "A component must occupy at least one byte."
 @require row >= 0 && row < self.rows.len : "The dense row is outside the allocated capacity."
 @require self.data.len / self.stride() == self.rows.len : "The value and row buffers must have matching capacities."
*>
fn char* Pool.cell(&self, sz row) => &self.data[row * self.stride()];

<*
 Grow the sparse array as needed and mark every newly allocated slot absent.

 @require self != null : "A pool is required to grow sparse storage."
 @require allocator != null : "Use the pool's backing allocator for sparse storage."
 @require index != 0 : "Slot zero cannot own a component."
 @ensure !return || index < (usz)self.sparse.len : "Sparse storage must cover the requested slot on success."
*>
fn bool Pool.ensure_slot(&self, Allocator allocator, uint index)
{
    sz old = self.sparse.len;
    if (index < (usz)old) return true;
    sz capacity = old ?: 8;
    while ((usz)capacity <= index)
    {
        if (capacity > sz::max / uint::size / 2) return false;
        capacity *= 2;
    }
    uint* sparse = alloc::realloc_try(allocator, self.sparse.ptr, capacity * uint::size) ?? null;
    if (!sparse) return false;
    sparse[old..capacity - 1] = 0;
    self.sparse = sparse[:capacity];
    return true;
}

<*
 Copy one value, allowing overlap. A null source clears the destination.

 @require out != null : "A component or context needs writable destination storage."
 @require size > 0 : "A stored value must occupy at least one byte."
*>
fn void copy_value(void* out, void* value, sz size) @private
{
    if (value)
    {
        mem::move(out, value, size);
    }
    else
    {
        mem::clear(out, size);
    }
}

<*
 Replace a live row. When a destructor runs, preserve the input before releasing the old value.
 Return null if the temporary copy fails.

 @require self != null : "A pool is required to replace a value."
 @require allocator != null : "A replacement may need a temporary copy."
 @require row >= 0 && row < self.count : "Only a live component row can be replaced."
*>
fn void* Pool.replace(&self, Allocator allocator, sz row, void* value)
{
    void* out = self.at(row);
    if (out == value) return out;
    sz size = self.size;
    void* copy = null;
    if (self.destroy)
    {
        if (value)
        {
            copy = alloc::malloc_try(allocator, size) ?? null;
            if (!copy) return null;
            mem::copy(copy, value, size);
            value = copy;
        }
        self.destroy(out);
    }
    copy_value(out, value, size);
    alloc::free(allocator, copy);
    return out;
}

<*
 Append an absent component and publish its sparse entry after both dense buffers are ready.
 The input may refer to another live row in this pool.

 @require self != null : "A pool is required to insert a value."
 @require allocator != null : "Use the pool's backing allocator for dense storage."
 @require self.size > 0 : "A component must occupy at least one byte."
 @require self.count >= 0 && self.count <= self.rows.len : "The live row count exceeds dense storage."
 @require id.index() != 0 && id.generation() != 0 : "A component needs a valid entity ID."
 @require id.index() < (usz)self.sparse.len : "Reserve the sparse slot before appending."
 @require self.sparse[id.index()] == 0 : "Replace the existing component instead of appending a duplicate."
 @ensure return == null || self.sparse[id.index()] == (uint)self.count : "The new slot must map to the last row."
*>
fn void* Pool.append(&self, Allocator allocator, Id id, void* value)
{
    sz row = self.count;
    sz stride = self.stride();
    // Never wrap and reuse an instance held by an old reference.
    if ((usz)row >= uint::max || self.last_instance == ulong::max) return null;
    if (row == self.rows.len)
    {
        if (row > sz::max / Row::size / 2) return null;
        sz capacity = row ? row * 2 : 8;
        if (capacity > sz::max / stride) return null;

        Row* rows = alloc::malloc_try(allocator, capacity * Row::size) ?? null;
        if (!rows) return null;
        sz alignment = self.alignment > mem::DEFAULT_MEM_ALIGNMENT ? self.alignment : 0;
        char* data = allocator.acquire(capacity * stride, NO_ZERO, alignment) ?? null;
        if (!data)
        {
            alloc::free(allocator, rows);
            return null;
        }
        if (row)
        {
            mem::copy(rows, self.rows.ptr, row * Row::size);
            mem::copy(data, self.data.ptr, row * stride);
        }

        // The input may point inside the old buffer. Keep it alive until copied.
        copy_value(data + row * stride, value, stride);
        alloc::free(allocator, self.rows.ptr);
        self.free_data(allocator);
        self.rows = rows[:capacity];
        self.data = data[:capacity * stride];
    }
    else
    {
        copy_value(self.cell(row), value, stride);
    }
    self.last_instance++;
    self.rows[row] = { id, self.last_instance };
    self.sparse[id.index()] = (uint)++self.count;
    return self.at(row);
}

<* Windows requires the release operation to match the allocation's alignment mode. *>
fn void Pool.free_data(&self, Allocator allocator)
{
    if (self.data.ptr) allocator.release(self.data.ptr, self.alignment > mem::DEFAULT_MEM_ALIGNMENT);
}
