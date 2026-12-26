module glint::modules::script;
import glint::core, glint::ecs, luau::raw, libc;

const ZString BEHAVIOR_TYPE @private = "gscript_behavior_Behavior";

<* Manager-owned ECS component. The registry reference pins this entity's table until removal. *>
struct Behavior
{
    ScriptAsset* asset;
    State* lua;
    int state_ref;
}

struct ScriptAsset
{
    int reference;
    ZString path;
    ZString native_path;
    bool dirty;
    bool disabled;
}

typedef Vfs = void;
typedef Cache = void;
alias AssetLoad @local = fn bool(Allocator* allocator, void* instance, ZString path, void* user);
alias AssetUnload @local = fn void(Allocator* allocator, void* instance, void* user);

extern fn bool cache_busy(Cache* cache) @local @cname("gasset_Cache_busy");
extern fn bool cache_register(
    Allocator* allocator,
    Cache* cache,
    ZString kind,
    usz size,
    AssetLoad load,
    AssetLoad reload,
    AssetUnload unload,
    void* user
) @local @cname("gasset_Cache_register");
extern fn bool cache_unregister(Allocator* allocator, Cache* cache, ZString kind) @local @cname("gasset_Cache_unregister");
extern fn void* cache_load(Allocator* allocator, Cache* cache, ZString kind, ZString path) @local @cname("gasset_Cache_load");
extern fn bool cache_reload(Allocator* allocator, Cache* cache, ZString kind, ZString path) @local @cname("gasset_Cache_reload");
extern fn bool cache_watch(Allocator* allocator, Cache* cache, ZString kind, ZString path, ZString native_path) @local @cname("gasset_Cache_watch");
extern fn void cache_poll(Allocator* allocator, Cache* cache) @local @cname("gasset_Cache_poll");
extern fn char* vfs_read(Allocator* allocator, Vfs* vfs, ZString path, usz* size) @local @cname("gvfs_read");
extern fn ZString real_path(Allocator* allocator, Vfs* vfs, ZString path) @local @cname("gvfs_real_path");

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
    bool reload_failed;
    usz callback_depth;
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
    if (!rt || !world || !vfs || !cache) return null;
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
    b.component = world.register_component(BEHAVIOR_TYPE, Behavior::size, &release_state);
    if (!b.component || !cache_register(allocator, cache, "lua", ScriptAsset::size, &asset_load, &asset_reload, &asset_unload, b))
    {
        world.unobserve_destroy(&on_native_destroy, b);
        core::free(allocator, b);
        return null;
    }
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
    State* l = b.rt.lua;
    if (!path || entity.world != b.world || !entity.alive()) return fail(l, "invalid behavior path or entity");
    if (b.shutting_down) return fail(l, "cannot attach a behavior during shutdown");
    usz index = find_entry(b, entity.id);
    if (index < b.count && b.items[index].destroying)
    {
        return fail(l, "cannot attach a behavior during its destroy callback");
    }

    b.reload_failed = false;
    ScriptAsset* asset = cache_load(b.allocator, b.cache, "lua", path);
    if (!asset)
    {
        if (!b.reload_failed) return fail(l, "could not allocate behavior asset");
        b.reload_failed = false;
        return false;
    }

    detach_behavior(b, entity);
    if (!entity.alive() || !reserve_entry(b)) return fail(l, "entity was destroyed or behavior allocation failed");

    Behavior component = { .asset = asset, .lua = l };
    if (raw::lua_cpcall(l, &create_state, &component) != raw::LUA_OK) return false;
    if (!entity.set(b.component, &component))
    {
        release_state(&component);
        return fail(l, "behavior component allocation failed");
    }

    forget_entity(b.rt, entity);
    b.items[b.count++] = { .key = { entity.id, ++b.version }, .asset = asset };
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
    if (poll && !b.reload_failed) cache_poll(allocator, b.cache);
    if (b.reload_failed)
    {
        b.reload_failed = false;
        return false;
    }
    for (usz i = 0; i < b.count; i++)
    {
        ScriptAsset* asset = b.items[i].asset;
        if (asset.dirty && !cache_reload(allocator, b.cache, "lua", asset.path))
        {
            b.reload_failed = false;
            if (asset.dirty) return false;
        }
    }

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
    if (!b) return true;
    if (b.shutting_down || b.callback_depth || cache_busy(b.cache)) return false;
    b.shutting_down = true;
    while (b.count)
    {
        Entity entity = { b.world, b.items[b.count - 1].key.id };
        if (entity.alive()) detach_behavior(b, entity);
        usz index = find_entry(b, entity.id);
        if (index < b.count) remove_entry(b, index);
        forget_entity(b.rt, entity);
    }
    if (!cache_unregister(allocator, b.cache, "lua"))
    {
        b.shutting_down = false;
        return false;
    }
    set_entity_attach(b.rt, null, null);
    set_entity_destroy(b.rt, null, null);
    b.world.unobserve_destroy(&on_native_destroy, b);
    core::free(allocator, b.items);
    core::free(allocator, b);
    return true;
}

