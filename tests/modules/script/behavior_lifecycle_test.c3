module glint::tests::behaviors;
import glint::ecs, glint::modules::script, glint::tests::runtime_fixture, glint::tests::luau_probes;

fn int run(int argc, char** argv) @export("gtest_behaviors_run")
{
    int status;
    foreach (language : Language::values)
    {
        status |= run_cases({
            { "reflected logging", &logging, false },
            { "package entry and canonical asset path", &package_paths, false },
        }, language);
    }
    status |= run_cases({ { "Lua VFS reload", &lua_reload, false } }, LUA);
    status |= run_cases({ { "JavaScript VFS reload", &js_reload, false } }, QUICKJS);
    return status | run_cases({
        { "spawned behavior lifecycle", &spawned, false },
        { "replace behavior", &replacement, false },
        { "reload replacement", &reload_replacement, false },
        { "shutdown uses latest hook", &latest_destroy, false },
        { "defer replacement update", &defer_replacement, false },
        { "retry invalid reload", &retry_reload, false },
        { "reload transitive importers", &transitive, true },
        { "roll back all consumers", &rollback, false },
        { "discard new imports on failure", &discard_imports, false },
        { "resolve from caller", &relative_paths, false },
        { "aliases share cache and reload", &aliases, false },
        { "recover lazy import", &lazy_import, false },
        { "retry require", &retry_require, false },
        { "shutdown blocks attachments", &shutdown, false },
        { "recover one denied allocation", &deny_once, false },
        { "recover persistent denial", &deny_all, false },
        { "single observer", &single_observer, false },
        { "reject foreign entity", &foreign_entity, false },
        { "native entity destruction", &native_destroy, false },
        { "failed replacement after clear", &replace_after_clear, false },
        { "destroy error during clear", &clear_error, false },
        { "share behavior asset", &shared_asset, false },
        { "evaluate shared source once", &shared_source, false },
        { "reload shared source", &shared_reload, false },
        { "reattach after reload", &shared_reattach, false },
        { "module service ownership and update", &module_update, true },
        { "module reload recovery", &module_reload, true },
        { "module allocation diagnostic", &module_diagnostic, true },
        { "module unload removes context", &module_unload, true },
        { "defer behavior destruction", &deferred_destroy, false },
        { "defer module unload", &deferred_unload, true },
        { "disable on setup error", &setup_error, false },
        { "disable on update error", &update_error, false },
        { "reenable after reload", &recover_callback, false },
        { "consume shared destroy error", &destroy_error, false },
    });
}

fn void? logging(Context* c) @local
{
    if (c.rt.language == QUICKJS)
    {
        c.write(0, "glint-log.js", `
            import logger from "@glint/log";
            for (const level of ["trace", "debug", "info", "warn", "error", "fatal"]) {
                if (("log_" + level) in globalThis) throw Error("unexpected global log_" + level);
                if (typeof logger[level] !== "function") throw Error("missing logger." + level);
            }
            logger.debug("100% safe");
            let failed = false;
            try { logger.fatal("test"); } catch (e) { failed = String(e).includes("LOG_FATAL"); }
            if (!failed) throw Error("fatal must raise a script error");
            export default {};
        `)!;
        c.attach("/glint-log.js", "a")!;
        return;
    }
    c.eval(`
        local logger = require("@glint/log")
        for _, level in ipairs({"trace", "debug", "info", "warn", "error", "fatal"}) do
            assert(_G["log_" .. level] == nil)
            assert(type(logger[level]) == "function")
        end
        logger.debug("100% safe")
        local ok, err = pcall(logger.fatal, "test")
        assert(not ok and string.find(err, "LOG_FATAL", 1, true))
    `)!;
}

fn void? parent(Context* c) @local
{
    c.write(0, "glint-behavior-parent-test.lua", `
        return {
            setup = function(parent) parent.count = 1 end,
            update = function(parent)
                parent.count += 1
                if not child then
                    child = ecs.spawn()
                    Behavior.set(child, '/glint-behavior-child-test.lua')
                end
            end,
            destroy = function(parent) parent_destroyed = (parent_destroyed or 0) + 1 end
        }
    `)!;
    c.write(1, "glint-behavior-child-test.lua", `
        return {
            setup = function(child) child.started = true end,
            update = function(child) child:destroy() end,
            destroy = function(child) child_destroyed = (child_destroyed or 0) + 1 end
        }
    `)!;
    c.attach("/glint-behavior-parent-test.lua", "parent")!;
}

fn void? spawned(Context* c) @local
{
    parent(c)!;
    c.eval("assert(parent.count == 1 and parent:valid())")!;
    c.update()!;
    c.eval("assert(parent.count == 2 and child.started and child:valid())")!;
    c.update()!;
    c.eval("assert(parent.count == 3 and not child:valid() and child_destroyed == 1)")!;
}

fn void? replace_parent(Context* c) @local
{
    parent(c)!;
    c.write(2, "glint-behavior-replacement-test.lua", `
        return {
            setup = function(entity) entity.replaced = true end,
            update = function(entity) entity.version = 1 end,
            destroy = function(entity) replacement_destroyed = true end
        }
    `)!;
    c.eval("Behavior.set(parent, '/glint-behavior-replacement-test.lua')")!;
}

fn void? replacement(Context* c) @local
{
    replace_parent(c)!;
    c.eval("assert(parent_destroyed == 1 and parent.replaced)")!;
    c.update()!;
    c.eval("assert(parent.version == 1)")!;
}

fn void? reload_replacement(Context* c) @local
{
    replace_parent(c)!;
    c.replace(2, `
        return {
            setup = function(entity) error('reload must not call setup') end,
            update = function(entity) entity.version = 200 end,
            destroy = function(entity) reload_destroyed = true end
        }
    `)!;
    c.update()!;
    c.eval("assert(parent.version == 200)")!;
}

