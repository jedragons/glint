module glint::meta;
import glint::ecs;

<* Injected before public parameters. Both pointers are borrowed. *>
struct CallContext
{
    World* world;
    void* user;
}

<* A missing or nil trailing argument is distinct from an explicit zero. *>
struct OptionalArg <Type> @tag("glint_optional", true)
{
    Type value;
    bool present;
}

<*
 Borrowed storage for one native value. Strings and handle arguments are
 borrowed for the call. Copy strings before storing them. Returned strings
 must remain readable until the backend copies them. Component and resource
 results transfer one owned reference. @Handle results are non-owning copies.
 An @Object getter writes a borrowed pointer to pointer-sized storage.
 Resolve it again before each use.
*>
struct CallSlot
{
    TypeDesc* type;
    void* data;
    usz size;
    ZString fault_name;
}

enum CallStatus : uint
{
    OK,
    INVALID_METHOD,
    STALE_RECEIVER,
    INVALID_RECEIVER,
    INVALID_ARITY,
    INVALID_ARGUMENT,
    INVALID_RESULT,
    INVALID_SELF,
    CALL_FAILED,
    ABSENT,
}

alias InvokeFn = fn CallStatus(CallSlot receiver, CallSlot* args, usz count, CallSlot* result);

<*
 Generate one checked entry point per exposed method. C3 builds the argument
 struct and expands it into an ordinary native call, including struct returns.
*>
macro InvokeFn wrap_method($Type, $method, $func, $kind)
{
    return fn CallStatus(CallSlot receiver, CallSlot* args, usz count, CallSlot* result)
    {
        var $Fn = $Typeof($func);
        var $Return = $Typefrom($Fn::returns);
        var $Value = $Typefrom(meta::result_type($Return));
        var $first = meta::first_argument($kind);
        $if $kind == MethodKind.STATIC:
            if (receiver.type || receiver.data || receiver.size)
            {
                return INVALID_RECEIVER;
            }
        $else
            if (!matches_slot(receiver, meta::describe($Type)))
            {
                return INVALID_RECEIVER;
            }
        $endif
        if (count != $Fn::params.len - $first)
        {
            return INVALID_ARITY;
        }
        if (count && !args)
        {
            return INVALID_ARGUMENT;
        }

        $switch:
            $case meta::fallible_void($Return):
                if (result && (result.type || result.data || result.size))
                {
                    return INVALID_RESULT;
                }
            $case $Value == void || $Value == $Type*:
                if (result)
                {
                    return INVALID_RESULT;
                }
            $case meta::is_object_pointer($Return):
                if (!result || result.type != meta::describe($Typefrom($Return::inner)) || !result.data ||
                    result.size < void*::size || (uptr)result.data % void*::alignment != 0)
                {
                    return INVALID_RESULT;
                }
            $default:
                if (!result || !matches_slot(*result, meta::describe($Value)))
                {
                    return INVALID_RESULT;
                }
        $endswitch

        $if $Fn::param_struct == void:
            return @finish_call($Type, $method, $Return, receiver, result, $func());
        $else
            $Typefrom($Fn::param_struct) params;
            // Bind members directly so unnamed positional parameters work too.
            $foreach $i, $param : $Typeof(params)::members:
                $switch:
                    $case $i < $first && $param.type == $Type*::typeid:
                        params.$param = ($Type*)receiver.data;
                    $case $i < $first:
                        params.$param = *($Type*)receiver.data;
                    $case meta::is_optional($Typefrom($param.type)):
                        var $Arg = $Typefrom($param.type.members[0].type);
                        CallSlot slot = args[$i - $first];
                        if (slot.type != meta::describe($Arg))
                        {
                            return INVALID_ARGUMENT;
                        }
                        if (slot.data)
                        {
                            if (!matches_slot(slot, meta::describe($Arg)))
                            {
                                return INVALID_ARGUMENT;
                            }
                            params.$param = { *($Arg*)slot.data, true };
                        }
                    $default:
                        var $Arg = $Typefrom($param.type);
                        if (!matches_slot(args[$i - $first], meta::describe($Arg)))
                        {
                            return INVALID_ARGUMENT;
                        }
                        params.$param = *($Arg*)args[$i - $first].data;
                $endswitch
            $endforeach
            return @finish_call($Type, $method, $Return, receiver, result, $func(...params));
        $endif
    };
}

