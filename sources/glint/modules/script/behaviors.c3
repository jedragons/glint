module glint::modules::script;
import glint::core, glint::ecs, glint::meta, glint::modules::assets, glint::platform::log, glint::vfs, luau;
import std::core::mem;

faultdef INVALID_BEHAVIOR_PATH, BEHAVIOR_ALLOCATION_FAILED, BEHAVIOR_ATTACH_FAILED;

<* Detached copies share a path independent of the VM and cache. Only attached values borrow an asset. *>
struct Behavior meta::@Component("glint.script.Behavior")
{
    ScriptAsset* asset meta::@Ignore;
    BehaviorPath* path meta::@Ignore;
}

struct BehaviorPath @local
{
    Allocator* allocator;
    usz refs;
    // Followed by the null-terminated virtual path.
}

struct Snapshot @private
{
    Id id;
    ulong version;
}

struct Entry @private
{
    Snapshot key;
    ScriptAsset* asset;
}

struct Behaviors
{
    Allocator* allocator;
    Runtime* rt;
    World* world;
    Vfs* vfs;
    Cache* cache;
    Component component;
    BehaviorPath* request; // Native attach caller waiting for a diagnostic on the runtime stack.
    Entry* items;
    usz count;
    usz capacity;
    ulong version;
    bool shutting_down;
    ScriptAsset* scripts;
    ScriptAsset* importer;
    bool changed;
    bool reloading;
    Backend backend;
}

fn void? Behavior.init(&self, ZString path) meta::@Constructor
{
    return copy_path(self, core::malloc_allocator(), path);
}

fn void Behavior.retain(&self) meta::@Retain
{
    self.asset = null;
    if (self.path) self.path.refs++;
}

fn void Behavior.destroy(&self) meta::@Destructor
{
    if (self.path && --self.path.refs == 0) core::free(self.path.allocator, self.path);
    *self = {};
}

<*
 Load and reserve before committing. For replacements, the old component's
 detach hook runs destroy before publishing the new update entry and setup.
*>
fn void? Behavior.attach(&self, Entity entity) meta::@OnAttach
{
    Behaviors* b = entity.world.destroy_observer_data(&on_native_destroy);
    if (!b || !self.path || b.shutting_down || b.reloading) return BEHAVIOR_ATTACH_FAILED~;
    ZString path = (ZString)(self.path + 1);
    int top = b.rt.lua.top();
    self.asset = load_behavior(b, path);
    if (!self.asset)
    {
        // The native attach API returns the loader diagnostic on its caller's stack.
        if (b.request != self.path) report_error(b.rt.lua, path, top, "behavior load failed");
        return BEHAVIOR_ATTACH_FAILED~;
    }
    if (find_entry(b, entity.id) < b.count) return;
    if (!reserve_entry(b)) return BEHAVIOR_ALLOCATION_FAILED~;
    install_entry(b, entity, self.asset);
}

fn void Behavior.detach(&self, Entity entity) meta::@OnDetach
{
    Behaviors* b = entity.world.destroy_observer_data(&on_native_destroy);
    if (!b) return;
    call_behavior(b, self.asset, "destroy", entity);
    // Other entities can have moved while running the callback.
    usz index = find_entry(b, entity.id);
    if (index == b.count) return;
    remove_entry(b, index);
    Behavior* next = entity.get(b.component);
    if (next && next != self) install_entry(b, entity, next.asset);
}

<* Borrow a cached asset's virtual path until the cache unloads it. *>
fn ZString asset_path(ScriptAsset* asset) @export("gscript_asset_path") => asset ? asset.path : null;

<*
 Register the behavior component, destruction observer and script asset callbacks.
 The runtime, world, VFS and cache must outlive the manager.
 @return "The world's sole behavior manager, or null if initialization failed."
*>
fn Behaviors* new_behavior(Runtime* rt, World* world, Vfs* vfs, Cache* cache) @export("gscript_behavior_new")
{
    if (!rt || rt.behaviors || !world || !vfs || !cache) return null;
    Allocator* allocator = world.mem();
    Behaviors* b         = core::calloc(allocator, 1, Behaviors::size);
    if (!b) return null;
    b.allocator = allocator;
    b.rt = rt;
    b.world = world;
    b.vfs = vfs;
    b.cache = cache;
    if (!world.observe_destroy(&on_native_destroy, b))
    {
        core::free(allocator, b);
        return null;
    }
    b.component = world.@register_component(Behavior);
    if (!b.component || !register_scripts(b))
    {
        world.unobserve_destroy(&on_native_destroy, b);
        core::free(allocator, b);
        return null;
    }
    rt.behaviors = b;
    set_entity_attach(rt, &on_attach, b);
    return b;
}

<*
 Load before replacing an existing behavior. Both hooks see the same entity fields.
 Initial load and allocation failures leave one diagnostic on the runtime stack.
*>
fn bool behavior_attach(Behaviors* b, Entity entity, ZString path) @export("gscript_behavior_attach")
{
    if (!b) return false;
    Lua* lua = b.rt.lua;
    if (!path || entity.world != b.world || !entity.alive()) return fail(lua, "invalid behavior path or entity");
    if (b.shutting_down) return fail(lua, "cannot attach a behavior during shutdown");
    if (b.reloading) return fail(lua, "cannot attach a behavior during module reload");
    Behavior component;
    if (catch copy_path(&component, b.allocator, path)) return fail(lua, "cannot copy behavior path");
    int top = lua.top();
    BehaviorPath* parent = b.request;
    b.request = component.path;
    defer b.request = parent;
    if (entity.set(b.component, &component)) return true;
    component.destroy();
    if (lua.top() == top) return fail(lua, "cannot attach behavior");
    return false;
}

