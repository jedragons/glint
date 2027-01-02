module glint::tests::behaviors;
import glint::modules::assets, glint::modules::script;
import std::io::file;

fn void? package_paths(Context* c) @private
{
    c.mount("/pkg")!;
    if (c.rt.language == QUICKJS)
    {
        c.write(0, "index.mjs", "export { n } from './glint-leaf';")!;
        c.write(1, "glint-leaf.js", "export const n = 42;")!;
        c.write(2, "glint-entry.js", `
            import { n } from './pkg';
            if (n !== 42) throw Error("missing package");
            export default {};
        `)!;
        c.attach("/glint-entry.js", "a")!;
        check(assets::contains(c.cache, script::SCRIPT_ASSET, "/pkg/glint-leaf.js"), "index imports inside package")!;
        return;
    }
    c.write(0, "init.lua", "return require('./glint-leaf')")!;
    c.write(1, "glint-leaf.lua", "return 42")!;
    c.eval("assert(require('@game/pkg') == 42)")!;
    check(assets::contains(c.cache, script::SCRIPT_ASSET, "/glint-leaf.lua"), "init imports package sibling")!;
}

fn void? lua_reload(Context* c) @private
{
    c.write(0, "glint-step.lua", "return 1")!;
    c.write(1, "glint-consumer.lua", `
        local n = require('@game/glint-step')
        return { update = function(e) e.count = (e.count or 0) + n end }
    `)!;
    c.attach("/glint-consumer.lua", "a")!;
    c.update()!;
    c.eval("assert(a.count == 1)")!;
    c.replace(0, "return require('./glint-consumer')")!;
    c.update()!;
    c.consumed()!;
    c.eval("assert(a.count == 2)")!;
    c.replace(0, "return 10")!;
    c.update()!;
    c.eval("assert(a.count == 12)")!;
}

fn void? js_reload(Context* c) @private
{
    c.write(0, "glint-step.mjs", "export const n = 1;")!;
    c.write(1, "glint-consumer.js", `
        import { n } from "./glint-step";
        export default { update(e) { e.count = (e.count || 0) + n; } };
    `)!;
    c.attach("/glint-consumer.js", "a")!;
    c.update()!;
    c.eval("if (a.count !== 1) throw Error('initial import')")!;
    c.replace(0, "import './glint-consumer.js'; export const n = 42;")!;
    c.update()!;
    c.consumed()!;
    c.eval("if (a.count !== 2) throw Error('rollback')")!;
    c.replace(0, "export const n = 10;")!;
    c.update()!;
    c.eval("if (a.count !== 12) throw Error('reloaded dependency')")!;
}

fn void? transitive(Context* c) @private
{
    c.write(0, "glint-step.luau", "loads = (loads or 0) + 1; return { step = 1 }")!;
    c.write(1, "glint-counter.lua", `
        local step = require('./glint-step').step
        return function(e) e.count += step end
    `)!;
    c.write(2, "glint-consumer.luau", `
        local tick = require('./glint-counter')
        assert(tick == require('./sub/../glint-counter.lua'))
        return {setup = function(e) e.count = 0 end, update = tick}
    `)!;
    c.attach("/glint-consumer.luau", "a")!;
    c.attach("/glint-consumer.luau", "b")!;
    c.update()!;
    c.eval("assert(loads == 1 and a.count == 1 and b.count == 1)")!;

    c.replace(0, "return {")!;
    c.update()!;
    c.consumed()!;
    c.replace(0, "loads += 1; return { step = 10 }")!;
    c.update()!;
    c.eval("assert(loads == 2 and a.count == 12 and b.count == 12)")!;

    c.replace(1, "return function(e) e.count += 100 end")!;
    file::delete(c.files[0])!;
    c.update()!;
    c.replace(0, "error('unused')")!;
    c.update()!;
    c.eval("assert(a.count == 212 and b.count == 212)")!;
}

fn void? rollback(Context* c) @private
{
    c.write(0, "glint-common.luau", "return 1")!;
    c.write(1, "glint-first.luau",
        "local n = require('./glint-common'); return { update = function(e) e.n = n end }")!;
    c.write(2, "glint-second.luau",
        "local n = require('./glint-common'); assert(n == 1); return { update = function(e) e.n = n end }")!;
    c.attach("/glint-first.luau", "a")!;
    c.attach("/glint-second.luau", "b")!;
    c.replace(0, "return 20")!;
    c.update()!;
    c.eval("assert(a.n == 1 and b.n == 1 and require('./glint-common') == 1)")!;
    c.replace(2, "local n = require('./glint-common'); return { update = function(e) e.n = n + 1 end }")!;
    c.update()!;
    c.eval("assert(a.n == 20 and b.n == 21 and require('./glint-common') == 20)")!;
}