fn void? latest_destroy(Context* c) @local
{
    replace_parent(c)!;
    c.replace(2, `
        return {
            update = function(entity) entity.version = 200 end,
            destroy = function(entity) reload_destroyed = true end
        }
    `)!;
    c.update()!;
    c.stop(true)!;
    c.eval("assert(reload_destroyed and parent.replaced and parent.version == 200)")!;
}

fn void? mutation(Context* c) @local
{
    c.write(0, "glint-mutate-a.lua", `
        return {update = function(entity)
            if not changed then
                changed = true
                Behavior.set(b, '/glint-mutate-c.lua')
            end
        end}
    `)!;
    c.write(1, "glint-mutate-b.lua",
        "return {update=function(e) old_updated=true end, destroy=function(e) old_destroyed=true end}")!;
    c.write(2, "glint-mutate-c.lua",
        "return {setup=function(e) new_setup=true end, update=function(e) new_updates=(new_updates or 0)+1 end}")!;
    c.attach("/glint-mutate-a.lua", "a")!;
    c.attach("/glint-mutate-b.lua", "b")!;
}

fn void? defer_replacement(Context* c) @local
{
    mutation(c)!;
    c.update()!;
    c.eval("assert(old_destroyed and new_setup and not new_updates)")!;
    c.update()!;
    c.eval("assert(new_updates == 1)")!;
}

fn void? retry_reload(Context* c) @local
{
    mutation(c)!;
    c.update()!;
    c.update()!;
    c.replace(2, "return { update = function( invalid lua syntax")!;
    c.update()!;
    c.eval("assert(new_updates == 2)")!;
    c.replace(2, "return {update=function(e) new_updates=(new_updates or 0)+10 end}")!;
    c.update()!;
    c.eval("assert(new_updates == 12)")!;
}

fn void? shutdown(Context* c) @local
{
    c.write(0, "glint-shutdown-child.lua", "return {}")!;
    c.write(1, "glint-shutdown-parent.lua", `
        return {destroy = function()
            local child = ecs.spawn()
            assert(type(Behavior.set) == 'function')
            local ok = pcall(Behavior.set, child, '/glint-shutdown-child.lua')
            assert(not ok and child:valid() and not Behavior.has(child))
            child:destroy()
            shutdown_blocked = not child:valid()
        end}
    `)!;
    c.attach("/glint-shutdown-parent.lua", "parent")!;
    c.stop(true)!;
    c.eval("assert(shutdown_blocked)")!;
}

fn void? deny_once(Context* c) @local => allocator_recovery(c, false);

fn void? deny_all(Context* c) @local => allocator_recovery(c, true);

fn void? allocator_recovery(Context* c, bool persistent) @local
{
    c.write(0, "glint-behavior-failure.lua", "return {update=function(e) updates=(updates or 0)+1 end}")!;
    c.attach("/glint-behavior-failure.lua", "e")!;
    c.allocations.fail_next = !persistent;
    c.allocations.fail_all = persistent;
    bool updated = script::behavior_update(c.alloc, c.manager);
    c.allocations.fail_next = false;
    c.allocations.fail_all = false;
    if (!updated)
    {
        check(runtime_fixture::diagnostic(c.rt).len > 0, "infrastructure failure leaves a diagnostic")!;
        char[256] buffer;
        script::take_error(c.rt, &buffer, buffer.len);
        c.consumed()!;
    }
    c.eval("before_recovery = updates or 0")!;
    c.update()!;
    c.eval("assert(updates == before_recovery + 1)")!;
}

fn void? single_observer(Context* c) @local
{
    check(script::new_behavior(c.rt, c.world, c.vfs, c.cache) == null, "reject a second observer")!;
}

fn void? foreign_entity(Context* c) @local
{
    c.write(0, "glint-native-destroy.lua", "return {}")!;
    World* other = ecs::new_world(c.alloc);
    check(other != null, "create second world")!;
    defer other.free();
    check(!script::behavior_attach(c.manager, other.spawn(), "/glint-native-destroy.lua"), "reject foreign entity")!;
}

fn void? native(Context* c) @local
{
    c.write(0, "glint-native-destroy.lua", `
        return {
            setup = function(entity) entity.marker = 42 end,
            destroy = function(entity)
                assert(entity:valid() and entity.marker == 42)
                entity:destroy()
                assert(entity:valid() and entity.marker == 42)
                destroyed = (destroyed or 0) + 1
                if fail_destroy then error('expected') end
            end
        }
    `)!;
    c.attach("/glint-native-destroy.lua", "e")!;
}

fn void? native_destroy(Context* c) @local
{
    native(c)!;
    c.eval("e.payload = {}; weak = setmetatable({e.payload}, {__mode = 'v'})")!;
    c.entities[0].destroy();
    check(!c.entities[0].alive(), "native destroy removes entity")!;
    luau_probes::collect(c.rt);
    c.eval(`
        assert(destroyed == 1 and weak[1] == nil and not e:valid())
        assert(not pcall(function() return e.payload end))
        assert(not pcall(function() e.payload = {} end))
    `)!;
    c.update()!;
    c.eval("assert(destroyed == 1)")!;
}

fn void? replace_after_clear(Context* c) @local
{
    native(c)!;
    check(after_clear(c.world), "set, reject replacement and remove")!;
    luau_probes::empty_stack(c.rt)!;
    c.eval("assert(destroyed == 2)")!;
}

fn void? clear_error(Context* c) @local
{
    native(c)!;
    c.eval("fail_destroy = true")!;
    c.world.clear();
    c.consumed()!;
    c.eval("assert(destroyed == 1)")!;
    c.stop()!;
    c.eval("assert(destroyed == 1)")!;
}
