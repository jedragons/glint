module glint::modules::script;
import glint::meta, luau, luau::raw;
import std::core::mem, std::core::ascii, std::math;

// Luau numbers are doubles. Reject integers outside the contiguous exact range
// in both directions, including on platforms with 64-bit native integers.
const long MAX_EXACT_INTEGER @local = 9007199254740991;

<* Push one value. A nested @Value is a detached snapshot of its visible fields. *>
fn void push_value(Lua* lua, TypeDesc* type, void* data) @private
{
    switch (type.kind)
    {
        case STRING:
            lua.pack(*(String*)data);
        case ZSTRING:
            if (!*(ZString*)data)
            {
                lua.raise("native method returned a null string");
            }
            lua.pack(*(ZString*)data);
        case BOOL: lua.pack(*(bool*)data);
        case SIGNED_INT:
        case UNSIGNED_INT:
            lua.pack((double)load_integer(lua, type, data));
        case FLOAT:
            switch (type.size)
            {
                case 4: lua.pack(mem::load((float*)data, 1));
                case 8: lua.pack(mem::load((double*)data, 1));
                default: lua.raisef("unsupported float width for %s", type.name);
            }
        case ENUM:
            push_enum(lua, type, load_integer(lua, type, data));
        case VALUE:
            raw::luaL_checkstack(lua, 3, "nested value");
            lua.create_table((int)type.fields.len);
            foreach (field : type.fields)
            {
                push_value(lua, field.type, (char*)data + field.offset);
                raw::lua_rawsetfield(lua, -2, field.name);
            }
            // A registered value metatable supplies operators and instance methods.
            lua.registry_value_by_ptr(type);
            lua.set_metatable();
        default: lua.raisef("%s requires a live handle", type.name);
    }
}

<* Decode into caller-owned scratch storage. Never write a partially decoded table into the ECS. *>
fn void read_value(Lua* lua, int index, TypeDesc* type, void* data) @private
{
    switch (type.kind)
    {
        case STRING:
            raw::luaL_checktype(lua, index, raw::LUA_TSTRING);
            *(String*)data = lua.check_string(index);
        case ZSTRING:
            *(ZString*)data = check_name(lua, index);
        case BOOL:
            raw::luaL_checktype(lua, index, raw::LUA_TBOOLEAN);
            *(bool*)data = lua.boolean(index);
        case SIGNED_INT:
        case UNSIGNED_INT:
            double n = strict_number(lua, index);
            if (n != n.trunc() || n < -MAX_EXACT_INTEGER || n > MAX_EXACT_INTEGER)
            {
                lua.raisef("expected an exact integer for %s", type.name);
            }
            store_integer(lua, type, data, (long)n);
        case FLOAT:
            double n = strict_number(lua, index);
            switch (type.size)
            {
                case 4:
                    if (n < -float::max || n > float::max) lua.raise("number outside float range");
                    mem::store((float*)data, (float)n, 1);
                case 8: mem::store((double*)data, n, 1);
                default: lua.raisef("unsupported float width for %s", type.name);
            }
        case ENUM:
            store_integer(lua, type, data, read_enum(lua, index, type));
        case VALUE:
            if (lua.is_userdata(index))
            {
                read_view(lua, lua.absolute(index), type, data);
                return;
            }
            read_fields(lua, lua.absolute(index), type, data);
        case COMPONENT:
            read_fields(lua, lua.absolute(index), type, data);
        default: lua.raisef("%s requires a live handle", type.name);
    }
}

<* Names cross a NUL-terminated C boundary. Numeric keys and truncated aliases are invalid. *>
fn ZString check_name(Lua* lua, int index) @private
{
    raw::luaL_checktype(lua, index, raw::LUA_TSTRING);
    String bytes = lua.check_string(index);
    ZString name = (ZString)bytes.ptr;
    if (name.len() != bytes.len) lua.raise("name contains a zero byte");
    return name;
}

// Methods operate on complete values, unlike partial table assignments.
fn void read_operand(Lua* lua, int index, TypeDesc* type, void* data) @private
{
    if (lua.is_userdata(index))
    {
        read_view(lua, index, type, data);
        return;
    }
    raw::luaL_checkstack(lua, 3, "value operand");
    if (!lua.is_table(index) || !raw::lua_getmetatable(lua, index))
    {
        lua.raisef("expected a %s value", type.name);
    }

    lua.registry_value_by_ptr(type);
    if (!raw::lua_rawequal(lua, -1, -2))
    {
        lua.raisef("expected a %s value", type.name);
    }

    lua.pop(2);
    foreach (field : type.fields)
    {
        raw::lua_rawgetfield(lua, index, field.name);
        read_value(lua, -1, field.type, (char*)data + field.offset);
        lua.pop();
    }
}

