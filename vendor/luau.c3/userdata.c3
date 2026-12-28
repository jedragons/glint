module luau;
import luau::raw;

attrmacro @Type(name)       = @tag("luau", name);
attrmacro @Table            = @tag("luau_table", true);
attrmacro @Key(name)        = @tag("luau", name);
attrmacro @Skip             = @tag("luau_skip", true);
attrmacro @Field            = @tag("luau_field", true);
attrmacro @FieldAs(name)    = @tag("luau_field", name);
attrmacro @ReadOnly         = @tag("luau_ro", true);
attrmacro @ReadOnlyAs(name) = @tag("luau_ro", name);
attrmacro @Get(name)        = @tag("luau_get", name);
attrmacro @Set(name)        = @tag("luau_set", name);
attrmacro @Method           = @tag("luau_method", true);
attrmacro @MethodAs(name)   = @tag("luau_method", name);
attrmacro @Raw              = @tag("luau_raw", true);
attrmacro @RawAs(name)      = @tag("luau_raw", name);
attrmacro @Meta(name)       = @tag("luau_meta", name);
attrmacro @MetaRaw(name)    = @tag("luau_meta_raw", name);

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
    usz size        = $Type::size + extra;
    Destructor dtor = destroy ? destroy : destructor_for($Type);
    $Type* value    = dtor ? raw::lua_newuserdatadtor(self, size, dtor) : raw::lua_newuserdata(self, size);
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

macro @ascii_lower(String $s) @local
{
    var $out = "";

    $foreach $c : $s:
        $if $c >= 'A' && $c <= 'Z':
            $out = $out +++ (char)($c + 32);
        $else
            $out = $out +++ $c;
        $endif
    $endforeach

    return $out;
}

macro @enum_name($Type, $i, $name)
{
    $if $defined(($Type){}.luau_name):
        return $Type::values[$i].luau_name;
    $else
        return @ascii_lower($name);
    $endif
}

macro @field_name($m)
{
    $if $m.has_tag("luau"):
        return $m.get_tag("luau");
    $else
        return $m.name;
    $endif
}

macro @tag_name($val, $fallback)
{
    $if $Typeof($val) == bool:
        return $fallback;
    $else
        return $val;
    $endif
}

macro CFunction wrap_raw_method($Type, $func)
{
    return fn int(Lua* lua)
    {
        $Type* self = lua.borrow_userdata($Type, 1);
        return $func(self, lua);
    };
}

macro void Lua.install_tagged_fn(&self, ZString name, CFunction func, int context)
{
    if (context)
    {
        self.duplicate(context);
    }
    self.create_c_function(name, func, (int)(context != 0));
    self.set_field(-2, name);
}

macro int @call_getter(Lua* lua, self_ptr, $func)
{
    $Typefrom($Typeof($func)::param_struct) args;
    $foreach $i, $param : $Typeof($func)::params:
        $switch:
            $case $i == 0:
                $if $Typefrom($param.type)::kind == POINTER:
                    args.$eval($param.name) = self_ptr;
                $else
                    args.$eval($param.name) = *self_ptr;
                $endif
            $case $param.type == Lua*::typeid:
                args.$eval($param.name) = lua;
            $case $Typefrom($param.type)::kind == STRUCT &&& $Typefrom($param.type)::has_tag("luau_ctx"):
                args.$eval($param.name).ptr = lua.capture();
            $default:
                $error "Unsupported getter parameter: " +++ $Typefrom($param.type)::name;
        $endswitch
    $endforeach

    return @push_return(lua, $Typefrom($Typeof($func)::returns), $func(...args));
}

macro void @call_setter(Lua* lua, self_ptr, $func)
{
    $Typefrom($Typeof($func)::param_struct) args;
    $foreach $i, $param : $Typeof($func)::params:
        $switch:
            $case $i == 0:
                $if $Typefrom($param.type)::kind == POINTER:
                    args.$eval($param.name) = self_ptr;
                $else
                    args.$eval($param.name) = *self_ptr;
                $endif
            $case $param.type == Lua*::typeid:
                args.$eval($param.name) = lua;
            $case $Typefrom($param.type)::kind == STRUCT &&& $Typefrom($param.type)::has_tag("luau_ctx"):
                args.$eval($param.name).ptr = lua.capture();
            $default:
                args.$eval($param.name) = lua.unpack($Typefrom($param.type), 3);
        $endswitch
    $endforeach

    (void)@push_return(lua, $Typefrom($Typeof($func)::returns), $func(...args));
}

