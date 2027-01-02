module glint::tests::behaviors;
import glint::ecs, glint::runtime, glint::vfs;
import glint::modules::assets, glint::modules::names, glint::modules::script, glint::modules::vfs;
import glint::tests::allocator, glint::tests::runtime_fixture, glint::tests::luau_probes;
import std::io, std::io::file;

struct Context @private
{
    Allocations allocations;
    Allocator* alloc;
    World* world;
    Runtime* rt;
    Vfs* vfs;
    Cache* cache;
    Behaviors* manager;
    Modules* modules;
    Entity[3] entities;
    usz count;
    String[3] files;
    bool destroy_deferred;
    bool unload_deferred;
    bool partial_deferred;
    bool free_deferred;
}

alias Test = fn void?(Context* context);

struct Case @private
{
    String name;
    Test test;
    bool managed;
}

fn int run_cases(Case[] cases, Language language = LUAU) @private
{
    int status;
    foreach (entry : cases)
    {
        Context context;
        context.alloc = allocator::new_test_allocator(&context.allocations);
        bool passed = @ok(context.init(entry.managed, language)) && @ok(entry.test(&context));
        context.free(entry.managed);
        if (allocator::free_test_allocator(context.alloc) != 0 || !passed)
        {
            io::eprintfn("Behavior test failed: %s", entry.name);
            status = 1;
        }
    }
    return status;
}

fn void? check(bool ok, String message) @private => runtime_fixture::check(ok, message);

fn void? Context.init(&self, bool managed, Language language)
{
    self.world = ecs::new_world(self.alloc);
    check(self.world != null, "create world")!;
    if (managed)
    {
        self.modules = runtime::new_modules(self.world);
        check(self.modules != null, "create module manager")!;
        check(runtime::import_module(self.alloc, self.modules, script::script_module()), "import script")!;
        check(runtime::load(self.alloc, self.modules), "load script services")!;
        glint::modules::vfs::Service* fs = self.world.get_context(self.world.find_context("gvfsmod_Service"));
        assets::Service* cache = self.world.get_context(self.world.find_context("gasset_Service"));
        script::Service* service = self.service();
        check(fs && cache && service, "publish VFS, assets and script services")!;
        check(service.module_owned && !cache.host_polls, "module owns script and asset polling")!;
        self.vfs = fs.vfs;
        self.cache = cache.cache;
        self.rt = service.rt;
        self.manager = service.behaviors;
    }
    else
    {
        self.rt = script::new_runtime(self.alloc, language);
        check(self.rt != null, "create runtime")!;
        self.vfs = glint::vfs::create(self.alloc);
        check(self.vfs != null, "create VFS")!;
        self.cache = assets::create(self.alloc);
        check(self.cache != null, "create asset cache")!;
        check(script::bind_world(self.rt, self.world), "bind world")!;
        self.manager = script::new_behavior(self.rt, self.world, self.vfs, self.cache);
        check(self.manager != null, "create behavior manager")!;
        check(script::install_modules(self.rt, null, { script::script_module() }), "install script bindings")!;
    }
    self.mount("/")!;
}

fn script::Service* Context.service(&self) => self.world.get_context(self.world.find_context("gscript_Service"));

fn void? Context.mount(&self, ZString point)
{
    check(glint::vfs::mount(self.alloc, self.vfs, point, "."), "mount fixture directory")!;
}

fn void Context.free(&self, bool managed)
{
    self.allocations.fail_all = false;
    self.allocations.fail_next = false;
    if (managed)
    {
        if (self.modules) runtime::free_modules(self.alloc, self.modules);
    }
    else
    {
        if (self.manager) script::behavior_destroy(self.alloc, self.manager);
        if (self.cache) assets::destroy(self.alloc, self.cache);
        if (self.rt) script::destroy_runtime(self.alloc, self.rt);
        if (self.vfs) glint::vfs::destroy(self.alloc, self.vfs);
    }
    if (self.world) self.world.free();
    foreach (path : self.files)
    {
        if (path.len) file::delete(path);
    }
}

fn void? Context.write(&self, usz slot, String path, String source)
{
    self.files[slot] = path;
    self.replace(slot, source)!;
}

fn void? Context.replace(&self, usz slot, String source)
{
    check(@ok(file::save(self.files[slot], (char[])source)), self.files[slot])!;
}

fn void? Context.attach(&self, ZString path, ZString name)
{
    Entity entity = self.world.spawn();
    self.entities[self.count++] = entity;
    check(entity.alive(), "spawn entity")!;
    check(script::behavior_attach(self.manager, entity, path), path.str_view())!;
    check(names::set(entity, name), "name behavior entity")!;
    char[128] buffer;
    String format = self.rt.language == QUICKJS ? "globalThis.%s = Entity.find('%s')" : "%s = Entity.find('%s')";
    self.eval((String)io::bprintf(&buffer, format, name, name)!)!;
}

fn void? Context.eval(&self, String source)
{
    runtime_fixture::execute(self.alloc, self.rt, source, "behavior test")!;
}

fn void? Context.update(&self)
{
    bool ok = self.modules ? runtime::update(self.alloc, self.modules)
                           : script::behavior_update(self.alloc, self.manager);
    if (!ok)
    {
        String message = self.modules ? runtime::error(self.modules).str_view() : runtime_fixture::diagnostic(self.rt);
        check(false, message)!;
    }
}

fn void? Context.consumed(&self)
{
    check(runtime_fixture::diagnostic(self.rt) == "", "consume runtime error")!;
    if (self.rt.language == LUAU) luau_probes::empty_stack(self.rt)!;
}

fn void? Context.stop(&self, bool release_cache = false)
{
    check(script::behavior_destroy(self.alloc, self.manager), "destroy manager")!;
    self.manager = null;
    if (release_cache)
    {
        assets::destroy(self.alloc, self.cache);
        self.cache = null;
    }
}
