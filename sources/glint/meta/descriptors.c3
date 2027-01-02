module glint::meta;
import glint::ecs;

// Keep in sync with meta.h. Each slice maps to a pointer and a native-sized count.
struct TypeDesc
{
    ZString name;
    Kind kind;
    usz size, alignment;
    Field[] fields;
    Method[] methods;
    ZString[] enum_names;
    Constant[] constants;
    AliveFn alive;
    LifetimeFn retain;
    LifetimeFn destroy;
    WorldCheck matches_world;
    AttachFn on_attach;
    DetachFn on_detach;
}

alias AliveFn = fn bool(void* data);
alias LifetimeFn = fn void(void* data);
alias WorldCheck = fn bool(void* data, World* world);
alias AttachFn = fn bool(void* data, Entity entity);
alias DetachFn = fn void(void* data, Entity entity);

struct Constant
{
    ZString name;
    void* data;
}

enum Kind : uint
{
    BOOL,
    SIGNED_INT,
    UNSIGNED_INT,
    FLOAT,
    ENUM,
    VALUE,
    COMPONENT,
    RESOURCE,
    SINGLETON,
    CONTEXT,
    STRING,
    ZSTRING,
    OBJECT,
    HANDLE,
}

struct Field
{
    ZString name;
    TypeDesc* type;
    usz offset;
    bool readonly;
    bool view;
}

struct Method
{
    ZString name;
    MethodKind kind;
    ConstructorKind constructor;
    OperatorKind operator_kind;
    Parameter[] parameters;
    TypeDesc* result;
    bool pointer_receiver;
    bool returns_self;
    bool fallible;
    bool nullable;
    bool zero_defaults;
    InvokeFn invoke;
}

struct Parameter
{
    ZString name;
    TypeDesc* type;
    bool optional;
}

<* Borrow the static, read-only descriptor of a reflected declaration or scalar. *>
macro TypeDesc* describe($Type) => &schema::DESC{$Type};

fn bool TypeDesc.instance_only(&self)
{
    if (self.kind != HANDLE)
    {
        return self.kind == OBJECT;
    }
    foreach (&method : self.methods)
    {
        if (method.kind == STATIC)
        {
            return false;
        }
    }
    return true;
}

fn Field* TypeDesc.field(&self, ZString name) @export("gmeta_TypeDesc_field")
{
    if (!self || !name)
    {
        return null;
    }

    foreach (&entry : self.fields)
    {
        if (entry.name == name)
        {
            return entry;
        }
    }

    return null;
}

fn Method* TypeDesc.method(&self, ZString name, MethodKind kind) @export("gmeta_TypeDesc_method")
{
    if (!self || !name)
    {
        return null;
    }

    foreach (&entry : self.methods)
    {
        if (entry.kind == kind && entry.name == name)
        {
            return entry;
        }
    }

    return null;
}

fn Method* TypeDesc.constructor(&self, ConstructorKind role) @export("gmeta_TypeDesc_constructor")
{
    if (!self || role == NONE)
    {
        return null;
    }

    foreach (&entry : self.methods)
    {
        if (entry.constructor == role)
        {
            return entry;
        }
    }

    return null;
}

// One constant per native type. References in method signatures take its
// address, so e.g. Point.plus(Point) -> Point never expands recursively.
module glint::meta::schema <Native>;
import glint::ecs, glint::meta;

const TypeDesc DESC = build(Native);

macro TypeDesc build($Type) @local
{
    $switch:
        $case $Type == CallContext || $Type == String || $Type == ZString:
            return {
                .name = $Type::name,
                .kind = ($Type == CallContext) ? Kind.CONTEXT : (($Type == String) ? Kind.STRING : Kind.ZSTRING),
                .size = $Type::size, .alignment = $Type::alignment,
            };
        $case meta::is_singleton($Type) || meta::is_object($Type):
            meta::validate($Type);
            return {
                .name = meta::type_name($Type), .kind = meta::is_object($Type) ? Kind.OBJECT : Kind.SINGLETON,
                .size = $Type::size, .alignment = $Type::alignment,
                .methods = methods_of($Type),
            };
        $case meta::is_handle($Type):
            meta::validate($Type);
            return {
                .name = meta::type_name($Type), .kind = Kind.HANDLE,
                .size = $Type::size, .alignment = $Type::alignment,
                .methods = methods_of($Type), .alive = alive_of($Type),
                .matches_world = world_check_of($Type),
            };
        $case $Type::kind == STRUCT:
            meta::validate($Type);
            return {
                .name = meta::type_name($Type), .kind = kind_of($Type),
                .size = $Type::size, .alignment = $Type::alignment,
                .fields = fields_of($Type), .methods = methods_of($Type),
                .constants = constants_of($Type),
                .alive = alive_of($Type),
                .retain = lifetime_of($Type, "glint_retain"),
                .destroy = lifetime_of($Type, "glint_destructor"),
                .on_attach = attach_of($Type),
                .on_detach = detach_of($Type),
            };
        $default:
            return {
                .name = $Type::name, .kind = kind_of($Type),
                .size = $Type::size, .alignment = $Type::alignment,
                .enum_names = enum_names_of($Type),
            };
    $endswitch
}

