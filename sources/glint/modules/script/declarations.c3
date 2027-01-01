module glint::modules::script;
import glint::runtime, glint::ecs, glint::meta, glint::modules::script::bridge, luau;

char imports_key @local;

<*
 Install a complete selection before running game code. The runtime keeps
 the current registry. Native descriptors and borrowed module users must
 outlive the VM. As for bind_world, a failure leaves an error on the stack.
*>
fn bool install_modules(Runtime* rt, runtime::Modules* imported, Module[] modules = {})
{
    if (!rt)
    {
        return false;
    }
    if (!rt.host.prepare(imported, modules))
    {
        return fail(rt.lua, bridge::error(&rt.host));
    }

    return !rt.host.registry.count || @ok(rt.lua.exec_raw(&install_declarations, rt));
}

fn bool require_type(Runtime* rt, Lua* lua, String path) @private
{
    ZString name = rt.host.registry.import_name(path);
    if (!name)
    {
        return false;
    }

    lua.registry_value_by_ptr(&imports_key);
    lua.get_field(-1, name);
    return true;
}

fn int install_declarations(Lua* lua) @local
{
    Runtime* rt = lua.context();
    Registry* registry = &rt.host.registry;
    World* world = rt.host.world;

    // Prepare every value metatable before publishing any constructors.
    foreach (&entry : registry.entries())
    {
        if (entry.type.kind == VALUE)
        {
            lua.registry_value_by_ptr(entry.type);
            if (lua.is_nil(-1))
            {
                lua.pop();
                lua.create_table();
                register_value(lua, entry.type);
            }
            lua.pop();
        }
    }

    // Keep the published namespaces even when a script reassigns a global.
    lua.create_table();
    foreach (&entry : registry.entries())
    {
        TypeDesc* type = entry.type;
        switch (type.kind)
        {
            case ENUM:
            case OBJECT:
            case HANDLE:
                // Enum strings, borrowed objects and copied handles have no public type table.
                continue;
            case COMPONENT:
                push_component_type(lua, world, world.find_component(type.name), true);
            case SINGLETON:
                if (entry.global_name)
                {
                    push_singleton(lua, world, world.find_context(type.name));
                    lua.set_global(entry.global_name);
                }
                lua.create_table();
            default:
                push_statics(lua, type);
        }
        lua.duplicate();
        lua.set_field(-3, entry.name);
        lua.set_global(entry.name);
    }
    lua.set_registry_value_by_ptr(&imports_key);

    return 0;
}