fn int create_state(State* l) @local
{
    Behavior* component = raw::lua_touserdata(l, 1);
    raw::lua_newtable(l);
    component.state_ref = raw::lua_ref(l, -1);
    return 0;
}

fn void release_state(void* value) @local
{
    Behavior* component = value;
    raw::lua_unref(component.lua, component.state_ref);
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
    self.items[index] = self.items[--self.count];
    entity.remove(self.component);
}

fn void call_behavior(Behaviors* self, ScriptAsset* asset, ZString callback, Entity entity) @local
{
    if (asset.disabled) return;
    State* l = self.rt.lua;
    int top  = raw::lua_gettop(l);
    self.callback_depth++;
    bool ok = call_module(self.rt, asset.reference, callback, entity);
    self.callback_depth--;
    if (ok) return;
    report_error(l, asset.path, top, "unknown Lua callback error");
    asset.disabled = true;
}

fn void report_error(State* l, ZString path, int top, ZString fallback) @local
{
    ZString message = raw::lua_gettop(l) > top && raw::lua_type(l, -1) == raw::LUA_TSTRING ? raw::lua_tostring(l, -1) : fallback;
    log_message(LOG_ERROR, "[LUA] %s: %s", path, message);
    raw::lua_settop(l, top);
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

<* Commit a new reference only after successful compilation and initialization. *>
fn bool asset_reload(Allocator* allocator, void* instance, ZString path, void* user) @local
{
    Behaviors* b       = user;
    ScriptAsset* asset = instance;
    if (b.reload_failed)
    {
        asset.dirty = true;
        return false;
    }

    int top      = raw::lua_gettop(b.rt.lua);
    usz length;
    char* source = vfs_read(allocator, b.vfs, path, &length);
    int ref      = raw::LUA_NOREF;
    if (source)
    {
        ref = load_module(allocator, b.rt, source, length, path);
        core::free(allocator, source);
    }
    else
    {
        fail(b.rt.lua, "could not read behavior script");
    }

    if (ref == raw::LUA_NOREF)
    {
        if (asset.reference != raw::LUA_NOREF)
        {
            report_error(b.rt.lua, path, top, "reload failed");
            asset.dirty = false;
            return false;
        }
        asset.dirty = true;
        b.reload_failed = true;
        return false;
    }

    if (asset.reference != raw::LUA_NOREF)
    {
        release_module(allocator, b.rt, asset.reference);
        log_message(LOG_INFO, "Behavior '%s' reloaded successfully", path);
    }
    asset.reference = ref;
    asset.dirty = false;
    asset.disabled = false;
    return true;
}

fn bool asset_load(Allocator* allocator, void* instance, ZString path, void* user) @local
{
    Behaviors* b       = user;
    ScriptAsset* asset = instance;
    asset.reference = raw::LUA_NOREF;
    usz size = (usz)path.len() + 1;
    asset.path = (ZString)core::alloc(allocator, size);
    if (asset.path) libc::memcpy(asset.path, path, size);
    asset.native_path = real_path(allocator, b.vfs, path);
    if (!asset.path || (asset.native_path && !cache_watch(allocator, b.cache, "lua", path, asset.native_path)))
    {
        b.reload_failed = true;
        asset_unload(allocator, instance, user);
        return fail(b.rt.lua, "could not allocate behavior path or watcher");
    }
    if (!asset_reload(allocator, instance, path, user))
    {
        asset_unload(allocator, instance, user);
        return false;
    }
    log_message(LOG_INFO, "Behavior '%s' loaded successfully", path);
    return true;
}

fn void asset_unload(Allocator* allocator, void* instance, void* user) @local
{
    ScriptAsset* asset = instance;
    Behaviors* b       = user;
    release_module(allocator, b.rt, asset.reference);
    core::free(allocator, asset.path);
    core::free(allocator, asset.native_path);
}
