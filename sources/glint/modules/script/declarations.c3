module glint::modules::script;
import glint::runtime, glint::ecs, glint::meta, luau;

<*
 Install a complete selection before running game code. The registry can be
 discarded immediately. Native descriptors and borrowed module users must
 outlive the VM. As for bind_world, a failure leaves an error on the stack.
*>
fn bool install_modules(Runtime* rt, ModuleBinding[] modules, runtime::Modules* imported = null)
{
    if (!rt)
    {
        return false;
    }
    Registry registry = { .allocator = *rt.allocator };
    defer registry.free();
    if (!registry.collect(modules, imported))
    {
        rt.lua.pack(registry.error);
        return false;
    }

    return !registry.count || @ok(rt.lua.exec_raw(&install_declarations, &registry));
}

fn int install_declarations(Lua* lua) @local
{
    Registry* registry = lua.context();
    Runtime* rt = runtime(lua);
    World* world = rt ? rt.world : null;
    foreach (&entry : registry.entries())
    {
        if (entry.type.kind == RESOURCE && !entry.type.alive)
        {
            lua.raisef("%s.%s: resources require @Alive", entry.module_name, entry.name);
        }
        if (entry.prepare && (!world || !entry.prepare(world)))
        {
            lua.raisef("cannot prepare %s.%s", entry.module_name, entry.name);
        }
        if (entry.type.kind == COMPONENT &&
            (!world || world.component_meta(world.find_component(entry.type.name)) != entry.type))
        {
            lua.raisef("missing component %s.%s", entry.module_name, entry.name);
        }
        if (entry.type.kind == SINGLETON &&
            (!world || world.singleton_meta(world.find_context(entry.type.name)) != entry.type))
        {
            lua.raisef("missing singleton %s.%s", entry.module_name, entry.name);
        }
    }

    // Prepare every value metatable before publishing any constructors.
    foreach (&entry : registry.entries())
    {
        lua.push_light_userdata(entry.user);
        lua.set_registry_value_by_ptr(&entry.type.methods);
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

    foreach (&entry : registry.entries())
    {
        TypeDesc* type = entry.type;
        switch (type.kind)
        {
            case ENUM:
                // Enum instances cross the VM boundary as strings.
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
        lua.set_global(entry.name);
    }

    return 0;
}
