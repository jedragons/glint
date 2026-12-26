module luau;
import luau::raw;

fn int State.top(&self) @inline => raw::lua_gettop(self);
fn void State.set_top(&self, int index) @inline => raw::lua_settop(self, index);
fn int State.absolute(&self, int index) @inline => raw::lua_absindex(self, index);
fn void State.remove(&self, int index) @inline => raw::lua_remove(self, index);

<*
 Discard values from the top of the current frame.
 @require count >= 0 && count <= self.top() : "Cannot pop beyond this frame."
*>
fn void State.pop(&self, int count = 1) @inline => raw::lua_pop(self, count);
fn void State.duplicate(&self, int index = -1) @inline => raw::lua_pushvalue(self, index);
fn void State.push_nil(&self) @inline => raw::lua_pushnil(self);
fn void State.push_pointer(&self, void* ptr) @inline => raw::lua_pushlightuserdata(self, ptr);

<* Copy a scalar or string, or call push_luau on a custom value. String slices preserve embedded zeroes. *>
macro void State.push(&self, value)
{
    $switch $Typeof(value):
        $case bool: raw::lua_pushboolean(self, (int)value);
        $case int: raw::lua_pushinteger(self, value);
        $case uint: raw::lua_pushunsigned(self, value);
        $case float:
        $case double: raw::lua_pushnumber(self, value);
        $case String: raw::lua_pushliteral(self, value);
        $case ZString: raw::lua_pushstring(self, value);
        $default: value.push_luau(self);
    $endswitch
}

<* Check one scalar or delegate to the value type's read_luau method. *>
macro State.check(&self, $Type, int index)
{
    $switch $Type:
        $case bool: return raw::luaL_checkboolean(self, index) != 0;
        $case int: return self.check_int(index);
        $case uint: return raw::luaL_checkunsigned(self, index);
        $case float: return self.check_float(index);
        $case double: return self.check_number(index);
        $case String: return self.check_string(index);
        $case ZString: return self.check_zstring(index);
        $default:
            $Type value;
            value.read_luau(self, index);
            return value;
    $endswitch
}

<*
 Adapt a native function pointer to a Luau callback at compile time. Parameters
 are read in order. A non-void result pushes one value. Use a State callback
 directly for overloads, optional arguments, multiple results or custom errors.

    fn int twice(int n) => 2 * n;
    l.namespace("Math", { { "twice", luau::wrap(&twice) } });
*>
macro CFunction wrap($func)
{
    return fn int(State* l)
    {
        $if $Typeof($func)::param_struct == void:
            $if $Typeof($func)::returns == void:
                $func();
                return 0;
            $else
                l.push($func());
                return 1;
            $endif
        $else
            $Typefrom($Typeof($func)::param_struct) args;
            $foreach $i, $param : $Typeof($func)::params:
                args.$eval($param.name) = l.check($Typefrom($param.type), $i + 1);
            $endforeach
            $if $Typeof($func)::returns == void:
                $func(...args);
                return 0;
            $else
                l.push($func(...args));
                return 1;
            $endif
        $endif
    };
}

fn bool State.is_nil(&self, int index) @inline => raw::lua_isnil(self, index);
fn bool State.absent(&self, int index) @inline => raw::lua_isnoneornil(self, index);
fn bool State.is_table(&self, int index) @inline => raw::lua_istable(self, index);
fn bool State.is_function(&self, int index) @inline => raw::lua_isfunction(self, index);
fn bool State.is_userdata(&self, int index) @inline => raw::lua_type(self, index) == raw::LUA_TUSERDATA;

fn void State.check_table(&self, int index) @inline => raw::luaL_checktype(self, index, raw::LUA_TTABLE);
fn double State.check_number(&self, int index) @inline => raw::luaL_checknumber(self, index);
fn float State.check_float(&self, int index) @inline => (float)self.check_number(index);
fn int State.check_int(&self, int index) @inline => raw::luaL_checkinteger(self, index);
fn ZString State.check_zstring(&self, int index) @inline => raw::luaL_checkstring(self, index);
fn float State.opt_float(&self, int index, float fallback = 0) @inline
    => (float)raw::luaL_optnumber(self, index, fallback);
