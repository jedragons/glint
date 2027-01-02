module glint::tests::behaviors;
import glint::modules::assets, glint::modules::script, glint::runtime;

fn void? counter(Context* c) @local
{
    c.write(0, "glint-module-behavior.lua", "return {update=function(e) e.count=(e.count or 0)+1 end}")!;
    c.attach("/glint-module-behavior.lua", "module_entity")!;
}

fn void? module_update(Context* c) @private
{
    counter(c)!;
    c.update()!;
    c.eval("assert(module_entity.count == 1)")!;
}

fn void? module_reload(Context* c) @private
{
    module_update(c)!;
    c.replace(0, "return { update=function( invalid lua syntax")!;
    c.update()!;
    c.consumed()!;
    c.replace(0, "return {update=function(e) e.count=e.count+10 end}")!;
    c.update()!;
    c.eval("assert(module_entity.count == 12)")!;
}

fn void? module_diagnostic(Context* c) @private
{
    counter(c)!;
    c.allocations.fail_all = true;
    bool updated = runtime::update(c.alloc, c.modules);
    c.allocations.fail_all = false;
    if (!updated)
    {
        check(runtime::error(c.modules)[0] != 0, "manager retains failure diagnostic")!;
        c.consumed()!;
    }
    c.eval("before_recovery = module_entity.count or 0")!;
    c.update()!;
    check(runtime::error(c.modules)[0] == 0, "successful update clears diagnostic")!;
    c.eval("assert(module_entity.count == before_recovery + 1)")!;
}

fn void? module_unload(Context* c) @private
{
    check(runtime::unload(c.alloc, c.modules), "unload modules")!;
    check(c.service() == null, "remove script service")!;
}

fn void? deferred_destroy(Context* c) @private
{
    c.write(0, "glint-destroy-reentry.lua", "return {update=function(e) e.ran=true end}")!;
    c.attach("/glint-destroy-reentry.lua", "e")!;
    check(assets::register(c.alloc, c.cache, "reentry", 1, &try_destroy, null, null, c), "register callback")!;
    check(assets::load(c.alloc, c.cache, "reentry", "test") != null, "load during destroy attempt")!;
    check(c.destroy_deferred, "defer destroy during callback")!;
    c.update()!;
    c.eval("assert(e.ran)")!;
    c.stop()!;
}

fn bool try_destroy(Allocator* alloc, void* instance, ZString path, void* user) @local
{
    Context* c = user;
    c.destroy_deferred = !script::behavior_destroy(alloc, c.manager);
    return true;
}

fn void? deferred_unload(Context* c) @private
{
    check(assets::register(c.alloc, c.cache, "reentry", 1, &try_unload, null, null, c), "register callback")!;
    check(assets::load(c.alloc, c.cache, "reentry", "test") != null, "run callback")!;
    check(c.unload_deferred && c.partial_deferred && c.free_deferred, "defer full unload, partial unload and free")!;
    script::Service* service = c.service();
    check(service && service.rt == c.rt, "service retains the runtime")!;
    check(script::behavior_update(c.alloc, service.behaviors), "behavior manager still updates")!;
    check(runtime::free_modules(c.alloc, c.modules), "retry frees all modules")!;
    c.modules = null;
    check(c.service() == null, "remove script service")!;
}

fn bool try_unload(Allocator* alloc, void* instance, ZString path, void* user) @local
{
    Context* c = user;
    c.unload_deferred = !runtime::unload(alloc, c.modules);
    c.partial_deferred = !runtime::unload_except(alloc, c.modules, assets::MODULE_NAME);
    c.free_deferred = !runtime::free_modules(alloc, c.modules);
    return true;
}
