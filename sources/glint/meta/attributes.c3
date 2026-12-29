module glint::meta;

attrmacro @Component(name) = @tag("glint_component", name);
attrmacro @Value(name) = @tag("glint_value", name);
attrmacro @Resource(name) = @tag("glint_resource", name);
attrmacro @Ignore = @tag("glint_ignore", true);
attrmacro @ReadOnly = @tag("glint_readonly", true);
attrmacro @Name(name) = @tag("glint_name", name);
attrmacro @Method = @tag("glint_method", true);
attrmacro @Get(name) = @tag("glint_get", name);
attrmacro @Set(name) = @tag("glint_set", name);
