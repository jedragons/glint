module luau;
import luau::raw;

<* Push the named metatable, returning true if this call created it. *>
fn bool Lua.create_metatable(&self, ZString name) => raw::luaL_newmetatable(self, name) != 0;
fn void Lua.get_metatable(&self, ZString name) => raw::luaL_getmetatable(self, name);
fn void Lua.set_metatable(&self, int index = -2) => raw::lua_setmetatable(self, index);

<* Associate the top value with a registered metatable. *>
fn void Lua.apply_metatable(&self, ZString name)
{
    self.get_metatable(name);
    self.set_metatable();
}

<* Install the methods for a type marked @tag("luau", "namespace.Name"). *>
macro void Lua.register_userdata_type(&self, $Type, Reg[] methods, int context = 0)
{
    if (context) context = self.absolute(context);
    self.create_metatable($Type::get_tag("luau"));
    self.add_methods(methods, context);
    self.pop();
}

<*
 Push zero-initialized, VM-owned storage, optionally followed by extra bytes.
 A type's luau tag selects its registered metatable. Untagged types are useful
 for private closure state. Destructors must tolerate a zero-initialized value.
*>
macro Lua.create_userdata(&self, $Type, usz extra = 0, Destructor destroy = null)
{
    if (extra > usz::max - $Type::size) self.raise("userdata size overflow");
    usz size = $Type::size + extra;
    $Type* value = destroy ? raw::lua_newuserdatadtor(self, size, destroy) : raw::lua_newuserdata(self, size);
    *value = {};
    $if $Type::has_tag("luau"):
        self.apply_metatable($Type::get_tag("luau"));
    $endif
    return value;
}

<* Borrow a typed argument or raise a VM argument error. *>
macro Lua.borrow_userdata(&self, $Type, int index)
{
    return ($Type*)raw::luaL_checkudata(self, index, $Type::get_tag("luau"));
}

<* Borrow a matching argument or return null, leaving the stack unchanged. *>
macro Lua.try_borrow_userdata(&self, $Type, int index)
{
    return ($Type*)find_userdata(self, index, $Type::get_tag("luau"));
}

fn void* find_userdata(Lua* self, int index, ZString name) @private
{
    if (!self.is_userdata(index) || !raw::lua_getmetatable(self, index)) return null;
    self.get_metatable(name);
    bool matches = raw::lua_rawequal(self, -1, -2) != 0;
    self.pop(2);
    return matches ? self.pointer(index) : null;
}

char owners_key @local;

<*
 Retain an owner for the lifetime of the top userdata. A weak-key table keeps
 a borrowed pointer valid without rooting the view itself. Avoid cycles from
 the owner back to the view.
*>
fn void Lua.retain_owner(&self, int owner)
{
    owner = self.absolute(owner);
    self.registry_value_by_ptr(&owners_key);
    if (self.is_nil(-1))
    {
        self.pop();
        self.create_table();
        self.create_table();
        self.set("__mode", "k");
        self.set_metatable();
        self.duplicate();
        self.set_registry_value_by_ptr(&owners_key);
    }
    self.duplicate(-2);
    self.duplicate(owner);
    self.raw_set(-3);
    self.pop();
}

<* Push the retained owner of a view, or nil if no owner was recorded. *>
fn void Lua.push_owner(&self, int index)
{
    index = self.absolute(index);
    self.registry_value_by_ptr(&owners_key);
    if (self.is_nil(-1)) return;
    self.duplicate(index);
    self.raw_get(-2);
    self.remove(-2);
}
