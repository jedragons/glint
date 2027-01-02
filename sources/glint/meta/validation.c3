module glint::meta;
import glint::ecs;

<* Validate a reflected type, its fields and its public methods at the registration site. *>
macro void validate($Type)
{
    var $message = validation_error($Type);
    $if $message != "":
        $error $message;
    $endif
}

<* Return the first diagnostic, or an empty string for a valid declaration. *>
macro validation_error($Type) => check_declaration($Type, true);

macro check_declaration($Type, $include_methods) @local
{
    $foreach $op : OperatorKind::values:
        $if $op != OperatorKind.NONE &&& $Type::has_tag($op.tag):
            return $Type::name +++ ": arithmetic roles require an instance method";
        $endif
    $endforeach
    $switch:
        $case $Type::kind != STRUCT &&& !(is_stateless($Type) && is_singleton($Type)):
            return $Type::name +++ " must be a struct or a Stateless singleton";
        $case (int)is_component($Type) + (int)is_resource($Type) + (int)is_value($Type) +
            (int)is_singleton($Type) + (int)is_object($Type) + (int)is_handle($Type) != 1:
            return $Type::name +++ " must have exactly one of @Component, @Resource, @Value, " +++
                "@Singleton, @Object or @Handle";
        $case !valid_name(type_name($Type)):
            return $Type::name +++ " must have a non-empty public name without NUL bytes";
        $case $Type::has_tag("glint_nil_on"):
            return $Type::name +++ ": @NilOn requires a fallible value result";
        $case $Type::has_tag("glint_on_attach") || $Type::has_tag("glint_on_detach"):
            return $Type::name +++ ": component hooks require an instance method";
        $case is_object($Type) || is_handle($Type):
            return check_methods($Type);
        $case is_singleton($Type):
            $if !valid_path(type_name($Type)):
                return $Type::name +++ " expects a dot-separated singleton name, e.g. glint.audio";
            $endif
            return check_methods($Type);
        $default:
            var $fields = check_fields($Type, $include_methods);
            $if $fields != "" || !$include_methods:
                return $fields;
            $else
                return check_methods($Type);
            $endif
    $endswitch
}

macro check_fields($Type, $include_methods) @local
{
    $foreach $i, $field : $Type::members:
        var $path = $Type::name +++ "." +++ $field.name;
        $if $field.has_tag("glint_view"):
            $if !is_component($Type) ||| !is_visible($field) ||| is_readonly($field) |||
                !is_value($Typefrom($field.type)):
                return $path +++ ": @View requires a writable @Value field on a component";
            $endif
        $endif
        $switch:
            $case $field.has_tag("glint_on_attach") || $field.has_tag("glint_on_detach"):
                return $path +++ ": component hooks require an instance method";
            $case $field.has_tag("glint_nil_on"):
                return $path +++ ": @NilOn requires a fallible value result";
            $case operator_kind($field) != OperatorKind.NONE:
                return $path +++ ": arithmetic roles require an instance method";
            $case !is_visible($field):
                $if is_readonly($field) || $field.has_tag("glint_name"):
                    return $path +++ ": @Ignore cannot be combined with @ReadOnly or @Name";
                $endif
            $case !valid_name(field_name($field)):
                return $path +++ " must have a non-empty public name without NUL bytes";
            $default:
                var $name = field_name($field);
                $foreach $j, $other : $Type::members:
                    $if $j < $i &&& is_visible($other) &&& valid_name(field_name($other)) &&& field_name($other) == $name:
                        return $path +++ ": duplicate public name '" +++ $name +++ "' already used by " +++ $other.name;
                    $endif
                $endforeach
                var $error_text = check_data_type($Typefrom($field.type), $include_methods, "field");
                $if $error_text != "":
                    return $path +++ ": " +++ $error_text;
                $endif
        $endswitch
    $endforeach
    return "";
}

