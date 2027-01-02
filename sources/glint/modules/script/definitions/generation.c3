module glint::modules::script;
import glint::runtime, glint::modules::catalog;
import std::core::mem::alloc, std::io, std::io::file;

alias WriteDefinitions @local = fn bool(Registry* registry, DString* text, String source);

struct DefinitionFormat @local
{
    String suffix;
    String marker;
    WriteDefinitions write;
}

// Both Lua 5.5 and JavaScript accept hexadecimal escapes for control characters.
fn void quoted_member(DString* out, ZString name) @private
{
    out.append_char('"');
    foreach (c : name.str_view())
    {
        if (c == '"' || c == '\\')
        {
            out.append_char('\\');
            out.append_char(c);
        }
        else if (c < ' ' || c == 127)
        {
            out.appendf("\\x%02x", (int)c);
        }
        else
        {
            out.append_char(c);
        }
    }
    out.append_char('"');
}

<* Headless entry point. Only descriptor factories and declaration hooks run here. *>
fn int export_definitions(int argc, ZString* argv) @export("gscript_export_definitions")
{
    if (argc >= 2 && argv[1] == "--luau-imports")
    {
        return list_imports(argv[2:argc - 2]) ? 0 : 1;
    }
    if (argc < 3)
    {
        io::eprintfn("usage: glint_definitions OUTPUT HANDWRITTEN|- [MODULE ...]");
        io::eprintfn("       glint_definitions --luau-imports [MODULE ...]");
        return 2;
    }

    String output = argv[1].str_view();
    String input = argv[2].str_view();
    if (input == output)
    {
        io::eprintfn("Use a separate output file or run bk definitions for an in-place refresh");
        return 2;
    }

    DefinitionFormat[] formats = {
        { ".d.luau", GENERATED, &definitions },
        { ".d.ts", TS_GENERATED, &typescript_definitions },
        { ".lua", LUA_GENERATED, &lua_definitions },
    };
    foreach (format : formats)
    {
        if (output.ends_with(format.suffix))
        {
            return generate(format, output, input, argv[3:argc - 3]) ? 0 : 1;
        }
    }
    io::eprintfn("Unsupported definition output: %s", output);
    return 2;
}

// Emit dotted paths and the globals returned by their editor modules.
fn bool list_imports(ZString[] names) @local
{
    Registry registry = { .allocator = mem };
    defer registry.free();
    if (!bind_selection(&registry, names) || !registry.resolve())
    {
        io::eprintfn("%s", registry.error);
        return false;
    }

    foreach (&entry : registry.entries())
    {
        if (entry.type.kind == ENUM || entry.type.instance_only())
        {
            continue;
        }
        String owner = entry.module_name.str_view().strip_prefix("glint.");
        io::printfn("%s.%s=%s", owner, entry.name, entry.name);
        if (entry.type.name == "glint.ecs.Entity")
        {
            // Component.find is a handwritten companion to the reflected Entity namespace.
            io::printfn("%s.Component=Component", owner);
        }
        if (entry.global_name && entry.type.name.str_view().starts_with("glint."))
        {
            // luau-lsp resolves a directory before a same-named sibling file.
            io::printfn("%s.init=%s", entry.type.name.str_view()[6..], entry.global_name);
        }
    }
    return true;
}

fn bool generate(DefinitionFormat format, String output, String input, ZString[] names) @local
{
    Registry registry = { .allocator = mem };
    defer registry.free();
    if (!bind_selection(&registry, names))
    {
        io::eprintfn("%s", registry.error);
        return false;
    }

    char[] bytes;
    if (input != "-")
    {
        if (try content = file::load(mem, input))
        {
            bytes = content;
        }
        else
        {
            io::eprintfn("Cannot read %s", input);
            return false;
        }
    }
    defer alloc::free(mem, bytes.ptr);
    if (input != "-" && (file::get_size(input) ?? -1) != bytes.len)
    {
        io::eprintfn("Incomplete read of %s", input);
        return false;
    }
    String source = (String)bytes;
    sz boundary = source.index_of(format.marker) ?? source.len;
    if (boundary < source.len && !valid_boundary(source, boundary, format.marker))
    {
        io::eprintfn("Ambiguous generated section in %s: expected one marker on its own line", input);
        return false;
    }

    DString text;
    text.init(mem);
    defer text.free();
    if (!format.write(&registry, &text, source))
    {
        io::eprintfn("%s", registry.error);
        return false;
    }
    if (!text.str_view().starts_with(source[:boundary]))
    {
        io::eprintfn("Writer for %s changed the handwritten prefix of %s", format.suffix, input);
        return false;
    }
    if (catch save_output(output, text.str_view()))
    {
        io::eprintfn("Cannot write %s", output);
        return false;
    }
    return true;
}

fn bool bind_selection(Registry* registry, ZString[] names) @local
{
    Builtins modules = catalog::builtins();
    bool[modules.len] selected;
    foreach (name : names)
    {
        bool found = false;
        foreach (i, &source : modules)
        {
            if (name == source.name)
            {
                selected[i] = true;
                found = true;
                break;
            }
        }
        if (!found)
        {
            return registry.fail("Unknown module: %s", name);
        }
    }

    // Bind once per module in catalog order, regardless of argument order or duplicates.
    foreach (i, &source : modules)
    {
        if ((names.len == 0 || selected[i]) && !registry.bind(source))
        {
            return false;
        }
    }
    return true;
}

// An incidental mention of the marker must never truncate handwritten declarations.
fn bool valid_boundary(String source, sz start, String marker) @local
{
    String tail = source[start + marker.len..];
    return (start == 0 || source[start - 1] == '\n') &&
        (tail.len == 0 || tail.starts_with("\n") || tail.starts_with("\r\n")) && !tail.contains(marker);
}

// Buffered writes can fail on close. Only a complete file is safe to publish.
fn void? save_output(String output, String text) @local
{
    File stream = file::open(output, "wb")!;
    defer catch (void)stream.close();
    io::write_all(&stream, (char[])text)!;
    stream.close()!;
}
