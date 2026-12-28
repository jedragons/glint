module luau;
import luau::raw;

struct Opt <Type>
{
    Type value;
    bool present;
}

fn Type Opt.or(self, Type fallback) => self.present ? self.value : fallback;

macro void Opt.into_lua(self, Lua* lua)
{
    if (self.present)
    {
        lua.pack(self.value);
    }
    else
    {
        lua.push_nil();
    }
}

macro void Opt.from_lua(&self, Lua* lua, int index)
{
    if (lua.is_none_or_nil(index))
    {
        *self = {};
    }
    else
    {
        *self = {
            .value = lua.unpack(Type, index),
            .present = true,
        };
    }
}

<* Borrowed upvalue capture (slot 1) injected by luau::wrap without consuming a Lua stack slot. *>
struct Ctx <Type> @tag("luau_ctx", true)
{
    Type* ptr;
}

fn int Lua.top(&self) @inline => raw::lua_gettop(self);
fn void Lua.set_top(&self, int index) @inline => raw::lua_settop(self, index);
fn int Lua.absolute(&self, int index) @inline => raw::lua_absindex(self, index);
fn void Lua.remove(&self, int index) @inline => raw::lua_remove(self, index);

<*
 Discard values from the top of the current frame.
 @require count >= 0 && count <= self.top() : "Cannot pop beyond this frame."
*>
fn void Lua.pop(&self, int count = 1) @inline => raw::lua_pop(self, count);
fn void Lua.duplicate(&self, int index = -1) @inline => raw::lua_pushvalue(self, index);
fn void Lua.push_nil(&self) @inline => raw::lua_pushnil(self);
fn void Lua.push_light_userdata(&self, void* ptr) @inline => raw::lua_pushlightuserdata(self, ptr);

<* Push one value, calling into_lua for custom types. String slices preserve embedded zeroes. *>
macro void Lua.pack(&self, value)
{
    var $Type = $Typeof(value);
    $switch:
        $case $Type == bool: raw::lua_pushboolean(self, (int)value);
        $case $Type == char: raw::lua_pushunsigned(self, (uint)value);
        $case $Type == int:  raw::lua_pushinteger(self, value);
        $case $Type == uint: raw::lua_pushunsigned(self, value);
        $case $Type == float:
        $case $Type == double:  raw::lua_pushnumber(self, value);
        $case $Type == String:  raw::lua_pushliteral(self, value);
        $case $Type == ZString: raw::lua_pushstring(self, value);
        $case $Type::kind != POINTER &&& $defined(($Type){}.into_lua):
            value.into_lua(self);
        $case $Type::kind == STRUCT &&& $Type::has_tag("luau_table"):
            self.create_table((int)$Type::members.len);

            $foreach $m : $Type::members:
                $if !$m.has_tag("luau_skip"):
                    self.set(@field_name($m), value.$m);
                $endif

            $endforeach

            $if $Type::has_tag("luau"):
                self.apply_metatable($Type::get_tag("luau"));
            $endif
        $case $Type::kind == STRUCT &&& $Type::has_tag("luau"):
            $Type* ptr = self.create_userdata($Type, destroy: destructor_for($Type));
            *ptr = value;
        $case $Type::kind == ENUM:
            $foreach $i, $name : $Type::names:
                if (value == $Type::values[$i])
                {
                    raw::lua_pushliteral(self, @enum_name($Type, $i, $name));
                    return;
                }
            $endforeach

            self.raise("invalid enum value");
        $default:
            $error "Unsupported type: " +++ $Type::name;
    $endswitch
}

<* Read a stack value without popping it. Custom types implement from_lua. *>
macro Lua.unpack(&self, $Type, int index)
{
    $switch:
        $case $Type == bool:    return raw::luaL_checkboolean(self, index) != 0;
        $case $Type == char:
            int n = self.check_int(index);
            if (n < 0 || n > char::max)
            {
                self.arg_error(index, "expected byte in 0..255");
            }
            return (char)n;
        $case $Type == int:     return self.check_int(index);
        $case $Type == uint:    return raw::luaL_checkunsigned(self, index);
        $case $Type == float:   return self.check_float(index);
        $case $Type == double:  return self.check_number(index);
        $case $Type == String:  return self.check_string(index);
        $case $Type == ZString: return self.check_zstring(index);
        $case $Type::kind == POINTER &&& $Typefrom($Type::inner)::has_tag("luau"):
            return self.borrow_userdata($Typefrom($Type::inner), index);
        $case $Type::kind != POINTER &&& $defined(($Type){}.from_lua):
            $Type value;
            value.from_lua(self, index);
            return value;
        $case $Type::kind == STRUCT &&& $Type::has_tag("luau_table"):
            index = self.absolute(index);
            self.check_table(index);
            $Type value;

            $foreach $m : $Type::members:
                $if !$m.has_tag("luau_skip"):
                    self.get_field(index, @field_name($m));
                    value.$m = self.unpack($Typefrom($m.type), -1);
                    self.pop();
                $endif
            $endforeach

            return value;
        $case $Type::kind == ENUM:
            String str = self.check_string(index);

            $foreach $i, $name : $Type::names:
                if (str == @enum_name($Type, $i, $name))
                {
                    return $Type::values[$i];
                }
            $endforeach

            self.arg_error(index, "invalid " +++ $Type::name);
        $default:
            $error "Unsupported type: " +++ $Type::name;
    $endswitch
}

