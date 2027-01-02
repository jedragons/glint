module glint::modules::script::bridge;
import glint::core, glint::meta;
import std::core::ascii, std::core::mem, std::math;

const long MAX_EXACT @local = 9007199254740991;

<* Native results transfer ownership even on failure. For a borrowed component, retain only the copy. *>
fn bool Host.encode(&self, TypeDesc* type, void* data, Value* out, bool borrowed = false)
{
    switch (type.kind)
    {
        case STRING:
            return self.string_result(*(String*)data, out);
        case ZSTRING:
            ZString text = *(ZString*)data;
            return text ? self.string_result(text.str_view(), out) : self.fail("native method returned a null string");
        case BOOL:
            *out = { .kind = BOOL, .number = *(bool*)data ? 1.0 : 0.0 };
        case SIGNED_INT:
        case UNSIGNED_INT:
        case ENUM:
            long n = load_integer(type, data);
            if (type.kind == ENUM)
            {
                if (n < 0 || n >= type.enum_names.len)
                {
                    return self.fail("invalid native %s", type.name);
                }
                return self.string_result(type.enum_names[(sz)n].str_view(), out, true);
            }
            if (n < -MAX_EXACT || n > MAX_EXACT)
            {
                return self.fail("%s exceeds exact integer range", type.name);
            }
            *out = { .kind = NUMBER, .number = (double)n };
        case FLOAT:
            *out = { .kind = NUMBER, .number = type.size == 4 ? (double)mem::load((float*)data, 1) : mem::load((double*)data, 1) };
        case VALUE:
        case COMPONENT:
        case RESOURCE:
        case HANDLE:
            // OWNED refers to the copy's storage. A handle never retains or destroys its target.
            Handle* copy = self.create(OWNED, type);
            if (!copy)
            {
                if (!borrowed && type.destroy)
                {
                    type.destroy(data);
                }
                return false;
            }
            mem::copy(copy.storage(), data, (sz)type.size);
            if (borrowed && type.retain) type.retain(copy.storage());
            if (!copy.resolve())
            {
                release(copy);
                return false;
            }
            return out.object(copy);
        default:
            return self.fail("unexpected result type %s", type.name);
    }
    return true;
}

<* Only write the destination after checking the complete input, including its native type. *>
fn bool Host.decode(&self, Value* value, TypeDesc* type, void* data)
{
    switch (type.kind)
    {
        case STRING:
            if (value.kind == STRING)
            {
                *(String*)data = (String)value.text[:(sz)value.length];
                return true;
            }
        case ZSTRING:
            if (value.is_name())
            {
                *(ZString*)data = value.text;
                return true;
            }
        case BOOL:
            if (value.kind == BOOL)
            {
                *(bool*)data = value.number != 0;
                return true;
            }
        case ENUM:
            if (value.kind == STRING)
            {
                foreach (i, name : type.enum_names)
                {
                    if (value.matches(name))
                    {
                        return store_integer(type, data, (long)i);
                    }
                }
            }
        case FLOAT:
            double n = value.number;
            if (value.kind == NUMBER && type.size == 8)
            {
                mem::store((double*)data, n, 1);
                return true;
            }
            if (value.kind == NUMBER && n >= -float::max && n <= float::max)
            {
                mem::store((float*)data, (float)n, 1);
                return true;
            }
        case SIGNED_INT:
        case UNSIGNED_INT:
            double n = value.number;
            if (value.kind == NUMBER && n == n.trunc() && n >= -MAX_EXACT && n <= MAX_EXACT &&
                store_integer(type, data, (long)n))
            {
                return true;
            }
        case VALUE:
        case COMPONENT:
        case RESOURCE:
        case HANDLE:
            Handle* handle = value.handle;
            if (value.kind == OBJECT && handle && handle.host == self && handle.type == type)
            {
                void* source = handle.resolve();
                if (!source)
                {
                    return false;
                }
                mem::move(data, source, (sz)type.size);
                return true;
            }
        default:
            break;
    }
    return self.fail("expected %s", type.name);
}

fn bool Host.string_result(&self, String text, Value* out, bool lower = false)
{
    char* copy = core::alloc(self.mem(), (usz)text.len + 1);
    if (!copy)
    {
        return self.fail("cannot allocate string result");
    }
    foreach (i, c : text)
    {
        copy[i] = lower ? ascii::to_lower(c) : c;
    }
    copy[text.len] = 0;
    *out = { .kind = STRING, .text = (ZString)copy, .length = (usz)text.len };
    return true;
}

fn bool Value.matches(&self, ZString name)
{
    if ((usz)name.len() != self.length)
    {
        return false;
    }
    foreach (i, c : name.str_view())
    {
        if (ascii::to_lower(c) != self.text[i])
        {
            return false;
        }
    }
    return true;
}

fn long load_integer(TypeDesc* type, void* data) @local
{
    bool signed = type.kind == SIGNED_INT;
    switch (type.size)
    {
        case 1: return signed ? (long)mem::load((ichar*)data, 1) : (long)mem::load((char*)data, 1);
        case 2: return signed ? (long)mem::load((short*)data, 1) : (long)mem::load((ushort*)data, 1);
        case 4: return signed ? (long)mem::load((int*)data, 1) : (long)mem::load((uint*)data, 1);
        case 8:
            long n = mem::load((long*)data, 1);
            return !signed && n < 0 ? long::max : n;
        default: return long::max;
    }
}

fn bool store_integer(TypeDesc* type, void* data, long n) @local
{
    bool signed = type.kind == SIGNED_INT;
    if (!signed && n < 0)
    {
        return false;
    }
    switch (type.size)
    {
        case 1:
            if (n < ichar::min || n > (signed ? (long)ichar::max : (long)char::max))
            {
                return false;
            }
            mem::store((char*)data, (char)n, 1);
        case 2:
            if (n < short::min || n > (signed ? (long)short::max : (long)ushort::max))
            {
                return false;
            }
            mem::store((ushort*)data, (ushort)n, 1);
        case 4:
            if (n < int::min || n > (signed ? (long)int::max : (long)uint::max))
            {
                return false;
            }
            mem::store((uint*)data, (uint)n, 1);
        case 8:
            mem::store((long*)data, n, 1);
        default:
            return false;
    }
    return true;
}
