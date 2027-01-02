module glint::tests::scripts;
import glint::modules::script;

fn bool run_chunk(script::Runtime* rt, String source, ZString name)
{
    return script::run(rt.host.allocator, rt, source.ptr, (usz)source.len, name);
}
