module glint::modules::script;
import glint::core, glint::modules::assets, glint::platform::log, glint::vfs, luau, luau::raw;

struct ScriptAsset
{
    ZString path;
    ScriptAsset* next;
    Exports live;
    Exports staged;
    usz attachments;
    bool loading;
    bool dirty;
    bool disabled;
    bool dynamic;
}

<* The dependency list belongs to the code that captured these imports. *>
struct Exports @private
{
    RegistryKey reference;
    bool table;
    Dependency* imports;
}

struct Dependency @local
{
    ScriptAsset* asset;
    Dependency* next;
}

fn bool register_scripts(Behaviors* b) @private
{
    return assets::register(b.allocator, b.cache, "lua", ScriptAsset::size, &watch_script, &mark_changed, &unload_script, b);
}

<* Behavior attachments and require share one evaluation per virtual path. *>
fn ScriptAsset* load_behavior(Behaviors* b, ZString path) @private
{
    ScriptAsset* asset = find_script(b, path);
    if (!asset)
    {
        fail(b.rt.lua, "could not load behavior script or register its watcher");
        return null;
    }
    if (!evaluate(b, asset, &asset.live, true)) return null;
    return asset;
}

<* Resolve from the calling Luau function, even when require runs long after initialization. *>
fn int require_module(Lua* lua) @private
{
    Runtime* rt = lua.capture();
    Behaviors* b = rt.behaviors;
    String name = check_name(lua, 1).str_view();
    if (require_singleton(lua, b ? b.world : rt.host.world, name) || require_type(rt, lua, name))
    {
        return 1;
    }
    if (!b)
    {
        lua.raisef("cannot resolve module '%s': file imports require an active script service", name.ptr);
    }
    if (b.backend.js || b.backend.native) lua.raise("require needs a Luau behavior runtime");
    String from = caller_path(lua);
    ScriptAsset* asset = resolve_script(b, from, name);
    if (!asset) lua.raisef("cannot resolve module '%s' from '%s'", name.ptr, from.ptr);
    if (asset.loading) lua.raisef("cyclic require of '%s'", asset.path);

    // Record the edge before evaluation so an edit can revive a disabled callback.
    if (b.importer && !add_dependency(b, b.importer, asset))
    {
        lua.raise("could not track module dependency");
    }
    // Late imports may never be reached while re-evaluating the top-level code.
    if (!b.importer || !b.importer.loading) asset.dynamic = true;

    Exports* exports = current_exports(b, asset);
    if (!evaluate(b, asset, exports, false)) lua.rethrow();
    lua.registry_value(exports.reference);
    return 1;
}

<*
 Stage changes once per frame, after all file notifications. Start at attached
 behaviors so deleted imports can disappear without evaluating their old files.
 Never replace a live reference until every affected root has initialized.
*>
fn void reload_scripts(Behaviors* b) @private
{
    b.changed = false;
    b.reloading = true;
    defer b.reloading = false;
    mark_importers(b);

    Lua* lua = b.rt.lua;
    int top = lua.top();
    // The asset list stays stable even if a script destroys an entity during initialization.
    for (ScriptAsset* asset = b.scripts; asset; asset = asset.next)
    {
        if (!asset.dirty || !asset.live.reference) continue;
        if (!asset.attachments && !asset.dynamic) continue;
        if (!evaluate(b, asset, &asset.staged, asset.attachments != 0))
        {
            report_error(lua, asset.path, top, "module reload failed");
            finish_reload(b, false);
            return;
        }
    }
    finish_reload(b, true);
}

fn void mark_importers(Behaviors* b) @local
{
    bool changed;
    do
    {
        changed = false;
        for (ScriptAsset* asset = b.scripts; asset; asset = asset.next)
        {
            if (asset.dirty) continue;
            for (Dependency* dep = asset.live.imports; dep; dep = dep.next)
            {
                if (!dep.asset.dirty) continue;
                asset.dirty = true;
                changed = true;
                break;
            }
        }
    } while (changed);
}