macro raw::Destructor destructor_for($Type)
{
    $if $defined(($Type*){}.luau_destroy):
        return fn void(Lua* l, void* userdata)
        {
            $Type* value = ($Type*)userdata;
            value.luau_destroy();
        };
    $else
        return null;
    $endif
}

<*
 Adapt a native function pointer to a Luau callback at compile time. Parameters
 are read in order. A non-void result pushes one value. Use a Lua callback
 directly for overloads, optional arguments, multiple results or custom errors.

    fn int twice(int n) => 2 * n;
    lua.set_global_table("Math", { { "twice", luau::wrap(&twice) } });
*>
macro CFunction wrap($func)
{
    return fn int(Lua* lua)
    {
        var $Ret = $Typefrom($Typeof($func)::returns);

        $if $Typeof($func)::param_struct == void:
            return @push_return(lua, $Ret, $func());
        $else
            $Typefrom($Typeof($func)::param_struct) args;
            var $slot = 1;
            var $has_self = false;
            var $self_param = "";
            var $self_type = void::typeid;
            $foreach $param : $Typeof($func)::params:
                $switch:
                    $case $param.type == Lua*::typeid:
                        args.$eval($param.name) = lua;
                    $case $Typefrom($param.type)::kind == STRUCT &&& $Typefrom($param.type)::has_tag("luau_ctx"):
                        args.$eval($param.name).ptr = lua.capture();
                    $default:
                        $if $slot == 1 &&& $Typefrom($param.type)::kind == POINTER:
                            $has_self = true;
                            $self_param = $param.name;
                            $self_type = $param.type;
                        $endif
                        args.$eval($param.name) = lua.unpack($Typefrom($param.type), $slot);
                        $slot = $slot + 1;
                $endswitch
            $endforeach

            $if $has_self &&& ($Ret::typeid == $self_type ||| ($Ret::kind == OPTIONAL &&& $Ret::inner == $self_type)):
                return @push_return_self(lua, $Ret, $Typefrom($self_type), args.$eval($self_param), $func(...args));
            $else
                return @push_return(lua, $Ret, $func(...args));
            $endif
        $endif
    };
}

