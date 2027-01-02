module glint::meta;

attrmacro @Component(name) = @tag("glint_component", name);
attrmacro @Value(name) = @tag("glint_value", name);
attrmacro @Resource(name) = @tag("glint_resource", name);
attrmacro @Singleton(name) = @tag("glint_singleton", name);
<* Opaque state borrowed through a singleton's pointer getter. Only instance methods and properties are public. *>
attrmacro @Object(name) = @tag("glint_object", name);
<*
 An opaque, non-owning token copied by value. Native fields stay private.
 Define one bool @Alive(self) or @Alive(&self); the bridge reserves valid() for this check,
 callable even after expiry. Direct World* members must match the host before @Alive runs.
 The validator must be safe to run on stale copies, including after module reloads.
 Declare the type with binder.@declare. A script namespace is published only for declared
 statics, such as lookup functions. Handles have no constructors, retain hook or destructor.
*>
attrmacro @Handle(name) = @tag("glint_handle", name);

// Each role has one implementation: generate it on the type or supply an initializer.
attrmacro @FieldConstructor = @tag("glint_field_constructor", true);
attrmacro @DefaultConstructor = @tag("glint_default_constructor", true);
attrmacro @Constructor = @tag("glint_constructor", true);
attrmacro @Destructor = @tag("glint_destructor", true);
<* Check the backing owner and generation before touching a handle. *>
attrmacro @Alive = @tag("glint_alive", true);
<* Acquire one independent reference for a bitwise copy of an owning component. *>
attrmacro @Retain = @tag("glint_retain", true);
<* Called on a provisional component with (&self, Entity). A void? fault rejects the write. *>
attrmacro @OnAttach = @tag("glint_on_attach", true);
<* Called with (&self, Entity) before releasing a replaced or removed component. *>
attrmacro @OnDetach = @tag("glint_on_detach", true);
attrmacro @Ignore = @tag("glint_ignore", true);
attrmacro @ReadOnly = @tag("glint_readonly", true);
<* Keep a nested value attached to its component owner on field access. *>
attrmacro @View = @tag("glint_view", true);
attrmacro @Name(name) = @tag("glint_name", name);
attrmacro @Method = @tag("glint_method", true);
attrmacro @Get(name) = @tag("glint_get", name);
attrmacro @Set(name) = @tag("glint_set", name);

<* Arithmetic roles imply @Method. On a @Value T, use (self, T) -> T. *>
attrmacro @Add = @tag("glint_add", true);
attrmacro @Sub = @tag("glint_sub", true);
attrmacro @Mul = @tag("glint_mul", true);
attrmacro @Div = @tag("glint_div", true);

<* On a T? result, only this fault means absence. All other faults are errors. *>
attrmacro @NilOn(reason) = @tag("glint_nil_on", reason);

<* Generic absence for functions that explicitly declare @NilOn(meta::NIL). *>
faultdef NIL;

<* Bindings may zero-initialize omitted or nil arguments to this static function. *>
attrmacro @ZeroDefaults = @tag("glint_zero_defaults", true);

<* Derive a distinct type for each singleton without instance state. *>
typedef Stateless = char;
