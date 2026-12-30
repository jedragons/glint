module glint::meta;

<* Borrowed storage for one native value. The caller owns its lifetime. *>
struct CallSlot
{
    TypeDesc* type;
    void* data;
    usz size;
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
}

alias InvokeFn = fn CallStatus(CallSlot receiver, CallSlot* args, usz count, CallSlot* result);

<*
 Generate one checked entry point per exposed method. C3 builds the argument
 struct and expands it into an ordinary native call, including struct returns.
*>
macro InvokeFn wrap_method($Type, $func)
{
    return fn CallStatus(CallSlot receiver, CallSlot* args, usz count, CallSlot* result)
    {
        var $Fn = $Typeof($func);
        var $Return = $Typefrom($Fn::returns);
        if (!matches_slot(receiver, meta::describe($Type))) return INVALID_RECEIVER;
        if (count != $Fn::params.len - 1) return INVALID_ARITY;
        if (count && !args) return INVALID_ARGUMENT;

        $if $Return == void || $Return == $Type* || meta::fallible_void($Return):
            if (result) return INVALID_RESULT;
        $else
            if (!result || !matches_slot(*result, meta::describe($Return))) return INVALID_RESULT;
        $endif

        $Type* target = receiver.data;
        $Typefrom($Fn::param_struct) params;
        // Bind members directly so unnamed positional parameters work too.
        $foreach $i, $param : $Typeof(params)::members:
            $switch:
                $case $i == 0 && $param.type == $Type*::typeid:
                    params.$param = target;
                $case $i == 0:
                    params.$param = *target;
                $default:
                    var $Arg = $Typefrom($param.type);
                    if (!matches_slot(args[$i - 1], meta::describe($Arg))) return INVALID_ARGUMENT;
                    params.$param = *($Arg*)args[$i - 1].data;
            $endswitch
        $endforeach

        $switch:
            $case $Return == void:
                $func(...params);
            $case meta::fallible_void($Return):
                if (catch $func(...params)) return CALL_FAILED;
            $case $Return == $Type*:
                if ($func(...params) != target) return INVALID_SELF;
            $default:
                *($Return*)result.data = $func(...params);
        $endswitch
        return OK;
    };
}

fn bool matches_slot(CallSlot slot, TypeDesc* expected) @local
{
    return slot.type == expected && slot.data && slot.size >= expected.size &&
        (uptr)slot.data % expected.alignment == 0;
}
