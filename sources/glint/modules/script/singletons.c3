module glint::modules::script;
import glint::ecs, glint::meta, luau, luau::raw;

struct SingletonHandle @local luau::@Type("glint.Singleton")
{
    World* world;
    Component id;
}

// Compare static type identities only. Neither the method nor its receiver is
// retained across unload. A fluent result refers to the current receiver.
struct Signature @local
{
    Parameter[] parameters;
    TypeDesc* result;
    bool fluent, fallible, nullable;
}

<* Only canonical @glint/path imports address native singletons. Other paths use the VFS. *>
fn bool require_singleton(Lua* lua, World* world, String path) @private
{
    if (!world || path.len <= 7 || path[:7].compare_to_ignore_case("@glint/") != 0) return false;
    if (path.contains_char('.') || path.contains_char('\\') || path.contains_char(':')) return false;
    char* name = raw::lua_newuserdata(lua, (usz)path.len);
    name[:6] = "glint."[..];
    foreach (i, c : path[7..]) name[6 + i] = c == '/' ? '.' : c;
    name[path.len - 1] = 0;
    Component id = world.find_context((ZString)name);
    lua.pop();
    if (!world.singleton_name(id)) return false;
    push_singleton(lua, world, id);
    return true;
}

<* Share one proxy per world context. The world owns the stable name and outlives the VM. *>
fn void push_singleton(Lua* lua, World* world, Component id)
{
    SingletonHandle handle = { world, id };
    handle.resolve(lua);
    ZString key = world.singleton_name(id);
    lua.registry_value_by_ptr(key);
    if (!lua.is_nil(-1)) return;
    lua.pop();
    if (lua.create_metatable(SingletonHandle::get_tag("luau")))
    {
        lua.add_methods({ { "__index", &singleton_index }, { "__newindex", &singleton_newindex } });
        lua.set("__metatable", "glint.Singleton");
    }
    lua.pop();
    lua.pack(handle);
    lua.duplicate();
    lua.set_registry_value_by_ptr(key);
}

fn int singleton_index(Lua* lua) @local
{
    SingletonHandle* handle = lua.borrow_userdata(SingletonHandle, 1);
    TypeDesc* type = handle.resolve(lua);
    ZString name = check_name(lua, 2);
    Method* getter = type.method(name, GETTER);
    if (getter)
    {
        return invoke_method{SingletonHandle}(lua, type, getter, 3, *handle);
    }

    Method* method = type.method(name, METHOD);
    if (!method)
    {
        lua.raisef("unknown member %s.%s", type.name, name);
    }

    // Capture the proxy and Luau's copy of the member name along with its signature.
    lua.duplicate(1);
    lua.duplicate(2);
    Signature* signature = lua.create_userdata(Signature, (usz)method.parameters.len * Parameter::size);
    signature.parameters = ((Parameter*)(signature + 1))[:method.parameters.len];
    foreach (i, param : method.parameters)
    {
        signature.parameters[i] = { .type = param.type, .optional = param.optional };
    }

    signature.fluent = method.returns_self;
    signature.fallible = method.fallible;
    signature.nullable = method.nullable;
    signature.result = method.returns_self ? null : method.result;
    lua.create_c_function("singleton method", &call_singleton, 3);
    return 1;
}

fn int singleton_newindex(Lua* lua) @local
{
    SingletonHandle* handle = lua.borrow_userdata(SingletonHandle, 1);
    TypeDesc* type = handle.resolve(lua);
    ZString name = check_name(lua, 2);
    Method* setter = type.method(name, SETTER);
    if (setter) return invoke_method{SingletonHandle}(lua, type, setter, 3, *handle);
    if (type.method(name, GETTER)) lua.raisef("%s.%s is read-only", type.name, name);
    raw::luaL_error(lua, "unknown writable property %s.%s", type.name, name);
}

fn int call_singleton(Lua* lua) @local
{
    SingletonHandle* handle = lua.capture();
    TypeDesc* type = handle.resolve(lua);
    ZString name = check_name(lua, luau::upvalue(2));
    Signature* signature = lua.capture(3);
    Method* method = type.method(name, METHOD);
    if (!method) lua.raisef("%s.%s no longer exists", type.name, name);
    if (!signature.matches(method)) lua.raisef("incompatible signature for %s.%s", type.name, name);
    return invoke_method{SingletonHandle}(lua, type, method, 1, *handle, luau::upvalue());
}

fn TypeDesc* SingletonHandle.resolve(self, Lua* lua)
{
    TypeDesc* type = self.world.singleton_meta(self.id);
    if (!type)
    {
        ZString name = self.world.singleton_name(self.id);
        lua.raisef("%s singleton is unavailable", name ? name : (ZString)"unknown");
    }
    return type;
}

fn CallStatus SingletonHandle.invoke(self, Method* method, CallSlot* args, usz count, CallSlot* result)
{
    TypeDesc* type = self.world.singleton_meta(self.id);
    if (!type || type.method(method.name, method.kind) != method)
    {
        return STALE_RECEIVER;
    }

    return method.invoke({ type, self.world.get_context(self.id), type.size, null }, args, count, result);
}

fn bool Signature.matches(&self, Method* method)
{
    if (self.fluent != method.returns_self || self.fallible != method.fallible || self.nullable != method.nullable ||
        self.parameters.len != method.parameters.len || (!self.fluent && self.result != method.result))
    {
        return false;
    }
    foreach (i, param : method.parameters)
    {
        if (self.parameters[i].type != param.type || self.parameters[i].optional != param.optional)
        {
            return false;
        }
    }
    return true;
}
