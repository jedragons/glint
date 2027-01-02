module glint::modules::script;
import glint::core, glint::modules::assets, glint::platform::log, glint::vfs, glint::modules::script::bridge;

const ZString SCRIPT_ASSET = "glint.script";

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
    ScriptRef reference;
    bool callable;
    Dependency* imports;
}

struct Dependency @local
{
    ScriptAsset* asset;
    Dependency* next;
}

fn bool register_scripts(Behaviors* b) @private
{
    return assets::register(b.allocator, b.cache, SCRIPT_ASSET, ScriptAsset::size,
        &watch_script, &mark_changed, &unload_script, b);
}

<* Behavior attachments and require share one evaluation per virtual path. *>
fn ScriptAsset* load_behavior(Behaviors* b, ZString path) @private
{
    ScriptAsset* asset = find_script(b, path);
    if (!asset)
    {
        fail(b.rt, "could not load behavior script or register its watcher");
        return null;
    }
    if (!evaluate(b, asset, &asset.live, true)) return null;
    return asset;
}

<* Import a VFS module in the caller's runtime. The cache owns the returned reference. *>
fn int import_script(void* loader, String from, String name) @private
{
    Runtime* rt = loader;
    Behaviors* b = rt.behaviors;
    if (!b)
    {
        rt.host.fail("cannot resolve module '%s': file imports require an active script service", name);
        return 0;
    }
    ScriptAsset* asset = resolve_script(b, from, name);
    if (!asset)
    {
        rt.host.fail("cannot resolve module '%s' from '%s'", name, from);
        return 0;
    }
    if (asset.loading)
    {
        rt.host.fail("cyclic require of '%s'", asset.path);
        return 0;
    }

    // Record the edge before evaluation so an edit can revive a disabled callback.
    if (b.importer && !add_dependency(b, b.importer, asset))
    {
        rt.host.fail("could not track module dependency");
        return 0;
    }
    // Late imports may never be reached while re-evaluating the top-level code.
    if (!b.importer || !b.importer.loading) asset.dynamic = true;

    Exports* exports = current_exports(b, asset);
    if (!evaluate(b, asset, exports, false))
    {
        rt.host.fail("%s", script::error(rt));
        return 0;
    }
    return (int)exports.reference;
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

    // The asset list stays stable even if a script destroys an entity during initialization.
    for (ScriptAsset* asset = b.scripts; asset; asset = asset.next)
    {
        if (!asset.dirty || !asset.live.reference) continue;
        if (!asset.attachments && !asset.dynamic) continue;
        if (!evaluate(b, asset, &asset.staged, asset.attachments != 0))
        {
            report_error(b.rt, asset.path, "module reload failed");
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
    if (asset.loading) return fail(b.rt, "cyclic behavior load");
    if (exports.reference)
    {
        return !behavior || exports.callable || fail(b.rt, "cached module cannot be used as a behavior");
    }

    usz length;
    char* source = vfs::read(b.allocator, b.vfs, asset.path, &length);
    if (!source) return fail(b.rt, "could not read script");
    defer core::free(b.allocator, source);
    if (length > (usz)sz::max) return fail(b.rt, "script source is too large");

    // Failed first loads keep their dependency edges until the next attempt.
    release_exports(b, exports);
    ScriptAsset* parent = b.importer;
    b.importer = asset;
    asset.loading = true;
    defer b.importer = parent;
    defer asset.loading = false;
    exports.reference = b.rt.backend.load(b.rt, (String)source[:(sz)length], asset.path, behavior, &exports.callable);
    return exports.reference != 0;
}

fn void release_exports(Behaviors* b, Exports* exports) @local
{
    release_module(b.allocator, b.rt, exports.reference);
    while (exports.imports)
    {
        Dependency* dep = exports.imports;
        exports.imports = dep.next;
        core::free(b.allocator, dep);
    }
    *exports = {};
}

<* Expand aliases before normalization so all spellings share one cache entry and watcher. *>
fn ScriptAsset* resolve_script(Behaviors* b, String from, String name) @local
{
    ModulePaths paths = b.rt.backend.paths;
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
        if (paths.package_siblings && matches_suffix(from, paths.packages)) base = dirname(base);
    }
    if (!name.len || name.ends_with("/") || name.contains_char('\\') || name.contains_char(':')) return null;

    sz longest = 0;
    foreach (suffix : paths.files)
    {
        if (suffix.len > longest) longest = suffix.len;
    }
    foreach (suffix : paths.packages)
    {
        if (suffix.len > longest) longest = suffix.len;
    }
    // Include a separating slash and the trailing NUL.
    if (name.len > sz::max - longest - 2 - base.len) return null;
    usz capacity = (usz)(base.len + name.len + longest + 2);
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

    if (matches_suffix((String)path[:length], paths.files))
    {
        path[length] = 0;
        return find_script(b, (ZString)buffer);
    }
    if (ScriptAsset* file = try_suffixes(b, path, length, paths.files)) return file;
    return try_suffixes(b, path, length, paths.packages);
}

fn bool matches_suffix(String path, String[] suffixes) @local
{
    foreach (suffix : suffixes)
    {
        if (path.ends_with(suffix)) return true;
    }
    return false;
}

fn ScriptAsset* try_suffixes(Behaviors* b, char[] path, sz length, String[] suffixes) @local
{
    foreach (suffix : suffixes)
    {
        path[length:suffix.len] = suffix[..];
        path[length + suffix.len] = 0;
        ScriptAsset* asset = find_script(b, (ZString)path.ptr);
        if (asset) return asset;
    }
    return null;
}

fn String dirname(String path) @local => path[:path.rindex_of_char('/') ?? 0];

fn ScriptAsset* find_script(Behaviors* b, ZString path) @local
{
    ScriptAsset* asset = assets::get(b.cache, SCRIPT_ASSET, path);
    if (asset) return asset;
    // A missing file has no native path to watch. Wait for a successful lookup.
    if (!vfs::exists(b.allocator, b.vfs, path)) return null;
    return assets::load(b.allocator, b.cache, SCRIPT_ASSET, path);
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
        if (!assets::watch(allocator, b.cache, SCRIPT_ASSET, path, native)) return false;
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