macro CFunction wrap_resolved($Ref, $func)
{
    return fn int(Lua* lua)
    {
        $Ref* ref = lua.borrow_userdata($Ref, 1);
        var $Ret  = $Typefrom($Typeof($func)::returns);
        $Typefrom($Typeof($func)::param_struct) args;
        var $slot = 2;

        $foreach $i, $param : $Typeof($func)::params:
            $if $i > 0:
                $switch:
                    $case $param.type == Lua*::typeid:
                        args.$eval($param.name) = lua;
                    $case $Typefrom($param.type)::kind == STRUCT &&& $Typefrom($param.type)::has_tag("luau_ctx"):
                        args.$eval($param.name).ptr = lua.capture();
                    $default:
                        args.$eval($param.name) = lua.unpack($Typefrom($param.type), $slot);
                        $slot = $slot + 1;
                $endswitch
            $endif
        $endforeach

        var target = ref.resolve(lua);
        var $TargetPtr = $Typefrom($Typeof(&$Ref.resolve)::returns);
        $if $Typefrom($Typeof($func)::params[0].type)::kind == POINTER:
            args.$eval($Typeof($func)::params[0].name) = target;
            $if $Ret::typeid == $TargetPtr::typeid ||| ($Ret::kind == OPTIONAL &&& $Ret::inner == $TargetPtr::typeid):
                return @push_return_self(lua, $Ret, $TargetPtr, target, $func(...args));
            $else
                return @push_return(lua, $Ret, $func(...args));
            $endif
        $else
            args.$eval($Typeof($func)::params[0].name) = *target;
            return @push_return(lua, $Ret, $func(...args));
        $endif
    };
}

macro CFunction wrap_resolved_raw($Ref, $func)
{
    return fn int(Lua* lua)
    {
        $Ref* ref = lua.borrow_userdata($Ref, 1);
        return $func(ref.resolve(lua), lua);
    };
}

macro void @call_setter_resolved(Lua* lua, self_ref, $func)
{
    $Typefrom($Typeof($func)::param_struct) args;
    $foreach $i, $param : $Typeof($func)::params:
        $if $i > 0:
            $switch:
                $case $param.type == Lua*::typeid:
                    args.$eval($param.name) = lua;
                $case $Typefrom($param.type)::kind == STRUCT &&& $Typefrom($param.type)::has_tag("luau_ctx"):
                    args.$eval($param.name).ptr = lua.capture();
                $default:
                    args.$eval($param.name) = lua.unpack($Typefrom($param.type), 3);
            $endswitch
        $endif
    $endforeach

    var target = self_ref.resolve(lua);
    $if $Typefrom($Typeof($func)::params[0].type)::kind == POINTER:
        args.$eval($Typeof($func)::params[0].name) = target;
    $else
        args.$eval($Typeof($func)::params[0].name) = *target;
    $endif

    (void)@push_return(lua, $Typefrom($Typeof($func)::returns), $func(...args));
}