macro check_methods($Type) @local
{
    var $ctor_error = check_constructors($Type);
    $if $ctor_error != "":
        return $ctor_error;
    $endif
    var $constructor = false;
    var $destructor = false;
    var $alive = false;
    var $retain = false;
    var $attached = false;
    var $detached = false;
    $foreach $i, $key : $Type::methods:
        var $method = reflect_method($Type, $key);
        var $path = $Type::name +++ "." +++ $key +++ ": ";
        var $init = $method.has_tag("glint_constructor");
        var $destroy = $method.has_tag("glint_destructor");
        var $check = $method.has_tag("glint_alive");
        var $copy = $method.has_tag("glint_retain");
        var $attach = $method.has_tag("glint_on_attach");
        var $detach = $method.has_tag("glint_on_detach");
        $if $attach || $detach:
            $if ($attach && $attached) || ($detach && $detached):
                return $path +++ "duplicate component lifecycle hook";
            $endif
            $if !is_component($Type) || ($attach && $detach) || $check || $copy || $destroy || $init ||
                $method.has_tag("glint_default_constructor") || $method.has_tag("glint_name") ||
                !is_visible($method) || is_readonly($method) || method_kind($method) != MethodKind.HIDDEN:
                return $path +++ "expected a private lifecycle role on a @Component";
            $endif
            $if !$defined($method.type) ||| $method.type.kind != FUNC:
                return $path +++ "component hooks require an instance method";
            $endif
            var $Fn = $Typefrom($method.type);
            $if $Fn::params.len != 2 ||| $Fn::params[0].type != $Type*::typeid |||
                $Fn::params[1].type != Entity::typeid:
                return $path +++ "component hooks expect (&self, Entity)";
            $endif
            $if $Fn::returns != void::typeid && (!$attach || !fallible_void($Typefrom($Fn::returns))):
                return $path +++ "@OnAttach returns void or void? and @OnDetach returns void";
            $endif
            $attached = $attached || $attach;
            $detached = $detached || $detach;
        $endif
        $if $check || $copy || ($destroy && !is_singleton($Type)):
            $if (!is_resource($Type) && !is_component($Type) && !(is_handle($Type) && $check)) ||
                ($copy && !is_component($Type)) ||
                (int)$check + (int)$copy + (int)$destroy != 1 || $init || $method.has_tag("glint_default_constructor") ||
                $method.has_tag("glint_name") || method_kind($method) != MethodKind.HIDDEN:
                return $path +++ "invalid handle lifecycle role";
            $endif
            $if ($alive && $check) || ($retain && $copy) || ($destructor && $destroy):
                return $path +++ "duplicate handle lifecycle hook";
            $endif
            var $Fn = $Typefrom($method.type);
            $if $Fn::params.len != 1 |||
                ($Fn::params[0].type != $Type*::typeid &&
                    !(is_handle($Type) && $Fn::params[0].type == $Type::typeid)) |||
                ($check ? $Fn::returns != bool::typeid : $Fn::returns != void::typeid):
                $if is_handle($Type):
                    return $path +++ "@Handle requires a bool @Alive with self or &self";
                $else
                    return $path +++ "expected &self and a bool for @Alive or void for @Retain and @Destructor";
                $endif
            $endif
            $alive = $alive || $check;
            $retain = $retain || $copy;
            $destructor = $destructor || $destroy;
            $destroy = false;
        $endif
        $if $method.has_tag("glint_zero_defaults"):
            return $path +++ "@ZeroDefaults requires a static function";
        $endif
        $if $method.has_tag("glint_nil_on") && method_kind($method) == MethodKind.HIDDEN:
            return $path +++ "@NilOn requires an exposed method or getter";
        $endif
        $if ($init || $destroy) && initializer_kind($Type, $method) == ConstructorKind.NONE:
            $if ($init && $constructor) || ($destroy && $destructor):
                return $path +++ "duplicate singleton lifecycle hook";
            $endif
            var $problem = check_hook($Type, $method, $init, $destroy);
            $if $problem != "":
                return $path +++ $problem;
            $endif
            $constructor = $constructor || $init;
            $destructor = $destructor || $destroy;
        $endif
        $if method_kind($method) != MethodKind.HIDDEN:
            var $problem = check_method($Type, $method);
            $if $problem != "":
                return $path +++ $problem;
            $else
                var $collision = check_method_name($Type, $method, $i);
                $if $collision != "":
                    return $path +++ $collision;
                $endif
            $endif
        $endif
    $endforeach
    $if is_handle($Type) && !$alive:
        return $Type::name +++ ": @Handle requires @Alive";
    $endif
    $if is_component($Type) && $retain != $destructor:
        return $Type::name +++ ": owning components require both @Retain and @Destructor";
    $endif
    $if is_singleton($Type) && !is_stateless($Type) && !$constructor:
        return $Type::name +++ " requires a @Constructor";
    $endif
    return check_statics($Type);
}

