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
    $switch:
        $case $Type::kind != STRUCT &&& !(is_stateless($Type) && is_singleton($Type)):
            return $Type::name +++ " must be a struct or a Stateless singleton";
        $case (int)is_component($Type) + (int)is_resource($Type) + (int)is_value($Type) + (int)is_singleton($Type) != 1:
            return $Type::name +++ " must have exactly one of @Component, @Resource, @Value or @Singleton";
        $case !valid_name(type_name($Type)):
            return $Type::name +++ " must have a non-empty public name without NUL bytes";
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
        $switch:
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
    var $constructor = false;
    var $destructor = false;
    $foreach $i, $key : $Type::methods:
        var $method = reflect_method($Type, $key);
        var $path = $Type::name +++ "." +++ $key +++ ": ";
        var $init = $method.has_tag("glint_constructor");
        var $destroy = $method.has_tag("glint_destructor");
        $if $init || $destroy:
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
    $if is_singleton($Type) && !is_stateless($Type) && !$constructor:
        return $Type::name +++ " requires a @Constructor";
    $endif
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
    $switch:
        $case (int)$method.has_tag("glint_method") + (int)$method.has_tag("glint_get") + (int)$method.has_tag("glint_set") > 1:
            return "use only one of @Method, @Get or @Set";
        $case !is_visible($method) || is_readonly($method):
            return "exposed methods cannot use @Ignore or @ReadOnly";
        $case $kind != MethodKind.METHOD && $method.has_tag("glint_name"):
            return "specify the property name in @Get or @Set instead of @Name";
        $case !valid_name(method_name($method)):
            return "expected a non-empty public name without NUL bytes";
        $case !$defined($method.type) ||| $method.type.kind != FUNC:
            return "expected a function";
        $default:
            return check_signature($Type, $Typefrom($method.type), $kind);
    $endswitch
}

macro check_signature($Type, $Fn, $kind) @local
{
    $if $Fn::params.len == 0 ||| ($Fn::params[0].type != $Type::typeid && $Fn::params[0].type != $Type*::typeid):
        return "expected a self or &self receiver";
    $else
        var $pointer = $Fn::params[0].type == $Type*::typeid;
        var $Return = $Typefrom($Fn::returns);
        $switch:
            $case $kind == MethodKind.GETTER && ($Fn::params.len != 1 || $Return == void):
                return "@Get expects only a receiver and must return a value";
            $case $kind == MethodKind.SETTER && (!$pointer || $Fn::params.len != 2 || $Return != void):
                return "@Set expects &self, one value and a void return";
            $default:
                $foreach $i, $param : $Fn::params:
                    $if $i > 0:
                        var $problem = check_data_type($Typefrom($param.type), false, "parameter '" +++ $param.name +++ "'");
                        $if $problem != "":
                            return $problem;
                        $endif
                    $endif
                $endforeach
                // The generated wrapper verifies that fluent methods return the receiver.
                $if $Return == void || ($kind == MethodKind.METHOD && (fallible_void($Return) || ($pointer && $Return == $Type*))):
                    return "";
                $else
                    return check_data_type($Return, false, "return");
                $endif
        $endswitch
    $endif
}

macro check_method_name($Type, $method, $index) @local
{
    var $name = method_name($method);
    var $kind = method_kind($method);
    $if !is_singleton($Type):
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
            $if $prior != MethodKind.HIDDEN &&& valid_name(method_name($other)) &&& method_name($other) == $name:
                $if $prior == $kind || $prior == MethodKind.METHOD || $kind == MethodKind.METHOD:
                    return "duplicate public name '" +++ $name +++ "' already used by " +++ $key;
                $else
                    var $Get = $Typefrom($kind == MethodKind.GETTER ? $method.type : $other.type);
                    var $Set = $Typefrom($kind == MethodKind.SETTER ? $method.type : $other.type);
                    $if $Set::params.len == 2 &&& $Get::returns != $Set::params[1].type:
                        return "getter and setter types differ for '" +++ $name +++ "'";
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

macro valid_name($name) @local
{
    $if $Typeof($name) != String ||| $name == "":
        return false;
    $endif
    // The C registry would otherwise truncate names and alias distinct declarations.
    $foreach $byte : $name:
        $if !$byte:
            return false;
        $endif
    $endforeach
    return true;
}
