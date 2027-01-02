module glint::tests::behaviors;
import glint::ecs, glint::modules::script, glint::tests::luau_probes;

fn void? shared(Context* c) @local
{
    c.write(0, "glint-shared-behavior.lua", `
        loads = (loads or 0) + 1
        local shared_updates = 0
        return {
            setup = function(entity) entity.count = 0 end,
            update = function(entity)
                shared_updates += 1
                entity.count += 1
                entity.shared = shared_updates
            end
        }
    `)!;
    c.attach("/glint-shared-behavior.lua", "a")!;
    c.attach("/glint-shared-behavior.lua", "b")!;
}

fn void? shared_asset(Context* c) @private
{
    shared(c)!;
    Component type = c.world.find_component("glint.script.Behavior");
    check(c.world.component_count(type) == 2, "component registered")!;
    Behavior* first = c.entities[0].get(type);
    Behavior* second = c.entities[1].get(type);
    check(first && second && first.asset == second.asset, "both components refer to the same asset")!;
    ZString path = script::asset_path(first.asset);
    check(path && path.str_view() == "/glint-shared-behavior.lua", "asset path is the attached source")!;
    c.eval("a.only = {}; assert(b.only == nil)")!;
}

fn void? shared_source(Context* c) @private
{
    shared(c)!;
    c.update()!;
    c.eval(`
        assert(loads == 1 and a.count == 1 and b.count == 1)
        assert(math.min(a.shared, b.shared) == 1)
        assert(math.max(a.shared, b.shared) == 2)
    `)!;
}

fn void? shared_reload(Context* c) @private
{
    shared(c)!;
    c.eval("saved = {}; a.payload = saved")!;
    c.update()!;
    c.replace(0, "loads=loads+1; return {update=function(e) e.count=e.count+10 end}")!;
    c.update()!;
    c.eval(`
        assert(loads == 2 and rawequal(a.payload, saved))
        assert(a.count == 11 and b.count == 11)
    `)!;
}

fn void? shared_reattach(Context* c) @private
{
    shared(c)!;
    c.update()!;
    luau_probes::enable_coroutines(c.rt)!;
    c.eval(`
        a.payload = {}; weak = setmetatable({a.payload}, {__mode = 'v'})
        local reader = coroutine.create(function() assert(a.count == 1) end)
        assert(coroutine.resume(reader))
    `)!;
    c.replace(0, "return {update = function(entity) entity.count = (entity.count or 0) + 10 end}")!;
    c.update()!;
    check(script::behavior_attach(c.manager, c.entities[0], "/glint-shared-behavior.lua"), "replace behavior")!;
    luau_probes::collect(c.rt);
    c.eval(`
        assert(weak[1] ~= nil and rawequal(a.payload, weak[1]))
        assert(a.count == 11 and a.shared ~= b.shared and b.count == 11)
    `)!;
}

fn void? callback_errors(Context* c) @local
{
    c.write(0, "glint-callback-errors.lua", `
        return {
            setup = function(entity)
                setups = (setups or 0) + 1
                error('setup failed')
            end,
            update = function(entity) error('must not update') end
        }
    `)!;
    c.write(1, "glint-callback-other.lua", "return {update=function(e) other=(other or 0)+1 end}")!;
    c.attach("/glint-callback-errors.lua", "callback_a")!;
    c.attach("/glint-callback-errors.lua", "callback_b")!;
    c.attach("/glint-callback-other.lua", "callback_other")!;
}

fn void? setup_error(Context* c) @private
{
    callback_errors(c)!;
    c.consumed()!;
    c.update()!;
    c.eval("assert(setups == 1 and other == 1)")!;
}

fn void? update_error(Context* c) @private
{
    callback_errors(c)!;
    c.replace(0, `
        return {
            update = function(entity)
                attempts = (attempts or 0) + 1
                error('update failed')
            end,
            destroy = function(entity) destroys = (destroys or 0) + 1 end
        }
    `)!;
    c.update()!;
    c.update()!;
    c.eval("assert(attempts == 1 and other == 2)")!;
}

fn void? recover_callback(Context* c) @private
{
    callback_errors(c)!;
    c.update()!;
    c.replace(0, `
        return {update = function(entity)
            attempts = (attempts or 0) + 1
            error('update failed')
        end}
    `)!;
    c.update()!;
    c.update()!;
    c.replace(0, "return { update = function( invalid syntax")!;
    c.update()!;
    c.replace(0, "return {update=function(e) recovered=(recovered or 0)+1 end}")!;
    c.update()!;
    c.eval("assert(attempts == 1 and recovered == 2 and other == 5)")!;
}

fn void? destroy_error(Context* c) @private
{
    callback_errors(c)!;
    c.replace(0, `
        return {destroy = function(entity)
            destroys = (destroys or 0) + 1
            error('destroy failed')
        end}
    `)!;
    c.update()!;
    c.eval(`
        callback_a:destroy()
        callback_b:destroy()
        assert(destroys == 1)
        assert(not callback_a:valid() and not callback_b:valid())
    `)!;
    c.consumed()!;
}