macro check_constructors($Type) @local
{
    var $general = $Type::has_tag("glint_field_constructor");
    var $default_init = $Type::has_tag("glint_default_constructor");
    $if $Type::has_tag("glint_constructor"):
        return $Type::name +++ ": @Constructor requires an initializer";
    $endif
    $if ($general || $default_init) && !is_value($Type) && !is_component($Type):
        return $Type::name +++ ": constructors require @Value or @Component";
    $endif
    $if $general && $Type::kind == STRUCT:
        var $visible = false;
        $foreach $field : $Type::members:
            $if is_visible($field):
                $visible = true;
            $endif
        $endforeach
        $if !$visible:
            return $Type::name +++ ": @FieldConstructor requires at least one visible field";
        $endif
    $endif
    $foreach $key : $Type::methods:
        var $method = reflect_method($Type, $key);
        var $path = $Type::name +++ "." +++ $key +++ ": ";
        var $kind = initializer_kind($Type, $method);
        $if $method.has_tag("glint_field_constructor"):
            return $path +++ "@FieldConstructor belongs on the type";
        $endif
        $if $kind != ConstructorKind.NONE:
            var $is_default = $kind == ConstructorKind.DEFAULT;
            $if $is_default ? $default_init : $general:
                return $path +++ "duplicate constructor role";
            $endif
            $default_init = $default_init || $is_default;
            $general = $general || !$is_default;
            var $error_text = check_initializer($Type, $method, $is_default);
            $if $error_text != "":
                return $path +++ $error_text;
            $endif
        $endif
    $endforeach
    return "";
}

macro check_initializer($Type, $method, $is_default) @local
{
    $switch:
        $case !is_value($Type) && !is_component($Type):
            return "constructors require @Value or @Component";
        $case ($is_default && $method.has_tag("glint_constructor")) || $method.has_tag("glint_destructor") ||
              $method.has_tag("glint_name") || method_kind($method) != MethodKind.HIDDEN ||
              !is_visible($method) || is_readonly($method):
            return "initializers cannot be renamed or have other roles";
        $case !$defined($method.type) ||| $method.type.kind != FUNC:
            return "expected a function";
        $default:
            var $Fn = $Typefrom($method.type);
            var $Return = $Typefrom($Fn::returns);
            $if !$Fn::params.len ||| $Fn::params[0].type != $Type*::typeid |||
                ($Return != void && !fallible_void($Return)):
                return "initializer requires &self and returns void or void?";
            $else
                $if $is_default != ($Fn::params.len == 1):
                    return "use @DefaultConstructor for zero arguments and @Constructor for one or more";
                $endif
                return check_signature($Type, $method, MethodKind.METHOD);
            $endif
    $endswitch
}