<* Poll watched assets and dispatch one update to each surviving attachment in the snapshot. *>
fn bool behavior_update(Allocator* allocator, Behaviors* b) @export("gscript_behavior_update")
{
    return update(allocator, b, true);
}

<*
 The asset module polls once per frame. Standalone callers request polling here instead.
 Callback errors disable their shared asset until reload. Infrastructure errors reach the caller.
*>
fn bool update(Allocator* allocator, Behaviors* b, bool poll) @private
{
    if (!b) return false;
    if (b.importer || b.reloading) return fail(b.rt.lua, "cannot update behaviors recursively");
    if (poll) assets::poll(allocator, b.cache);
    if (b.changed) reload_scripts(b);

    usz count = b.count;
    if (!count) return true;
    if (count > usz::max / Snapshot::size) return fail(b.rt.lua, "too many behaviors");
    Snapshot* snapshot = core::alloc(allocator, count * Snapshot::size);
    if (!snapshot) return fail(b.rt.lua, "could not allocate behavior update list");
    defer core::free(allocator, snapshot);
    for (usz i = 0; i < count; i++) snapshot[i] = b.items[i].key;
    for (usz i = 0; i < count; i++)
    {
        Snapshot key = snapshot[i];
        usz index    = find_entry(b, key.id);
        if (index == b.count || b.items[index].key.version != key.version) continue;
        Entity entity = { b.world, key.id };
        if (!entity.alive())
        {
            forget_entity(b.rt, entity);
            remove_entry(b, index);
            continue;
        }
        call_behavior(b, b.items[index].asset, "update", entity);
    }
    return true;
}

<*
 Run remaining destroy hooks and release the manager before closing the VM.
 @return "False if a callback or teardown is active. The caller can retry later."
*>
fn bool behavior_destroy(Allocator* allocator, Behaviors* b) @export("gscript_behavior_destroy")
{
    if (!b)
    {
        return true;
    }
    if (b.shutting_down || b.importer || b.reloading || assets::busy(b.cache))
    {
        return false;
    }
    b.shutting_down = true;
    while (b.count)
    {
        Entity entity = { b.world, b.items[b.count - 1].key.id };
        if (!entity.remove(b.component))
        {
            b.shutting_down = false;
            return false;
        }
    }
    if (!assets::unregister(allocator, b.cache, "lua"))
    {
        b.shutting_down = false;
        return false;
    }
    b.rt.behaviors = null;
    set_entity_attach(b.rt, null, null);
    b.world.unobserve_destroy(&on_native_destroy, b);
    b.backend.close();
    core::free(allocator, b.items);
    core::free(allocator, b);
    return true;
}

fn void? copy_path(Behavior* self, Allocator* allocator, ZString path) @local
{
    if (!path || !path[0]) return INVALID_BEHAVIOR_PATH~;
    usz size = (usz)path.len() + 1;
    BehaviorPath* copy = core::alloc(allocator, BehaviorPath::size + size);
    if (!copy) return BEHAVIOR_ALLOCATION_FAILED~;
    *copy = { allocator, 1 };
    mem::copy(copy + 1, path, (sz)size);
    *self = { .path = copy };
}

fn void install_entry(Behaviors* b, Entity entity, ScriptAsset* asset) @local
{
    b.items[b.count++] = { .key = { entity.id, ++b.version }, .asset = asset };
    asset.attachments++;
    call_behavior(b, asset, "setup", entity);
}

<*
 Return count for a missing ID. Callbacks can move entries, so never retain a row across a call.
 @require self != null
*>
fn usz find_entry(Behaviors* self, Id id) @local
{
    for (usz i = 0; i < self.count; i++)
    {
        if (self.items[i].key.id == id) return i;
    }
    return self.count;
}

fn bool reserve_entry(Behaviors* self) @local
{
    if (self.count < self.capacity) return true;
    if (self.capacity > usz::max / 2 / Entry::size) return false;
    usz capacity = self.capacity ? self.capacity * 2 : 8;
    Entry* items = core::realloc(self.allocator, self.items, capacity * Entry::size);
    if (!items) return false;
    self.items = items;
    self.capacity = capacity;
    return true;
}

<*
 Swap the final entry into the removed slot.
 @require self != null
 @require index < self.count : "Only live behavior rows can be removed."
*>
fn void remove_entry(Behaviors* self, usz index) @local
{
    self.items[index].asset.attachments--;
    self.items[index] = self.items[--self.count];
}

fn void call_behavior(Behaviors* self, ScriptAsset* asset, ZString callback, Entity entity) @local
{
    if (asset.disabled) return;
    Lua* lua = self.rt.lua;
    int top  = lua.top();
    ScriptAsset* parent = self.importer;
    self.importer = asset;
    bool ok = self.backend.call(self.rt, asset.live.reference, callback, entity);
    self.importer = parent;
    if (ok) return;
    report_error(lua, asset.path, top, "unknown script callback error");
    asset.disabled = true;
}

fn void report_error(Lua* lua, ZString path, int top, ZString fallback) @private
{
    ZString message = lua.error_message(fallback, top);
    log::log(log::Level.ERROR, "[script] %s: %s", path, message);
    lua.set_top(top);
}

fn void on_native_destroy(Entity entity, void* user) @local
{
    Behaviors* b = user;
    // Run detach while all other components and the entity's script fields are live.
    entity.remove(b.component);
    forget_entity(b.rt, entity);
}

fn bool on_attach(Entity entity, ZString path, void* user) @local
{
    return behavior_attach(user, entity, path);
}
