module glint::modules::script;
import glint::runtime, glint::ecs, glint::meta, glint::modules::script::bridge, luau;

char imports_key @local;

fn bool require_type(Runtime* rt, Lua* lua, String path) @private
{
    ZString name = rt.host.import_name(path);
    if (!name)
    {
        return false;
    }

    lua.registry_value_by_ptr(&imports_key);
    lua.get_field(-1, name);
    return true;
}

fn int install_declarations(Lua* lua) @private
{
    Runtime* rt = lua.context();
    Registry* registry = &rt.host.registry;
    World* world = rt.host.world;
    if (world)
    {
        lua.push_light_userdata(world);
        bind_components(lua, lua.top());
        lua.pop();
    }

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
    lua.registry_value_by_ptr(&component_namespace);
    lua.set_field(-2, "Component");
    foreach (&entry : registry.entries())
    {
        TypeDesc* type = entry.type;
        if (type.kind == ENUM || type.instance_only())
        {
            continue;
        }
        switch (type.kind)
        {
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