// Only registered native views may run accessors. Never retain their storage across reads.
fn void read_view(Lua* lua, int index, TypeDesc* type, void* data) @local
{
    raw::luaL_checkstack(lua, 3, "value view");
    if (!raw::lua_getmetatable(lua, index)) lua.raisef("expected a %s view", type.name);
    lua.raw_get(raw::LUA_REGISTRYINDEX);
    if (lua.pointer(-1) != type) lua.raisef("expected a %s view", type.name);
    lua.pop();
    foreach (field : type.fields)
    {
        lua.get_field(index, field.name);
        read_value(lua, -1, field.type, (char*)data + field.offset);
        lua.pop();
    }
}

// Iterate actual keys only. A table's __index must never run during conversion.
fn void read_fields(Lua* lua, int index, TypeDesc* type, void* data) @local
{
    lua.check_table(index);
    raw::luaL_checkstack(lua, 3, "nested value");
    lua.push_nil();
    while (raw::lua_next(lua, index))
    {
        ZString name = check_name(lua, -2);
        Field* field = type.field(name);
        if (!field) lua.raisef("unknown field %s.%s", type.name, name);
        if (field.readonly) lua.raisef("%s.%s is read-only", type.name, name);
        read_value(lua, -1, field.type, (char*)data + field.offset);
        lua.pop();
    }
}

fn double strict_number(Lua* lua, int index) @local
{
    raw::luaL_checktype(lua, index, raw::LUA_TNUMBER);
    return raw::lua_tonumber(lua, index);
}

// Match luau::@enum_name's default ASCII lowercase spelling.
fn void push_enum(Lua* lua, TypeDesc* type, long ordinal) @local
{
    if (ordinal < 0 || ordinal >= type.enum_names.len) lua.raisef("invalid native %s", type.name);
    String name = type.enum_names[(sz)ordinal].str_view();
    raw::Strbuf buffer;
    char* bytes = raw::luaL_buffinitsize(lua, &buffer, (usz)name.len);
    foreach (i, c : name) bytes[i] = ascii::to_lower(c);
    raw::luaL_pushresultsize(&buffer, (usz)name.len);
}

fn long read_enum(Lua* lua, int index, TypeDesc* type) @local
{
    raw::luaL_checktype(lua, index, raw::LUA_TSTRING);
    String value = lua.check_string(index);
    foreach (ordinal, name : type.enum_names)
    {
        if (value.len != name.len()) continue;
        bool matches = true;
        foreach (i, c : value)
        {
            if (ascii::to_lower(name[i]) != c)
            {
                matches = false;
                break;
            }
        }
        if (matches) return ordinal;
    }
    raw::luaL_error(lua, "invalid %s enum value", type.name);
}

// Native fields may be packed. Use unaligned loads and stores of the exact width.
fn long load_integer(Lua* lua, TypeDesc* type, void* data) @local
{
    bool signed = type.kind == SIGNED_INT;
    switch (type.size)
    {
        case 1: return signed ? (long)mem::load((ichar*)data, 1) : (long)mem::load((char*)data, 1);
        case 2: return signed ? (long)mem::load((short*)data, 1) : (long)mem::load((ushort*)data, 1);
        case 4: return signed ? (long)mem::load((int*)data, 1) : (long)mem::load((uint*)data, 1);
        case 8:
            if (signed)
            {
                long n = mem::load((long*)data, 1);
                if (n >= -MAX_EXACT_INTEGER && n <= MAX_EXACT_INTEGER) return n;
            }
            else
            {
                ulong n = mem::load((ulong*)data, 1);
                if (n <= (ulong)MAX_EXACT_INTEGER) return (long)n;
            }
            raw::luaL_error(lua, "%s exceeds the exact Luau integer range", type.name);
        default: raw::luaL_error(lua, "unsupported integer width for %s", type.name);
    }
}

fn void store_integer(Lua* lua, TypeDesc* type, void* data, long n) @local
{
    bool signed = type.kind == SIGNED_INT;
    if (!signed && n < 0) lua.raisef("negative value for %s", type.name);
    switch (type.size)
    {
        case 1:
            if (n < ichar::min || n > (signed ? (long)ichar::max : (long)char::max)) lua.raise("byte out of range");
            mem::store((char*)data, (char)n, 1);
        case 2:
            if (n < short::min || n > (signed ? (long)short::max : (long)ushort::max)) lua.raise("short out of range");
            mem::store((ushort*)data, (ushort)n, 1);
        case 4:
            if (n < int::min || n > (signed ? (long)int::max : (long)uint::max)) lua.raise("integer out of range");
            mem::store((uint*)data, (uint)n, 1);
        case 8: mem::store((long*)data, n, 1);
        default: lua.raisef("unsupported integer width for %s", type.name);
    }
}