macro CFunction make_index($Type, $has_methods)
{
    return fn int(Lua* lua)
    {
        $Type* self = lua.borrow_userdata($Type, 1);
        usz len;
        ZString raw_key = raw::lua_tolstringatom(lua, 2, &len, null);
        if (raw_key)
        {
            String key = (String)raw_key[:(sz)len];
            $foreach $field : $Type::members:
                $if $field.has_tag("luau_field"):
                    if (key == @tag_name($field.get_tag("luau_field"), $field.name))
                    {
                        lua.pack(self.$field);
                        return 1;
                    }
                $else
                    $if $field.has_tag("luau_ro"):
                        if (key == @tag_name($field.get_tag("luau_ro"), $field.name))
                        {
                            lua.pack(self.$field);
                            return 1;
                        }
                    $endif
                $endif
            $endforeach

            $foreach $method : $Type::methods:
                $if $reflect($Type.$eval($method)).has_tag("luau_get"):
                    if (key == @tag_name($reflect($Type.$eval($method)).get_tag("luau_get"), $method))
                    {
                        return @call_getter(lua, self, &$Type.$eval($method));
                    }
                $endif
            $endforeach

            $if $defined(($Type*){}.resolve):
                var $Target = $Typefrom($Typefrom($Typeof(&$Type.resolve)::returns)::inner);
                $foreach $tfield : $Target::members:
                    $if $tfield.has_tag("luau_field"):
                        if (key == @tag_name($tfield.get_tag("luau_field"), $tfield.name))
                        {
                            lua.pack(self.resolve(lua).$tfield);
                            return 1;
                        }
                    $else
                        $if $tfield.has_tag("luau_ro"):
                            if (key == @tag_name($tfield.get_tag("luau_ro"), $tfield.name))
                            {
                                lua.pack(self.resolve(lua).$tfield);
                                return 1;
                            }
                        $endif
                    $endif
                $endforeach

                $foreach $tmethod : $Target::methods:
                    $if $reflect($Target.$eval($tmethod)).has_tag("luau_get"):
                        if (key == @tag_name($reflect($Target.$eval($tmethod)).get_tag("luau_get"), $tmethod))
                        {
                            return @call_getter(lua, self.resolve(lua), &$Target.$eval($tmethod));
                        }
                    $endif
                $endforeach
            $endif
        }

        $if $has_methods:
            lua.duplicate(2);
            lua.raw_get(luau::upvalue(2));
            if (!lua.is_nil(-1))
            {
                return 1;
            }
            lua.pop();
        $endif

        $if $defined(($Type*){}.luau_index):
            return self.luau_index(lua);
        $else
            lua.push_nil();
            return 1;
        $endif
    };
}

macro CFunction make_newindex($Type)
{
    return fn int(Lua* lua)
    {
        $Type* self = lua.borrow_userdata($Type, 1);
        usz len;
        ZString raw_key = raw::lua_tolstringatom(lua, 2, &len, null);
        if (raw_key)
        {
            String key = (String)raw_key[:(sz)len];
            $foreach $field : $Type::members:
                $if $field.has_tag("luau_field"):
                    if (key == @tag_name($field.get_tag("luau_field"), $field.name))
                    {
                        self.$field = lua.unpack($Typefrom($field.type), 3);
                        return 0;
                    }
                $endif
            $endforeach

            $foreach $method : $Type::methods:
                $if $reflect($Type.$eval($method)).has_tag("luau_set"):
                    if (key == @tag_name($reflect($Type.$eval($method)).get_tag("luau_set"), $method))
                    {
                        @call_setter(lua, self, &$Type.$eval($method));
                        return 0;
                    }
                $endif
            $endforeach

            $if $defined(($Type*){}.resolve):
                var $Target = $Typefrom($Typefrom($Typeof(&$Type.resolve)::returns)::inner);
                $foreach $tfield : $Target::members:
                    $if $tfield.has_tag("luau_field"):
                        if (key == @tag_name($tfield.get_tag("luau_field"), $tfield.name))
                        {
                            $Typefrom($tfield.type) val = lua.unpack($Typefrom($tfield.type), 3);
                            self.resolve(lua).$tfield = val;
                            return 0;
                        }
                    $endif
                $endforeach

                $foreach $tmethod : $Target::methods:
                    $if $reflect($Target.$eval($tmethod)).has_tag("luau_set"):
                        if (key == @tag_name($reflect($Target.$eval($tmethod)).get_tag("luau_set"), $tmethod))
                        {
                            @call_setter_resolved(lua, self, &$Target.$eval($tmethod));
                            return 0;
                        }
                    $endif
                $endforeach
            $endif

            $foreach $rfield : $Type::members:
                $if $rfield.has_tag("luau_ro"):
                    if (key == @tag_name($rfield.get_tag("luau_ro"), $rfield.name))
                    {
                        lua.raisef("%s field '%s' is read-only", $Type::name, raw_key);
                    }
                $endif
            $endforeach

            $foreach $rmethod : $Type::methods:
                $if $reflect($Type.$eval($rmethod)).has_tag("luau_get"):
                    if (key == @tag_name($reflect($Type.$eval($rmethod)).get_tag("luau_get"), $rmethod))
                    {
                        lua.raisef("%s field '%s' is read-only", $Type::name, raw_key);
                    }
                $endif
            $endforeach

            $if $defined(($Type*){}.resolve):
                var $Target = $Typefrom($Typefrom($Typeof(&$Type.resolve)::returns)::inner);
                $foreach $rtfield : $Target::members:
                    $if $rtfield.has_tag("luau_ro"):
                        if (key == @tag_name($rtfield.get_tag("luau_ro"), $rtfield.name))
                        {
                            lua.raisef("%s field '%s' is read-only", $Type::name, raw_key);
                        }
                    $endif
                $endforeach

                $foreach $rtmethod : $Target::methods:
                    $if $reflect($Target.$eval($rtmethod)).has_tag("luau_get"):
                        if (key == @tag_name($reflect($Target.$eval($rtmethod)).get_tag("luau_get"), $rtmethod))
                        {
                            lua.raisef("%s field '%s' is read-only", $Type::name, raw_key);
                        }
                    $endif
                $endforeach
            $endif
        }

        $if $defined(($Type*){}.luau_newindex):
            (void)@push_return(lua, $Typefrom($Typeof(&$Type.luau_newindex)::returns), self.luau_newindex(lua));
            return 0;
        $else
            if (raw_key)
            {
                lua.raisef("unknown %s field '%s'", $Type::name, raw_key);
            }
            lua.raisef("cannot assign field on %s", $Type::name);
        $endif
    };
}