macro check_statics($Type) @local
{
    String[] $names = {};
    var $entries = statics_of($Type);
    $foreach $entry : $entries:
        var $method = $entry[0];
        var $path = $Type::name +++ "." +++ $method.name +++ ": ";
        var $name = field_name($method);
        $switch:
            $case is_singleton($Type):
                return $path +++ "singletons require instance methods";
            $case is_object($Type):
                return $path +++ "objects require instance methods";
            $case method_kind($method) != MethodKind.HIDDEN || $method.has_tag("glint_constructor") ||
                  $method.has_tag("glint_default_constructor") || $method.has_tag("glint_field_constructor") ||
                  $method.has_tag("glint_destructor") || $method.has_tag("glint_retain") ||
                  $method.has_tag("glint_on_attach") || $method.has_tag("glint_on_detach") ||
                  $method.has_tag("glint_alive") || !is_visible($method) || is_readonly($method):
                return $path +++ "static functions cannot have instance roles, @Ignore or @ReadOnly";
            $case !valid_name($name):
                return $path +++ "expected a non-empty public name without NUL bytes";
            $case !$defined($method.type) ||| $method.type.kind != FUNC:
                return $path +++ "expected a function";
            $default:
                $if $name == "new":
                    return $path +++ "'new' is reserved for constructors";
                $endif
                $if is_component($Type) && ($name == "set" || $name == "get" || $name == "has" || $name == "remove"):
                    return $path +++ "reserved component operation '" +++ $name +++ "'";
                $endif
                // Type and instance members live on different tables.
                $if has_name($names, $name):
                    return $path +++ "duplicate static name '" +++ $name +++ "'";
                $endif
                $names +++= { $name };
        $endswitch
        var $problem = check_signature($Type, $method, MethodKind.STATIC);
        $if $problem != "":
            return $path +++ $problem;
        $endif
    $endforeach
    $foreach $entry : constant_entries($Type):
        var $name = $entry[0];
        $switch:
            $case !is_value($Type) ||| $Typeof($entry[1]) != $Type*:
                return $Type::name +++ ": constants require an address of the enclosing @Value";
            $case !valid_name($name) ||| $name == "new" ||| has_name($names, $name):
                return $Type::name +++ ": invalid or duplicate constant name";
        $endswitch
        $names +++= { $name };
    $endforeach
    return "";
}

macro check_hook($Type, $method, $init, $destroy) @local
{
    $switch:
        $case !is_singleton($Type) || is_stateless($Type):
            return "lifecycle hooks require a stateful @Singleton";
        $case ($init && $destroy) || method_kind($method) != MethodKind.HIDDEN || $method.has_tag("glint_name"):
            return "lifecycle hooks cannot have other public roles";
        $case !$defined($method.type) ||| $method.type.kind != FUNC:
            return "expected a function";
        $default:
            var $Fn = $Typefrom($method.type);
            var $Return = $Typefrom($Fn::returns);
            $if !$Fn::params.len ||| $Fn::params[0].type != $Type*::typeid:
                return "lifecycle hooks require &self";
            $endif
            $if $init:
                $if $Fn::params.len != 2 ||| $Fn::params[1].type != World*::typeid ||| ($Return != void && !fallible_void($Return)):
                    return "@Constructor expects (&self, World*) and returns void or void?";
                $endif
            $endif
            $if $destroy && ($Fn::params.len != 1 || $Return != void):
                return "@Destructor expects (&self) and returns void";
            $endif
            return "";
    $endswitch
}

macro check_method($Type, $method) @local
{
    var $kind = method_kind($method);
    var $op = operator_kind($method);
    $switch:
        $case (int)($kind == MethodKind.METHOD) + (int)$method.has_tag("glint_get") +
            (int)$method.has_tag("glint_set") > 1:
            return "use only one of @Method, @Get or @Set";
        $case !is_visible($method) || is_readonly($method):
            return "exposed methods cannot use @Ignore or @ReadOnly";
        $case $kind != MethodKind.METHOD && $method.has_tag("glint_name"):
            return "specify the property name in @Get or @Set instead of @Name";
        $case !valid_name(method_name($method)):
            return "expected a non-empty public name without NUL bytes";
        $case !$defined($method.type) ||| $method.type.kind != FUNC:
            return "expected a function";
        $case $op != OperatorKind.NONE:
            return check_operator($Type, $method, $op);
        $default:
            return check_signature($Type, $method, $kind);
    $endswitch
}