fn void finish_reload(Behaviors* b, bool commit) @local
{
    for (ScriptAsset* asset = b.scripts; asset; asset = asset.next)
    {
        if (!commit)
        {
            // Retry the whole failed set on the next edit, never every frame.
            release_exports(b, &asset.staged);
            continue;
        }
        if (!asset.dirty && !asset.staged.reference && !asset.staged.imports) continue;
        release_exports(b, &asset.live);
        asset.live = asset.staged;
        asset.staged = {};
        asset.dirty = false;
        asset.disabled = false;
        if (asset.live.reference) log::log(log::Level.INFO, "Reloaded '%s'", asset.path);
    }
}

fn Exports* current_exports(Behaviors* b, ScriptAsset* asset) @local
{
    // Newly discovered dependencies must roll back with their importer too.
    if (b.reloading && (asset.dirty || !asset.live.reference)) return &asset.staged;
    return &asset.live;
}

fn bool add_dependency(Behaviors* b, ScriptAsset* parent, ScriptAsset* asset) @local
{
    Exports* exports = current_exports(b, parent);
    for (Dependency* dep = exports.imports; dep; dep = dep.next)
    {
        if (dep.asset == asset) return true;
    }
    Dependency* dep = core::alloc(b.allocator, Dependency::size);
    if (!dep) return false;
    *dep = { asset, exports.imports };
    exports.imports = dep;
    return true;
}

<* Execute under VM protection so a thrown error cannot strand native memory or a loading flag. *>
fn bool evaluate(Behaviors* b, ScriptAsset* asset, Exports* exports, bool behavior) @local
{
    Lua* lua = b.rt.lua;
    if (asset.loading) return fail(lua, "cyclic behavior load");
    if (exports.reference)
    {
        return !behavior || exports.table || fail(lua, "behavior script must return a table");
    }

    usz length;
    char* source = vfs::read(b.allocator, b.vfs, asset.path, &length);
    if (!source) return fail(lua, "could not read script");
    defer core::free(b.allocator, source);
    if (length > (usz)sz::max) return fail(lua, "script source is too large");

    // Failed first loads keep their dependency edges until the next attempt.
    release_exports(b, exports);
    ScriptAsset* parent = b.importer;
    b.importer = asset;
    asset.loading = true;
    defer b.importer = parent;
    defer asset.loading = false;
    if (b.backend.js || b.backend.native)
    {
        return b.backend.load(lua, (String)source[:(sz)length], asset.path, exports);
    }
    if (catch lua.exec((String)source[:(sz)length], asset.path, &save_exports, exports)) return false;
    if (behavior && !exports.table)
    {
        release_exports(b, exports);
        return fail(lua, "behavior script must return a table");
    }
    return true;
}

fn void save_exports(Lua* lua, void* context) @local
{
    if (lua.is_nil(-1)) lua.raise("required module must return a non-nil value");
    Exports* exports = context;
    exports.table = lua.is_table(-1);
    exports.reference = lua.create_registry_value();
}

fn void release_exports(Behaviors* b, Exports* exports) @local
{
    if (exports.reference) b.backend.release(b.rt.lua, exports.reference);
    while (exports.imports)
    {
        Dependency* dep = exports.imports;
        exports.imports = dep.next;
        core::free(b.allocator, dep);
    }
    *exports = {};
}

fn String caller_path(Lua* lua) @local
{
    raw::Debug info;
    for (int level = 1; raw::lua_getinfo(lua, level, "s", &info); level++)
    {
        if (!info.source) continue;
        String path = info.source.str_view().strip_prefix("@");
        if (path.starts_with("/")) return path;
    }
    return "/";
}