fn void? discard_imports(Context* c) @private
{
    c.write(0, "glint-switch.luau", "return { update = function(e) e.value = 1 end }")!;
    c.attach("/glint-switch.luau", "a")!;
    c.write(1, "glint-new.luau", "attempts = (attempts or 0) + 1; return attempts")!;
    c.replace(0, "local n = require('./glint-new'); error('reject')")!;
    c.update()!;
    c.update()!;
    c.eval("assert(a.value == 1 and attempts == 1)")!;
    c.replace(0, "local n = require('./glint-new'); return { update = function(e) e.value = n end }")!;
    c.update()!;
    c.eval("assert(a.value == 2 and attempts == 2 and require('./glint-new') == 2)")!;
}

fn void? relative_paths(Context* c) @private
{
    c.mount("/pkg")!;
    c.write(0, "init.luau", `
        local sibling = require('./glint-flag')
        assert(sibling == false or sibling == 42)
        return function() return require('@self/glint-flag') end
    `)!;
    c.write(1, "glint-flag.luau", "flags = (flags or 0) + 1; return false")!;
    c.write(2, "glint-late.luau",
        "local read = require('../pkg'); return { update = function(e) e.value = read() end }")!;
    c.attach("/pkg/glint-late.luau", "a")!;
    c.update()!;
    c.eval("assert(a.value == false and require('./glint-flag') == false and flags == 2)")!;
    c.replace(1, "return 42")!;
    c.update()!;
    c.eval("assert(a.value == 42)")!;
}

fn void? aliases(Context* c) @private
{
    c.mount("/actors")!;
    c.mount("/glint")!;
    c.write(0, "glint-settings.luau", "return { step = 2 }")!;
    c.write(1, "glint-helper.luau",
        "local settings = require('@game/glint-settings'); return { step = settings.step * 3 }")!;
    c.write(2, "glint-actor.luau", `
        local helper = require('@glint/glint-helper')
        assert(helper == require('../glint/glint-helper'))
        assert(helper == require('@GAME/glint/glint-helper.luau'))
        assert(require('@game/glint-settings') == require('../glint-settings'))
        return { update = function(e) e.step = helper.step end }
    `)!;
    c.attach("/actors/glint-actor.luau", "a")!;
    c.update()!;
    c.eval("assert(a.step == 6)")!;
    c.replace(0, "return { step = 11 }")!;
    c.update()!;
    c.eval("assert(a.step == 33)")!;
    c.eval(`
        for _, name in {'@game', '@glint/', '@games/glint-settings', '@game/../glint-settings',
            '@glint/../glint-settings', '@glint/sub/../../glint-settings'} do
            assert(not pcall(require, name), name)
        end
    `)!;
}

fn void? lazy_import(Context* c) @private
{
    c.write(0, "glint-lazy-leaf.luau", "return {")!;
    c.write(1, "glint-lazy.luau", "return require('./glint-lazy-leaf')")!;
    c.write(2, "glint-lazy-user.luau",
        "return { update = function(e) e.value = require('./glint-lazy') end }")!;
    c.attach("/glint-lazy-user.luau", "a")!;
    c.update()!;
    c.eval("assert(a.value == nil)")!;
    c.replace(0, "return 1234")!;
    c.update()!;
    c.eval("assert(a.value == 1234)")!;
}

fn void? retry_require(Context* c) @private
{
    c.write(0, "glint-cycle.luau", "return require('./glint-other')")!;
    c.write(1, "glint-other.luau", "return require('./glint-cycle')")!;
    c.write(2, "glint-nil.luau", "return nil")!;
    c.eval(`
        for _, name in {'../glint-cycle', './missing', 'glint-cycle', '/glint-cycle', './glint-cycle\0'} do
            assert(not pcall(require, name))
        end
        local ok, err = pcall(require, './glint-cycle')
        assert(not ok and string.find(err, 'cyclic require', 1, true), tostring(err))
        assert(not pcall(require, './glint-nil'))
    `)!;
    c.replace(1, "return 'ready'")!;
    c.eval("assert(require('./glint-cycle') == 'ready'); savedRequire = require")!;
    c.stop()!;
    c.eval(`
        local ok, err = pcall(savedRequire, './glint-cycle')
        assert(not ok and string.find(err, 'script service'))
    `)!;
}