// Compare the world pointers before a validator can dereference a foreign owner.
macro WorldCheck world_check_of($Type) @local
{
    return fn bool(void* data, World* world)
    {
        $foreach $field : $Type::members:
            $if $field.type == World*::typeid:
                if (!world || (($Type*)data).$field != world)
                {
                    return false;
                }
            $endif
        $endforeach
        return true;
    };
}

macro AliveFn alive_of($Type) @local
{
    $foreach $name : $Type::methods:
        $if meta::reflect_method($Type, $name).has_tag("glint_alive"):
            return fn bool(void* data) => (($Type*)data).$eval($name)();
        $endif
    $endforeach
    return null;
}

macro LifetimeFn lifetime_of($Type, $tag) @local
{
    $foreach $name : $Type::methods:
        $if meta::reflect_method($Type, $name).has_tag($tag):
            return fn void(void* data) => (($Type*)data).$eval($name)();
        $endif
    $endforeach
    return null;
}

macro AttachFn attach_of($Type) @local
{
    $foreach $name : $Type::methods:
        var $method = meta::reflect_method($Type, $name);
        $if $method.has_tag("glint_on_attach"):
            var $Fn = $Typefrom($method.type);
            $if $Fn::returns == void::typeid:
                return fn bool(void* data, Entity entity) {
                    (($Type*)data).$eval($name)(entity);
                    return true;
                };
            $else
                return fn bool(void* data, Entity entity) => @ok((($Type*)data).$eval($name)(entity));
            $endif
        $endif
    $endforeach
    return null;
}

macro DetachFn detach_of($Type) @local
{
    $foreach $name : $Type::methods:
        $if meta::reflect_method($Type, $name).has_tag("glint_on_detach"):
            return fn void(void* data, Entity entity) => (($Type*)data).$eval($name)(entity);
        $endif
    $endforeach
    return null;
}

macro Constant[] constants_of($Type) @local
{
    Constant[] $items = {};
    $foreach $entry : meta::constant_entries($Type):
        $items +++= { (Constant){ $entry[0], $entry[1] } };
    $endforeach
    return $items;
}

macro Field[] fields_of($Type) @local
{
    Field[] $fields = {};
    $foreach $field : $Type::members:
        $if meta::is_visible($field):
            $fields +++= { (Field){
                .name = meta::field_name($field),
                .type = &schema::DESC{$Typefrom($field.type)},
                .offset = $field.offset,
                .readonly = meta::is_readonly($field),
                .view = $field.has_tag("glint_view"),
            } };
        $endif
    $endforeach
    return $fields;
}

macro Method[] methods_of($Type) @local
{
    Method[] $methods = {};
    $if $Type::has_tag("glint_default_constructor"):
        $methods +++= { describe_constructor($Type, ConstructorKind.DEFAULT) };
    $endif
    $if $Type::has_tag("glint_field_constructor"):
        $methods +++= { describe_constructor($Type, ConstructorKind.GENERAL) };
    $endif
    $foreach $key : $Type::methods:
        var $method = meta::reflect_method($Type, $key);
        var $kind = meta::method_kind($method);
        var $role = meta::initializer_kind($Type, $method);
        $if $role != ConstructorKind.NONE:
            $methods +++= { describe_initializer($Type, $role, $method, &$Type.$eval($key)) };
        $endif
        $if $kind != MethodKind.HIDDEN:
            $methods +++= { describe_method($Type, $method, $kind, &$Type.$eval($key)) };
        $endif
        $if meta::is_handle($Type) && $method.has_tag("glint_alive"):
            $methods +++= { (Method){
                .name = "valid", .kind = MethodKind.METHOD, .result = &schema::DESC{bool},
                .pointer_receiver = $Typefrom($method.type)::params[0].type == $Type*::typeid,
                .invoke = meta::wrap_method($Type, $method, &$Type.$eval($key), MethodKind.METHOD),
            } };
        $endif
    $endforeach
    $foreach $entry : meta::statics_of($Type):
        $methods +++= { describe_method($Type, $entry[0], MethodKind.STATIC, $entry[1]) };
    $endforeach
    return $methods;
}