<* Expand aliases before normalization so all spellings share one cache entry and watcher. *>
fn ScriptAsset* resolve_script(Behaviors* b, String from, String name) @local
{
    String base = dirname(from);
    sz root = 0;
    if (name.starts_with("@"))
    {
        sz slash = name.index_of_char('/') ?? 0;
        if (!slash || name.ends_with("/.") || name.ends_with("/..")) return null;
        String prefix = name[:slash];
        name = name[slash + 1..];
        if (prefix.compare_to_ignore_case("@game") == 0)
        {
            base = "";
        }
        else if (prefix.compare_to_ignore_case("@glint") == 0)
        {
            base = "/glint";
            root = base.len;
        }
        else if (prefix.compare_to_ignore_case("@self") != 0)
        {
            return null;
        }
    }
    else
    {
        if (!name.starts_with("./") && !name.starts_with("../")) return null;
        // In init.luau, ./ addresses package siblings and @self/ addresses children.
        if (from.ends_with("/init.luau") || from.ends_with("/init.lua")) base = dirname(base);
    }
    if (!name.len || name.ends_with("/") || name.contains_char('\\') || name.contains_char(':')) return null;

    usz capacity = (usz)base.len + (usz)name.len + 12;
    if (capacity > (usz)sz::max) return null;
    char* buffer = core::alloc(b.allocator, capacity);
    if (!buffer) return null;
    defer core::free(b.allocator, buffer);
    char[] path = buffer[:(sz)capacity];
    path[:base.len] = base[..];
    sz length = base.len;
    while (name.len)
    {
        sz end = name.index_of_char('/') ?? name.len;
        String part = name[:end];
        name = end == name.len ? "" : name[end + 1..];
        if (part == ".") continue;
        if (!part.len) return null;
        if (part == "..")
        {
            if (length <= root) return null;
            length = dirname((String)path[:length]).len;
            continue;
        }
        path[length++] = '/';
        path[length:part.len] = part[..];
        length += part.len;
    }

    String target = (String)path[:length];
    bool explicit = target.ends_with(".luau") || target.ends_with(".lua");
    String[] suffixes = { ".luau", ".lua", "/init.luau", "/init.lua" };
    if (explicit) suffixes = { "" };
    foreach (suffix : suffixes)
    {
        path[length:suffix.len] = suffix[..];
        path[length + suffix.len] = 0;
        ScriptAsset* asset = find_script(b, (ZString)buffer);
        if (asset) return asset;
    }
    return null;
}

fn String dirname(String path) @local => path[:path.rindex_of_char('/') ?? 0];

fn ScriptAsset* find_script(Behaviors* b, ZString path) @local
{
    ScriptAsset* asset = assets::get(b.cache, "lua", path);
    if (asset) return asset;
    // A missing file has no native path to watch. Wait for a successful lookup.
    if (!vfs::exists(b.allocator, b.vfs, path)) return null;
    return assets::load(b.allocator, b.cache, "lua", path);
}

<* Cache entries own the path and outlive all import edges, including failed evaluations. *>
fn bool watch_script(Allocator* allocator, void* instance, ZString path, void* user) @local
{
    Behaviors* b = user;
    ScriptAsset* asset = instance;
    ZString native = (ZString)vfs::real_path(allocator, b.vfs, path);
    if (native)
    {
        defer core::free(allocator, native);
        if (!assets::watch(allocator, b.cache, "lua", path, native)) return false;
    }
    asset.path = path;
    asset.next = b.scripts;
    b.scripts = asset;
    return true;
}

fn bool mark_changed(Allocator* allocator, void* instance, ZString path, void* user) @local
{
    Behaviors* b = user;
    ScriptAsset* asset = instance;
    asset.dirty = true;
    b.changed = true;
    return true;
}

fn void unload_script(Allocator* allocator, void* instance, void* user) @local
{
    Behaviors* b = user;
    ScriptAsset* asset = instance;
    // Unregistration and failed cache insertion both unwind in reverse order.
    b.scripts = asset.next;
    release_exports(b, &asset.live);
    release_exports(b, &asset.staged);
}
