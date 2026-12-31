module glint::meta;

attrmacro @Component(name) = @tag("glint_component", name);
attrmacro @Value(name) = @tag("glint_value", name);
attrmacro @Resource(name) = @tag("glint_resource", name);
attrmacro @Singleton(name) = @tag("glint_singleton", name);

// Omit the name (pass null on C3 0.8.7) to allow native construction syntax.
// An explicit name always requests a static factory, even "new" or "default".
$featdef GLINT_ATTR_DEFAULTS;
attrmacro @FieldConstructor(name = null) @feat(GLINT_ATTR_DEFAULTS) = @tag("glint_field_constructor", name);
attrmacro @DefaultConstructor(name = null) @feat(GLINT_ATTR_DEFAULTS) = @tag("glint_default_constructor", name);
attrmacro @FieldConstructor(name) @feat(!GLINT_ATTR_DEFAULTS) = @tag("glint_field_constructor", name);
attrmacro @DefaultConstructor(name) @feat(!GLINT_ATTR_DEFAULTS) = @tag("glint_default_constructor", name);

attrmacro @Constructor = @tag("glint_constructor", true);
attrmacro @Destructor = @tag("glint_destructor", true);
attrmacro @Ignore = @tag("glint_ignore", true);
attrmacro @ReadOnly = @tag("glint_readonly", true);
attrmacro @Name(name) = @tag("glint_name", name);
attrmacro @Method = @tag("glint_method", true);
attrmacro @Get(name) = @tag("glint_get", name);
attrmacro @Set(name) = @tag("glint_set", name);

<* Bindings may zero-initialize omitted or nil arguments to this static function. *>
attrmacro @ZeroDefaults = @tag("glint_zero_defaults", true);

<* Derive a distinct type for each singleton without instance state. *>
typedef Stateless = char;