macro Method describe_constructor($Type, $kind) @local
{
    var $params = constructor_parameters($Type, $kind);
    return {
        .name = "new",
        .kind = MethodKind.STATIC,
        .constructor = $kind,
        .parameters = $params,
        .result = &schema::DESC{$Type},
        .invoke = meta::wrap_constructor($Type, $kind, $params.len),
    };
}

macro Parameter[] constructor_parameters($Type, $kind) @local
{
    $switch $kind:
        $case DEFAULT:
            return {};
        $case GENERAL:
            Parameter[] $params = {};
            $foreach $field : $Type::members:
                $if meta::is_visible($field):
                    $params +++= { (Parameter){ meta::field_name($field), &schema::DESC{$Typefrom($field.type)}, false } };
                $endif
            $endforeach
            return $params;
        $default:
            $error "Unsupported constructor role";
    $endswitch
}

macro Method describe_initializer($Type, $role, $method, $func) @local
{
    var $Fn = $Typeof($func);
    return {
        .name = "new", .kind = MethodKind.STATIC, .constructor = $role,
        .parameters = parameters_of($Fn, 1),
        .result = &schema::DESC{$Type},
        .fallible = meta::fallible_void($Typefrom($Fn::returns)),
        .invoke = meta::wrap_initializer($Type, $method, $func),
    };
}

macro Method describe_method($Type, $method, $kind, $func) @local
{
    var $Fn = $Typeof($func);
    var $Return = $Typefrom($Fn::returns);
    return {
        .name = $kind == MethodKind.STATIC ? meta::field_name($method) : meta::method_name($method),
        .kind = $kind,
        .operator_kind = meta::operator_kind($method),
        .parameters = parameters_of($Fn, meta::first_argument($kind)),
        .result = result_of($Type, $Typefrom(meta::result_type($Return))),
        .pointer_receiver = $kind != MethodKind.STATIC &&& $Fn::params[0].type == $Type*::typeid,
        .returns_self = $Return == $Type*,
        .fallible = $Return::kind == OPTIONAL,
        .nullable = $method.has_tag("glint_nil_on"),
        .zero_defaults = $method.has_tag("glint_zero_defaults"),
        .invoke = meta::wrap_method($Type, $method, $func, $kind),
    };
}

macro Parameter[] parameters_of($Fn, $first) @local
{
    Parameter[] $params = {};
    $foreach $i, $param : $Fn::params:
        $if $i >= $first:
            $if meta::is_optional($Typefrom($param.type)):
                var $Inner = $Typefrom($param.type.members[0].type);
                $params +++= { (Parameter){ $param.name, &schema::DESC{$Inner}, true } };
            $else
                $params +++= { (Parameter){ $param.name, &schema::DESC{$Typefrom($param.type)}, false } };
            $endif
        $endif
    $endforeach
    return $params;
}

macro TypeDesc* result_of($Type, $Return) @local
{
    $switch:
        $case $Return == void:
            return null;
        $case $Return == $Type*:
            return &schema::DESC{$Type};
        $case meta::is_object_pointer($Return):
            return &schema::DESC{$Typefrom($Return::inner)};
        $default:
            return &schema::DESC{$Return};
    $endswitch
}

macro ZString[] enum_names_of($Type) @local
{
    ZString[] $names = {};
    $if $Type::kind == ENUM:
        $foreach $name : $Type::names:
            $names +++= { (ZString)$name };
        $endforeach
    $endif
    return $names;
}

macro Kind kind_of($Type) @local
{
    $switch $Type::kind:
        $case BOOL:
            return Kind.BOOL;
        $case SIGNED_INT:
            return Kind.SIGNED_INT;
        $case UNSIGNED_INT:
            return Kind.UNSIGNED_INT;
        $case FLOAT:
            return Kind.FLOAT;
        $case ENUM:
            return Kind.ENUM;
        $case STRUCT:
            $if meta::is_component($Type):
                return Kind.COMPONENT;
            $endif
            $if meta::is_resource($Type):
                return Kind.RESOURCE;
            $endif
            return Kind.VALUE;
        $default:
            $error "Unsupported descriptor type " +++ $Type::name;
    $endswitch
}