macro int @push_return_self(Lua* lua, $Ret, $SelfPtr, self_ptr, #call)
{
    var $Inner = $Typefrom($SelfPtr::inner);
    $if $Ret::kind == OPTIONAL:
        $Ret res = #call;
        if (catch err = res)
        {
            lua.raisef("%.*s", (int)err.description.len, err.description.ptr);
        }
        $SelfPtr ptr = res;
    $else
        $SelfPtr ptr = #call;
    $endif

    if (ptr == self_ptr)
    {
        lua.set_top(1);
        return 1;
    }

    if (ptr == null)
    {
        lua.push_nil();
        return 1;
    }

    $if $Inner::kind == STRUCT &&& $Inner::has_tag("luau") &&& !$defined(($Inner*){}.luau_destroy):
        lua.pack(*ptr);
        return 1;
    $else
        lua.raise("cannot wrap returned pointer as userdata");
    $endif
}

macro int @push_return(Lua* lua, $Ret, #call)
{
    $switch:
        $case $Ret == void:
            #call;
            return 0;
        $case $Ret::kind == OPTIONAL &&& $Ret::inner == void:
            if (catch err = #call)
            {
                lua.raisef("%.*s", (int)err.description.len, err.description.ptr);
            }
            return 0;
        $case $Ret::kind == OPTIONAL:
            $Ret res = #call;
            if (catch err = res)
            {
                lua.raisef("%.*s", (int)err.description.len, err.description.ptr);
            }
            lua.pack(res);
            return 1;
        $default:
            lua.pack(#call);
            return 1;
    $endswitch
}

fn bool Lua.is_nil(&self, int index) @inline => raw::lua_isnil(self, index);
fn bool Lua.is_none_or_nil(&self, int index) @inline => raw::lua_isnoneornil(self, index);
fn bool Lua.is_table(&self, int index) @inline => raw::lua_istable(self, index);
fn bool Lua.is_function(&self, int index) @inline => raw::lua_isfunction(self, index);
fn bool Lua.is_userdata(&self, int index) @inline => raw::lua_type(self, index) == raw::LUA_TUSERDATA;

fn void Lua.check_table(&self, int index) @inline => raw::luaL_checktype(self, index, raw::LUA_TTABLE);
fn double Lua.check_number(&self, int index) @inline => raw::luaL_checknumber(self, index);
fn float Lua.check_float(&self, int index) @inline => (float)self.check_number(index);
fn int Lua.check_int(&self, int index) @inline => raw::luaL_checkinteger(self, index);
fn ZString Lua.check_zstring(&self, int index) @inline => raw::luaL_checkstring(self, index);
fn float Lua.opt_float(&self, int index, float fallback = 0) @inline => (float)raw::luaL_optnumber(self, index, fallback);
fn ZString Lua.opt_zstring(&self, int index, ZString fallback = null) @inline => raw::luaL_optstring(self, index, fallback);

<* Borrow VM bytes while the string is rooted. Raises on a non-convertible argument. *>
fn String Lua.check_string(&self, int index)
{
    usz len;
    ZString str = raw::luaL_checklstring(self, index, &len);
    return (String)str[:(sz)len];
}

<* Compare an existing string with no numeric conversion or allocation. *>
fn bool Lua.matches(&self, int index, String expected)
{
    usz len;
    ZString str = raw::lua_tolstringatom(self, index, &len, null);
    return str && (String)str[:(sz)len] == expected;
}

fn int upvalue(int index = 1) @inline => raw::lua_upvalueindex(index);
fn void* Lua.pointer(&self, int index) @inline => raw::lua_touserdata(self, index);
fn void* Lua.context(&self) @inline => self.pointer(1);
fn void* Lua.capture(&self, int index = 1) @inline => self.pointer(upvalue(index));
fn bool Lua.boolean(&self, int index) @inline => raw::lua_toboolean(self, index) != 0;

<*
 Consume the top captures and push the named callback.
 @require callback != null : "A closure needs a callback."
 @require captures >= 0 && captures <= self.top() : "Captures must already be on the stack."
*>
fn void Lua.create_c_function(&self, ZString name, CFunction callback, int captures = 0) @inline
{
    raw::lua_pushcclosure(self, callback, name, captures);
}

fn void Lua.create_table(&self, int fields = 0, int entries = 0) @inline => raw::lua_createtable(self, entries, fields);
fn void Lua.set_global(&self, ZString name) @inline => raw::lua_setglobal(self, name);
fn void Lua.get_field(&self, int index, ZString key) @inline => raw::lua_getfield(self, index, key);
fn void Lua.set_field(&self, int index, ZString key) @inline => raw::lua_setfield(self, index, key);
fn void Lua.raw_get(&self, int index) @inline => raw::lua_rawget(self, index);
fn void Lua.raw_set(&self, int index) @inline => raw::lua_rawset(self, index);

<* Store a scalar in the table at the top without changing the stack height. *>
macro void Lua.set(&self, ZString key, value)
{
    self.pack(value);
    self.set_field(-2, key);
}

<* Install named functions on the top table, optionally capturing a shared stack value. *>
fn void Lua.add_methods(&self, Reg[] functions, int context = 0)
{
    foreach (entry : functions)
    {
        if (context) self.duplicate(context);
        self.create_c_function(entry.name, entry.func, (int)(context != 0));
        self.set_field(-2, entry.name);
    }
}

<* Publish a table of named functions without changing the stack height. *>
fn void Lua.set_global_table(&self, ZString name, Reg[] functions, int context = 0)
{
    if (context) context = self.absolute(context);
    self.create_table((int)functions.len);
    self.add_methods(functions, context);
    self.set_global(name);
}

<* Pin a value without popping it. Release the reference before closing its state. *>
fn RegistryKey Lua.create_registry_value(&self, int index = -1) @inline => raw::lua_ref(self, index);
fn void Lua.registry_value(&self, RegistryKey ref) @inline => raw::lua_getref(self, ref);
fn void Lua.remove_registry_value(&self, RegistryKey ref) @inline => raw::lua_unref(self, ref);
fn void Lua.registry_value_by_ptr(&self, void* key) @inline => raw::lua_rawgetp(self, raw::LUA_REGISTRYINDEX, key);
fn void Lua.set_registry_value_by_ptr(&self, void* key) @inline => raw::lua_rawsetp(self, raw::LUA_REGISTRYINDEX, key);

<* Stringify stack arguments into one VM-owned string, invoking __tostring as needed. *>
fn void Lua.join_args(&self, char separator = ' ')
{
    int count = self.top();
    Strbuf buffer;
    raw::luaL_buffinit(self, &buffer);
    for (int i = 1; i <= count; i++)
    {
        if (i > 1) raw::luaL_addchar(&buffer, separator);
        raw::luaL_addvalueany(&buffer, i);
    }
    raw::luaL_pushresult(&buffer);
}