<* Register a userdata metatable, fields, getters, setters, methods and metamethods via reflection. *>
macro void Lua.register_type(&self, $Type, int context = 0)
{
    if (context)
    {
        context = self.absolute(context);
    }

    var $has_methods = false;
    var $has_getters = $defined(($Type*){}.luau_index);
    var $has_setters = $defined(($Type*){}.luau_newindex);

    $foreach $field : $Type::members:
        $if $field.has_tag("luau_field") || $field.has_tag("luau_ro"):
            $has_getters = true;
            $has_setters = true;
        $endif
    $endforeach

    $foreach $method : $Type::methods:
        $if $reflect($Type.$eval($method)).has_tag("luau_method") || $reflect($Type.$eval($method)).has_tag("luau_raw"):
            $has_methods = true;
        $endif
        $if $reflect($Type.$eval($method)).has_tag("luau_get"):
            $has_getters = true;
            $has_setters = true;
        $endif
        $if $reflect($Type.$eval($method)).has_tag("luau_set"):
            $has_setters = true;
        $endif
    $endforeach

    $if $defined(($Type*){}.resolve):
        var $Target = $Typefrom($Typefrom($Typeof(&$Type.resolve)::returns)::inner);
        $foreach $tfield : $Target::members:
            $if $tfield.has_tag("luau_field") || $tfield.has_tag("luau_ro"):
                $has_getters = true;
                $has_setters = true;
            $endif
        $endforeach

        $foreach $tmethod : $Target::methods:
            $if $reflect($Target.$eval($tmethod)).has_tag("luau_method") || $reflect($Target.$eval($tmethod)).has_tag("luau_raw"):
                $has_methods = true;
            $endif
            $if $reflect($Target.$eval($tmethod)).has_tag("luau_get"):
                $has_getters = true;
                $has_setters = true;
            $endif
            $if $reflect($Target.$eval($tmethod)).has_tag("luau_set"):
                $has_setters = true;
            $endif
        $endforeach
    $endif

    self.create_metatable($Type::get_tag("luau"));

    $if $defined(($Type*){}.resolve):
        var $Target = $Typefrom($Typefrom($Typeof(&$Type.resolve)::returns)::inner);
        $foreach $tm_method : $Target::methods:
            $if $reflect($Target.$eval($tm_method)).has_tag("luau_meta"):
                self.install_tagged_fn(
                    @tag_name($reflect($Target.$eval($tm_method)).get_tag("luau_meta"), $tm_method),
                    wrap_resolved($Type, &$Target.$eval($tm_method)),
                    context
                );
            $endif
            $if $reflect($Target.$eval($tm_method)).has_tag("luau_meta_raw"):
                self.install_tagged_fn(
                    @tag_name($reflect($Target.$eval($tm_method)).get_tag("luau_meta_raw"), $tm_method),
                    wrap_resolved_raw($Type, &$Target.$eval($tm_method)),
                    context
                );
            $endif
        $endforeach
    $endif

    $foreach $m_method : $Type::methods:
        $if $reflect($Type.$eval($m_method)).has_tag("luau_meta"):
            self.install_tagged_fn(
                @tag_name($reflect($Type.$eval($m_method)).get_tag("luau_meta"), $m_method),
                luau::wrap(&$Type.$eval($m_method)),
                context
            );
        $endif
        $if $reflect($Type.$eval($m_method)).has_tag("luau_meta_raw"):
            self.install_tagged_fn(
                @tag_name($reflect($Type.$eval($m_method)).get_tag("luau_meta_raw"), $m_method),
                wrap_raw_method($Type, &$Type.$eval($m_method)),
                context
            );
        $endif
    $endforeach

    $if $has_methods:
        self.create_table();
        $if $defined(($Type*){}.resolve):
            var $Target = $Typefrom($Typefrom($Typeof(&$Type.resolve)::returns)::inner);
            $foreach $tinst_method : $Target::methods:
                $if $reflect($Target.$eval($tinst_method)).has_tag("luau_method"):
                    self.install_tagged_fn(
                        @tag_name($reflect($Target.$eval($tinst_method)).get_tag("luau_method"), $tinst_method),
                        wrap_resolved($Type, &$Target.$eval($tinst_method)),
                        context
                    );
                $endif
                $if $reflect($Target.$eval($tinst_method)).has_tag("luau_raw"):
                    self.install_tagged_fn(
                        @tag_name($reflect($Target.$eval($tinst_method)).get_tag("luau_raw"), $tinst_method),
                        wrap_resolved_raw($Type, &$Target.$eval($tinst_method)),
                        context
                    );
                $endif
            $endforeach
        $endif

        $foreach $inst_method : $Type::methods:
            $if $reflect($Type.$eval($inst_method)).has_tag("luau_method"):
                self.install_tagged_fn(
                    @tag_name($reflect($Type.$eval($inst_method)).get_tag("luau_method"), $inst_method),
                    luau::wrap(&$Type.$eval($inst_method)),
                    context
                );
            $endif
            $if $reflect($Type.$eval($inst_method)).has_tag("luau_raw"):
                self.install_tagged_fn(
                    @tag_name($reflect($Type.$eval($inst_method)).get_tag("luau_raw"), $inst_method),
                    wrap_raw_method($Type, &$Type.$eval($inst_method)),
                    context
                );
            $endif
        $endforeach
    $endif

    $if $has_getters:
        if (context)
        {
            self.duplicate(context);
        }
        else
        {
            self.push_nil();
        }
        $if $has_methods:
            self.duplicate(-2);
        $else
            self.push_nil();
        $endif
        self.create_c_function("__index", make_index($Type, $has_methods), 2);
        $if $has_methods:
            self.set_field(-3, "__index");
            self.pop();
        $else
            self.set_field(-2, "__index");
        $endif
    $else
        $if $has_methods:
            self.set_field(-2, "__index");
        $endif
    $endif

    $if $has_setters:
        if (context)
        {
            self.duplicate(context);
        }
        else
        {
            self.push_nil();
        }
        self.create_c_function("__newindex", make_newindex($Type), 1);
        self.set_field(-2, "__newindex");
    $endif

    self.pop();
}
