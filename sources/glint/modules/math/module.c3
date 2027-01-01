module glint::modules::math;
import glint::math;
import glint::runtime;

fn runtime::Module descriptor() @export("gmath_module")
{
    return {
        .abi_version = runtime::ABI_VERSION,
        .struct_size = runtime::Module::size,
        .name = "glint.math",
        .bind = &bind,
    };
}

fn void bind(Binder* binder, void* user) @local
{
    binder.@declare(math::Color);
    binder.@declare(math::Vec2);
    binder.@declare(math::Rect);
}