<* Construct locally so a rejected argument leaves the caller's output untouched. *>
macro InvokeFn wrap_constructor($Type, $kind, $arity)
{
    return fn CallStatus(CallSlot receiver, CallSlot* args, usz count, CallSlot* result)
    {
        if (receiver.type || receiver.data || receiver.size)
        {
            return INVALID_RECEIVER;
        }
        if (count != $arity)
        {
            return INVALID_ARITY;
        }
        if (count && !args)
        {
            return INVALID_ARGUMENT;
        }
        if (!result || !matches_slot(*result, meta::describe($Type)))
        {
            return INVALID_RESULT;
        }

        $switch $kind:
            $case DEFAULT:
                $assert $arity == 0;
                *($Type*)result.data = {};
            $case GENERAL:
                $Type value = {};
                var $i = 0;
                $foreach $field : $Type::members:
                    $if meta::is_visible($field):
                        var $Arg = $Typefrom($field.type);
                        if (!matches_slot(args[$i], meta::describe($Arg)))
                        {
                            return INVALID_ARGUMENT;
                        }
                        value.$field = *($Arg*)args[$i].data;
                        $i++;
                    $endif
                $endforeach
                $assert $i == $arity;
                *($Type*)result.data = value;
            $default:
                $error "Unsupported constructor role";
        $endswitch
        return OK;
    };
}

<* Validate and invoke the initializer as a method on a fresh temporary. *>
macro InvokeFn wrap_initializer($Type, $method, $func)
{
    return fn CallStatus(CallSlot receiver, CallSlot* args, usz count, CallSlot* result)
    {
        if (receiver.type || receiver.data || receiver.size)
        {
            return INVALID_RECEIVER;
        }
        if (!result || !matches_slot(*result, meta::describe($Type)))
        {
            return INVALID_RESULT;
        }

        $Type value = {};
        CallSlot target = { meta::describe($Type), &value, $Type::size, null };
        InvokeFn init = meta::wrap_method($Type, $method, $func, MethodKind.METHOD);
        CallStatus status = init(target, args, count, null);
        if (status == OK)
        {
            *($Type*)result.data = value;
        }

        return status;
    };
}

macro CallStatus @finish_call($Type, $method, $Return, receiver, result, #call) @local
{
    $switch:
        $case $Return == void:
            #call;
        $case meta::fallible_void($Return):
            if (result)
            {
                result.fault_name = null;
            }
            if (catch err = #call)
            {
                if (result)
                {
                    result.fault_name = (ZString)err.description.ptr;
                }
                return CALL_FAILED;
            }
        $case $Return::kind == OPTIONAL:
            $Return value = #call;
            result.fault_name = null;
            if (catch err = value)
            {
                $if $method.has_tag("glint_nil_on"):
                    if (err == $method.get_tag("glint_nil_on"))
                    {
                        return ABSENT;
                    }
                $endif
                result.fault_name = (ZString)err.description.ptr;
                return CALL_FAILED;
            }
            *($Typefrom($Return::inner)*)result.data = value;
        $case $Return == $Type*:
            if (#call != receiver.data)
            {
                return INVALID_SELF;
            }
        $case meta::is_object_pointer($Return):
            $Return object = #call;
            if (!object || (uptr)object % result.type.alignment != 0)
            {
                return STALE_RECEIVER;
            }
            *(void**)result.data = object;
        $default:
            *($Return*)result.data = #call;
    $endswitch
    return OK;
}

fn bool matches_slot(CallSlot slot, TypeDesc* expected) @local
{
    return slot.type == expected && slot.data && slot.size >= expected.size &&
        (uptr)slot.data % expected.alignment == 0;
}