macro check_operator($Type, $method, $op) @local
{
    $if !is_value($Type):
        return "arithmetic operators require @Value";
    $endif
    $foreach $other : OperatorKind::values:
        $if $other != OperatorKind.NONE &&& $other != $op &&& $method.has_tag($other.tag):
            return "use only one of @Add, @Sub, @Mul or @Div";
        $endif
    $endforeach
    var $Fn = $Typefrom($method.type);
    $if $Fn::params.len != 2 ||| $Fn::params[0].type != $Type::typeid |||
        $Fn::params[1].type != $Type::typeid ||| $Fn::returns != $Type::typeid:
        return "arithmetic operators expect (self, " +++ $Type::name +++ ") and return " +++ $Type::name;
    $endif
    return check_signature($Type, $method, MethodKind.METHOD);
}

macro check_signature($Type, $method, $kind) @local
{
    var $Fn = $Typefrom($method.type);
    var $Return = $Typefrom($Fn::returns);
    var $Value = $Typefrom(result_type($Return));
    $if $method.has_tag("glint_nil_on"):
        $if $Return::kind != OPTIONAL || $Value == void:
            return "@NilOn requires a fallible value result";
        $endif
        $if $Typeof($method.get_tag("glint_nil_on")) != fault:
            return "@NilOn expects a fault";
        $endif
    $endif
    $if $kind != MethodKind.STATIC:
        $if !$Fn::params.len ||| ($Fn::params[0].type != $Type::typeid && $Fn::params[0].type != $Type*::typeid):
            return "expected a self or &self receiver";
        $endif
        var $pointer = $Fn::params[0].type == $Type*::typeid;
        $switch:
            // Initializers also use this signature check but have no public method role.
            $case $pointer && is_value($Type) && method_kind($method) == MethodKind.METHOD:
                return "@Value methods require a by-value receiver";
            $case !$pointer && is_object($Type):
                return "@Object methods require &self";
            $case $kind == MethodKind.GETTER && ($Fn::params.len != 1 || $Value == void):
                return "@Get expects only a receiver and must return a value";
            $case $kind == MethodKind.SETTER && (!$pointer || $Fn::params.len != 2 || $Value != void):
                return "@Set expects &self, one value and a void or void? return";
        $endswitch
    $endif
    var $optional = false;
    $foreach $i, $param : $Fn::params:
        $if $i >= first_argument($kind):
            var $Arg = $Typefrom($param.type);
            $switch:
                $case $Arg == CallContext:
                    $if $i != first_argument($kind) ||| ($kind != MethodKind.STATIC && $kind != MethodKind.METHOD) |||
                        initializer_kind($Type, $method) != ConstructorKind.NONE:
                        return "CallContext must precede public arguments on a method or static";
                    $endif
                $case is_optional($Arg):
                    $if $kind != MethodKind.METHOD && $kind != MethodKind.STATIC && $kind != MethodKind.SETTER ||
                        initializer_kind($Type, $method) != ConstructorKind.NONE || $method.has_tag("glint_zero_defaults"):
                        return "optional arguments require an ordinary method, static or setter";
                    $endif
                    $optional = true;
                    var $problem = check_data_type($Typefrom($Arg::members[0].type), false, "optional argument");
                    $if $problem != "":
                        return $problem;
                    $endif
                $case $optional:
                    return "required parameter after optional argument";
                $case $method.has_tag("glint_zero_defaults") &&&
                    ($Arg == ZString || is_component($Arg) || is_resource($Arg) || is_handle($Arg)):
                    return "@ZeroDefaults cannot supply a null string or handle";
                $default:
                    var $problem = check_data_type($Arg, false, "parameter '" +++ $param.name +++ "'");
                    $if $problem != "":
                        return $problem;
                    $endif
            $endswitch
        $endif
    $endforeach
    $switch:
        $case $Value == void:
            return "";
        // Only a pointer receiver can return itself. The wrapper verifies its identity.
        $case $kind == MethodKind.METHOD &&& $Fn::params[0].type == $Type*::typeid &&& $Return == $Type*:
            return "";
        $case $kind == MethodKind.GETTER &&& is_singleton($Type) &&& !is_stateless($Type) &&&
            $Fn::params[0].type == $Type*::typeid &&& is_object_pointer($Return):
            return check_declaration($Typefrom($Return::inner), true);
        $default:
            return check_data_type($Value, false, "return");
    $endswitch
}

