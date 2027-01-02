module glint::meta;
import glint::ecs;

enum MethodKind : uint
{
    HIDDEN,
    METHOD,
    GETTER,
    SETTER,
    STATIC,
}

enum OperatorKind : uint (String tag)
{
    NONE { "" },
    ADD  { "glint_add" },
    SUB  { "glint_sub" },
    MUL  { "glint_mul" },
    DIV  { "glint_div" },
}

enum ConstructorKind : uint
{
    NONE,
    DEFAULT,
    GENERAL,
}

<* Validate the reflected declaration, then register its native layout under the public name. *>
macro Component register_component(World* world, $Type, DestroyFn destroy = null)
{
    return world.@register_component($Type, destroy);
}

<* Extract a validated component name at compile time without emitting runtime metadata. *>
macro component_name($Type)
{
    require_component($Type);
    validate($Type);
    return type_name($Type);
}

macro TypeDesc* component_descriptor($Type)
{
    require_component($Type);
    return describe($Type);
}

macro void require_component($Type) @local
{
    $if !is_component($Type):
        $error $Type::name +++ " must have @Component for typed ECS access";
    $endif
}

macro type_name($Type)
{
    $switch:
        $case is_component($Type): return $Type::get_tag("glint_component");
        $case is_resource($Type): return $Type::get_tag("glint_resource");
        $case is_value($Type): return $Type::get_tag("glint_value");
        $case is_singleton($Type): return $Type::get_tag("glint_singleton");
        $case is_object($Type): return $Type::get_tag("glint_object");
        $case is_handle($Type): return $Type::get_tag("glint_handle");
        $default: $error $Type::name +++ " has no Glint type attribute";
    $endswitch
}

<* Pass a name from $Type::methods. The result also exposes the function signature via .type. *>
macro reflect_method($Type, $name) => $reflect($Type.$eval($name));

<* World-owned singleton initialization is never a public constructor. *>
macro initializer_kind($Type, $method)
{
    $if $method.has_tag("glint_default_constructor"):
        return ConstructorKind.DEFAULT;
    $endif
    $if !is_singleton($Type) && $method.has_tag("glint_constructor"):
        return ConstructorKind.GENERAL;
    $endif
    return ConstructorKind.NONE;
}

<*
 Associate free functions with a type in its declaring module, e.g.
 macro Point.statics(Point* $unused = null) => meta::@statics(point_new, dot);

 Capture both the declaration (names and tags) and the typed address (invocation).
 The schema module need not import the module that defines the functions.
*>
macro @statics(#func, ...)
{
    var $entries = { { $reflect(#func), & #func } };
    $if $vaarg.len:
        $entries +++= @statics(...$vaarg);
    $endif
    return $entries;
}

macro statics_of($Type)
{
    $if $defined($Type.statics()):
        return $Type.statics();
    $else
        return {};
    $endif
}

macro first_argument($kind) => $kind == MethodKind.STATIC ? 0 : 1;

macro is_optional($Type) => $Type::kind == STRUCT &&& $Type::has_tag("glint_optional");

<* Example: macro Tint.constants(Tint* $unused = null) => { { "black", &BLACK } }; *>
macro constant_entries($Type)
{
    $if $defined($Type.constants()):
        return $Type.constants();
    $else
        return {};
    $endif
}

macro method_name($method)
{
    $switch method_kind($method):
        $case METHOD: return field_name($method);
        $case GETTER: return $method.get_tag("glint_get");
        $case SETTER: return $method.get_tag("glint_set");
        $case HIDDEN: return "";
    $endswitch
}

<* Methods are opt-in. A matching getter and setter share one public property. *>
macro method_kind($method)
{
    $switch:
        $case $method.has_tag("glint_method") || operator_kind($method) != OperatorKind.NONE:
            return MethodKind.METHOD;
        $case $method.has_tag("glint_get"):
            return MethodKind.GETTER;
        $case $method.has_tag("glint_set"):
            return MethodKind.SETTER;
        $default:
            return MethodKind.HIDDEN;
    $endswitch
}

macro operator_kind($method)
{
    $foreach $kind : OperatorKind::values:
        $if $kind != OperatorKind.NONE &&& $method.has_tag($kind.tag):
            return $kind;
        $endif
    $endforeach
    return OperatorKind.NONE;
}

macro field_name($field)
{
    $if $field.has_tag("glint_name"):
        return $field.get_tag("glint_name");
    $else
        return $field.name;
    $endif
}

macro is_visible($field)
{
    return !$field.has_tag("glint_ignore");
}

macro is_readonly($field)
{
    return $field.has_tag("glint_readonly");
}

macro is_component($Type)
{
    return $Type::has_tag("glint_component");
}

macro is_resource($Type)
{
    return $Type::has_tag("glint_resource");
}

macro is_value($Type)
{
    return $Type::has_tag("glint_value");
}

macro is_singleton($Type) => $Type::has_tag("glint_singleton");

macro is_object($Type) => $Type::has_tag("glint_object");

macro is_handle($Type) => $Type::has_tag("glint_handle");

macro is_object_pointer($Type) => $Type::kind == POINTER &&& $Type::inner.kind == STRUCT &&&
    is_object($Typefrom($Type::inner));

macro is_stateless($Type) => $Type::kind == TYPEDEF &&& $Type::inner == Stateless::typeid;

macro bool fallible_void($Return) => $Return::kind == OPTIONAL &&& $Return::inner == void;

<* A fallible return uses the same value type and storage as its successful result. *>
macro result_type($Return)
{
    $if $Return::kind == OPTIONAL:
        return $Return::inner;
    $endif
    return $Return::typeid;
}
