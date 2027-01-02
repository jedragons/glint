module glint::tests::declarations;
import glint::runtime, glint::meta, glint::modules::script;

import std::io;

fn void bind_luau_types(Binder* binder)
{
    binder.@declare(Settings, "Settings");
    binder.@declare(Display, "Panel");
}

fn void? test_luau_definitions(Registry* registry)
{
    DString text;
    text.init(mem);
    defer text.free();
    expect(script::definitions(registry, &text), registry.error)!;
    String output = text.str_view();
    String[] signatures = {
        "declare extern type Dial with",
        "declare extern type Ticket with",
        "function valid(self): boolean",
        "duplicate: (source: Ticket) -> Ticket",
        "declare Badge: {",
        "find: (code: number) -> Badge,",
        "try_find: (code: number) -> Badge?,",
        "read dial: Dial,",
        "function adjust(self, amount: number): number",
        "set: ((entity: Entity, value: Shape) -> Shape)\n        & ((entity: Entity, tint: Tint) -> Shape)",
        "read new: (() -> Tint) & ((x: number, y: number) -> Tint)",
        "export type Settings = {",
        `["end"]: boolean,`,
        `read ["a\034b\092c"]: Settings,`,
        `read ["from-scale"]: (scale: number?, enabled: boolean?) -> Settings,`,
        "read lookup: (mode: FixtureMode?) -> Settings?",
        "read enabled: boolean?",
        "write enabled: boolean",
        "write reset: boolean",
        "    multiplier: number?\n",
        `["display-brightness"]: number`,
        "function refresh(self): Panel",
        "function apply(self, options: Settings): ()",
        "function scale(self): number",
        "read describe: (mode: FixtureMode, label: string?) -> string",
        `read ["default-mode"]: FixtureMode,`,
    };
    foreach (signature : signatures)
    {
        expect(output.contains(signature), signature)!;
    }
    expect(!output.contains("declare Dial:"), "borrowed objects have no global namespace")!;
    expect(!output.contains("declare Ticket:") && !output.contains("serial:"), "opaque copied handles")!;
    expect(!output.contains("CallContext") && !output.contains("NativeOptions") &&
        !output.contains("internal") && !output.contains("release"), "omit native details and lifecycle hooks")!;
    test_prefix(output)!;
    test_invalid_declarations()!;
}

fn void? test_prefix(String generated) @local
{
    Registry empty = { .allocator = mem };
    defer empty.free();
    DString source;
    source.init(mem);
    defer source.free();
    DString output;
    output.init(mem);
    defer output.free();
    String marker = generated[:generated.index_of_char('\n')!];
    source.appendfn("-- Quoted marker: %s", marker);
    source.append_string("\r\ndeclare manual: boolean\r\n");
    sz prefix = source.len();
    source.appendf("%s\r\ndeclare obsolete: number", marker);
    expect(script::definitions(&empty, &output, source.str_view()) &&
        output.str_view() == source.str_view()[:prefix], "remove only a standalone generated section")!;

    output.clear();
    String manual = "declare manual: string";
    expect(script::definitions(&empty, &output, manual) && output.str_view() == manual,
        "preserve a handwritten file without a final newline")!;
}

fn void? test_invalid_declarations() @local
{
    TypeDesc bad = { .name = "Bad", .kind = ENUM };
    Declaration[2] entries = {
        { .module_name = "assets", .name = "Atlas", .type = meta::describe(Tint) },
        { .module_name = "fixture", .name = "Bad", .type = &bad },
    };
    Registry registry = { .storage = entries[..], .count = entries.len };
    DString output;
    output.init(mem);
    defer output.free();
    output.append_string("original");
    expect(!script::definitions(&registry, &output) && registry.error.contains("fixture.Bad: missing enum names"),
        "reject an empty enum before writing a union")!;
    Method[1] methods = { { .name = "brightness", .kind = SETTER } };
    bad = { .name = "Bad", .kind = COMPONENT, .methods = methods[..] };
    expect(!script::definitions(&registry, &output) && registry.error.contains("fixture.Bad.brightness"),
        "reject a setter with no argument")!;
    entries[1].name = "end";
    expect(!script::definitions(&registry, &output) && registry.error.contains("fixture.end"),
        "reject keywords as type names")!;
    entries[1].name = "typeof";
    expect(!script::definitions(&registry, &output) && registry.error.contains("fixture.typeof"),
        "reject typeof in type position")!;
    expect(output.str_view() == "original", "leave the output unchanged on error")!;
}

fn void? expect(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("Luau definitions: %s", message);
        return FAILED~;
    }
}

struct Settings meta::@Value("NativeOptions") meta::@FieldConstructor
{
    float scale;
    bool enabled meta::@Name("end");
    Mode mode;
}

const Settings DEFAULT_OPTIONS = { 1, true, ONCE };

macro Settings.constants(Settings* $unused = null) => { { "a\"b\\c", &DEFAULT_OPTIONS } };

macro Settings.statics(Settings* $unused = null) => meta::@statics(from_scale, lookup);

fn Settings from_scale(float scale, bool enabled) meta::@ZeroDefaults meta::@Name("from-scale")
{
    return { scale, enabled, ONCE };
}

fn Settings? lookup(CallContext context, OptionalArg{Mode} mode) meta::@NilOn(meta::NIL)
{
    if (!mode.present)
    {
        return meta::NIL~;
    }
    return { 1, true, mode.value };
}

struct Display meta::@Component("NativeDisplay") meta::@DefaultConstructor
{
    Settings options;
    uint internal meta::@Ignore;
}

fn void? Display.init(&self, Settings options) meta::@Constructor
{
    self.options = options;
}

fn bool? Display.enabled(self) meta::@Get("enabled") meta::@NilOn(meta::NIL)
{
    if (self.options.scale == 0)
    {
        return meta::NIL~;
    }
    return self.options.enabled;
}

fn float? Display.get_multiplier(self) meta::@Get("multiplier") meta::@NilOn(meta::NIL)
{
    if (!self.options.scale) return meta::NIL~;
    return self.options.scale;
}

fn void Display.set_multiplier(&self, OptionalArg{float} value) meta::@Set("multiplier")
{
    self.options.scale = value.present ? value.value : 0;
}

fn void Display.enable(&self, bool value) meta::@Set("enabled")
{
    self.options.enabled = value;
}

fn uint Display.brightness(self) meta::@Get("display-brightness") => self.internal;

fn void Display.adjust(&self, uint value) meta::@Set("display-brightness")
{
    self.internal = value;
}

fn void Display.reset(&self, bool value) meta::@Set("reset")
{
    if (value)
    {
        self.options = DEFAULT_OPTIONS;
    }
}

fn Display* Display.refresh(&self) meta::@Method => self;

fn void Display.apply(&self, Settings options) meta::@Method
{
    self.options = options;
}

fn float? Display.scale(self) meta::@Method => self.options.scale;

fn Tint Tint.sub(self, Tint other) meta::@Sub => { self.x - other.x, self.y - other.y };

fn Tint Tint.mul(self, Tint other) meta::@Mul meta::@Name("__mul") => { self.x * other.x, self.y * other.y };

fn Tint Tint.divide(self, Tint other) meta::@Div meta::@Name("divide-by") => { self.x / other.x, self.y / other.y };

fn String Utility.describe(self, CallContext context, Mode mode, OptionalArg{String} label) meta::@Method
{
    return label.present ? label.value : "";
}

fn Mode Utility.default_mode(self) meta::@Get("default-mode") => ONCE;