macro check_method_name($Type, $method, $index) @local
{
    var $name = method_name($method);
    var $kind = method_kind($method);
    var $op = operator_kind($method);
    $if is_handle($Type) && $name == "valid":
        return "'valid' is reserved for @Alive";
    $endif
    $if !is_singleton($Type) && !is_object($Type) && !is_handle($Type):
        $foreach $field : $Type::members:
            $if is_visible($field) &&& field_name($field) == $name:
                return "public name '" +++ $name +++ "' already used by field " +++ $field.name;
            $endif
        $endforeach
    $endif
    $foreach $j, $key : $Type::methods:
        $if $j < $index:
            var $other = reflect_method($Type, $key);
            var $prior = method_kind($other);
            $if $op != OperatorKind.NONE &&& operator_kind($other) == $op:
                return "duplicate arithmetic operator already used by " +++ $key;
            $endif
            $if $prior != MethodKind.HIDDEN &&& valid_name(method_name($other)) &&& method_name($other) == $name:
                $if $prior == $kind || $prior == MethodKind.METHOD || $kind == MethodKind.METHOD:
                    return "duplicate public name '" +++ $name +++ "' already used by " +++ $key;
                $else
                    var $Get = $Typefrom($kind == MethodKind.GETTER ? $method.type : $other.type);
                    var $Set = $Typefrom($kind == MethodKind.SETTER ? $method.type : $other.type);
                    $if $Set::params.len == 2:
                        var $Input = $Typefrom($Set::params[1].type);
                        $if is_optional($Input):
                            $Input = $Typefrom($Input::members[0].type);
                        $endif
                        $if result_type($Typefrom($Get::returns)) != $Input:
                            return "getter and setter types differ for '" +++ $name +++ "'";
                        $endif
                    $endif
                $endif
            $endif
        $endif
    $endforeach
    return "";
}

// Method signatures may refer back to the receiver. Follow only by-value fields in that case.
macro check_data_type($Field, $include_methods, $role) @local
{
    $switch:
        $case is_scalar($Field): return "";
        $case $role != "field" && ($Field == String || $Field == ZString):
            return "";
        $case $role != "field" &&& $Field::kind == STRUCT &&&
            (is_resource($Field) || is_component($Field) || is_handle($Field)):
            // Arguments are borrowed. Only owning results transfer a reference.
            return "";
        $case $Field::kind == STRUCT &&& is_value($Field):
            return check_declaration($Field, $include_methods);
        $default:
            $if $role == "field":
                return "unsupported field type " +++ $Field::name +++ "; use @Ignore to hide it";
            $else
                return "unsupported " +++ $role +++ " type " +++ $Field::name;
            $endif
    $endswitch
}

macro is_scalar($Field) @local
{
    return $Field::kind == BOOL || $Field::kind == SIGNED_INT || $Field::kind == UNSIGNED_INT ||
        $Field::kind == FLOAT || $Field::kind == ENUM;
}

macro valid_path($name) @local
{
    var $empty = true;
    $foreach $byte : $name:
        $if ($byte == '.' && $empty) || $byte == '/' || $byte == '\\' || $byte == ':':
            return false;
        $endif
        $empty = $byte == '.';
    $endforeach
    return !$empty;
}

macro has_name($names, $name) @local
{
    $foreach $other : $names:
        $if $other == $name:
            return true;
        $endif
    $endforeach
    return false;
}

macro valid_name($name) @local
{
    $if $Typeof($name) != String ||| $name == "":
        return false;
    $else
        // The C registry would otherwise truncate names and alias distinct declarations.
        $foreach $byte : $name:
            $if !$byte:
                return false;
            $endif
        $endforeach
        return true;
    $endif
}
