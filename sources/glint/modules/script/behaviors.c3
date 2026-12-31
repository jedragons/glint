module glint::modules::script;
import glint::core, glint::ecs, glint::meta, glint::modules::assets, glint::platform::log, glint::vfs, luau;

<* Manager-owned ECS component. The registry reference pins this entity's table until removal. *>
struct Behavior meta::@Component("gscript_behavior_Behavior")
{
    ScriptAsset* asset meta::@Ignore;
    Lua* lua meta::@Ignore;
    RegistryKey state_ref meta::@Ignore;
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
    bool destroying;
}

struct Behaviors
{
    Allocator* allocator;
    Runtime* rt;
    World* world;
    Vfs* vfs;
    Cache* cache;
    Component component;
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
    b.component = world.@register_component(Behavior, &release_state);
    if (!b.component || !register_scripts(b))
    {
        world.unobserve_destroy(&on_native_destroy, b);
        core::free(allocator, b);
        return null;
    }
    rt.behaviors = b;
    set_entity_destroy(rt, &on_destroy, b);
    set_entity_attach(rt, &on_attach, b);
    return b;
}

<*
 Load before replacing an existing behavior. Each attachment owns a fresh state table.
 Initial load and allocation failures leave one diagnostic on the runtime stack.
*>
fn bool behavior_attach(Behaviors* b, Entity entity, ZString path) @export("gscript_behavior_attach")
{
    if (!b) return false;
    Lua* lua = b.rt.lua;
    if (!path || entity.world != b.world || !entity.alive()) return fail(lua, "invalid behavior path or entity");
    if (b.shutting_down) return fail(lua, "cannot attach a behavior during shutdown");
    if (b.reloading) return fail(lua, "cannot attach a behavior during module reload");
    usz index = find_entry(b, entity.id);
    if (index < b.count && b.items[index].destroying)
    {
        return fail(lua, "cannot attach a behavior during its destroy callback");
    }

    ScriptAsset* asset = load_behavior(b, path);
    if (!asset) return false;

    detach_behavior(b, entity);
    if (!entity.alive() || !reserve_entry(b)) return fail(lua, "entity was destroyed or behavior allocation failed");

    Behavior component = { .asset = asset, .lua = lua };
    if (b.backend.js || b.backend.native)
    {
        component.lua = null;
    }
    else if (catch lua.exec_raw(&create_state, &component))
    {
        return false;
    }
    if (!entity.set(b.component, &component))
    {
        release_state(&component);
        return fail(lua, "behavior component allocation failed");
    }

    forget_entity(b.rt, entity);
    b.items[b.count++] = { .key = { entity.id, ++b.version }, .asset = asset };
    asset.attachments++;
    call_behavior(b, asset, "setup", entity);
    return true;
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
        if (!b.items[index].destroying) call_behavior(b, b.items[index].asset, "update", entity);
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
        if (entity.alive())
        {
            detach_behavior(b, entity);
        }
        usz index = find_entry(b, entity.id);
        if (index < b.count)
        {
            remove_entry(b, index);
        }
        forget_entity(b.rt, entity);
    }
    if (!assets::unregister(allocator, b.cache, "lua"))
    {
        b.shutting_down = false;
        return false;
    }
    b.rt.behaviors = null;
    set_entity_attach(b.rt, null, null);
    set_entity_destroy(b.rt, null, null);
    b.world.unobserve_destroy(&on_native_destroy, b);
    b.backend.close();
    core::free(allocator, b.items);
    core::free(allocator, b);
    return true;
}

fn int create_state(Lua* lua) @local
{
    Behavior* component = lua.context();
    lua.create_table();
    component.state_ref = lua.create_registry_value();
    return 0;
}

fn void release_state(void* value) @local
{
    Behavior* component = value;
    if (component.lua) component.lua.remove_registry_value(component.state_ref);
}

<* Return count for a missing ID. Callbacks can move entries, so never retain a row across a call. *>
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
 Swap the final entry into the removed slot. The ECS destructor releases the table.
 @require index < self.count : "Only live behavior rows can be removed."
*>
fn void remove_entry(Behaviors* self, usz index) @local
{
    Entity entity = { self.world, self.items[index].key.id };
    self.items[index].asset.attachments--;
    self.items[index] = self.items[--self.count];
    entity.remove(self.component);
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

fn void detach_behavior(Behaviors* self, Entity entity) @local
{
    usz index = find_entry(self, entity.id);
    if (index == self.count || self.items[index].destroying) return;
    ulong version = self.items[index].key.version;
    self.items[index].destroying = true;
    call_behavior(self, self.items[index].asset, "destroy", entity);
    index = find_entry(self, entity.id);
    if (index < self.count && self.items[index].key.version == version) remove_entry(self, index);
}

fn bool on_destroy(Entity entity, void* user) @local
{
    Behaviors* b = user;
    if (b.world != entity.world) return false;
    detach_behavior(b, entity);
    return true;
}

fn void on_native_destroy(Entity entity, void* user) @local
{
    Behaviors* b = user;
    usz index    = find_entry(b, entity.id);
    if (index < b.count && b.items[index].destroying) return;
    detach_behavior(b, entity);
    forget_entity(b.rt, entity);
}

fn bool on_attach(Entity entity, ZString path, void* user) @local
{
    return behavior_attach(user, entity, path);
}