fn ZString State.opt_zstring(&self, int index, ZString fallback = null) @inline
    => raw::luaL_optstring(self, index, fallback);

<* Borrow VM bytes while the string is rooted. Raises on a non-convertible argument. *>
fn String State.check_string(&self, int index)
{
    usz len;
    ZString str = raw::luaL_checklstring(self, index, &len);
    return (String)str[:(sz)len];
}

<* Compare an existing string with no numeric conversion or allocation. *>
fn bool State.matches(&self, int index, String expected)
{
    usz len;
    ZString str = raw::lua_tolstringatom(self, index, &len, null);
    return str && (String)str[:(sz)len] == expected;
}

fn int upvalue(int index = 1) @inline => raw::lua_upvalueindex(index);
fn void* State.pointer(&self, int index) @inline => raw::lua_touserdata(self, index);
fn void* State.context(&self) @inline => self.pointer(1);
fn void* State.capture(&self, int index = 1) @inline => self.pointer(upvalue(index));
fn bool State.boolean(&self, int index) @inline => raw::lua_toboolean(self, index) != 0;

<*
 Consume the top captures and push the named callback.
 @require callback != null : "A closure needs a callback."
 @require captures >= 0 && captures <= self.top() : "Captures must already be on the stack."
*>
fn void State.push_function(&self, ZString name, CFunction callback, int captures = 0) @inline
{
    raw::lua_pushcclosure(self, callback, name, captures);
}

fn void State.new_table(&self, int fields = 0, int entries = 0) @inline => raw::lua_createtable(self, entries, fields);
fn void State.set_global(&self, ZString name) @inline => raw::lua_setglobal(self, name);
fn void State.get_field(&self, int index, ZString key) @inline => raw::lua_getfield(self, index, key);
fn void State.set_field(&self, int index, ZString key) @inline => raw::lua_setfield(self, index, key);
fn void State.raw_get(&self, int index) @inline => raw::lua_rawget(self, index);
fn void State.raw_set(&self, int index) @inline => raw::lua_rawset(self, index);

<* Store a scalar in the table at the top without changing the stack height. *>
macro void State.field(&self, ZString key, value)
{
    self.push(value);
    self.set_field(-2, key);
}

<* Install named functions on the top table, optionally capturing a shared stack value. *>
fn void State.methods(&self, Reg[] functions, int context = 0)
{
    foreach (entry : functions)
    {
        if (context) self.duplicate(context);
        self.push_function(entry.name, entry.func, (int)(context != 0));
        self.set_field(-2, entry.name);
    }
}

<* Publish a table of named functions without changing the stack height. *>
fn void State.namespace(&self, ZString name, Reg[] functions, int context = 0)
{
    if (context) context = self.absolute(context);
    self.new_table((int)functions.len);
    self.methods(functions, context);
    self.set_global(name);
}

<* Pin a value without popping it. Release the reference before closing its state. *>
fn int State.reference(&self, int index = -1) @inline => raw::lua_ref(self, index);
fn void State.push_ref(&self, int ref) @inline => raw::lua_getref(self, ref);
fn void State.release(&self, int ref) @inline => raw::lua_unref(self, ref);
fn void State.registry_get(&self, void* key) @inline => raw::lua_rawgetp(self, raw::LUA_REGISTRYINDEX, key);
fn void State.registry_set(&self, void* key) @inline => raw::lua_rawsetp(self, raw::LUA_REGISTRYINDEX, key);

<* Stringify stack arguments into one VM-owned string, invoking __tostring as needed. *>
fn void State.join_args(&self, char separator = ' ')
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
