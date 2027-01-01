module glint::modules::input;
import glint::meta;
import glint::platform::input, glint::platform::window;
alias plat @local = module glint::platform::input;

faultdef CURSOR_REQUIRES_WINDOW;

struct Cursor @Object("glint.input.Cursor")
{
    char reserved @Ignore;
}

enum MouseCursor : (plat::MouseCursor code)
{
    DEFAULT       { DEFAULT },
    ARROW         { ARROW },
    IBEAM         { IBEAM },
    CROSSHAIR     { CROSSHAIR },
    POINTING_HAND { POINTING_HAND },
    RESIZE_EW     { RESIZE_EW },
    RESIZE_NS     { RESIZE_NS },
    RESIZE_NWSE   { RESIZE_NWSE },
    RESIZE_NESW   { RESIZE_NESW },
    RESIZE_ALL    { RESIZE_ALL },
    NOT_ALLOWED   { NOT_ALLOWED },
}

fn bool Cursor.get_hidden(&self) @Get("hidden") => window::ready() && plat::is_cursor_hidden();
fn bool Cursor.get_on_screen(&self) @Get("on_screen") => window::ready() && plat::is_cursor_on_screen();

fn void? Cursor.set_shape(&self, MouseCursor shape) @Method
{
    require_window()!;
    plat::set_mouse_cursor(shape.code);
}

fn void? Cursor.show(&self) @Method
{
    require_window()!;
    plat::show_cursor();
}

fn void? Cursor.hide(&self) @Method
{
    require_window()!;
    plat::hide_cursor();
}

// Disabling captures the cursor for relative input. Hiding only affects visibility.
fn void? Cursor.disable(&self) @Method
{
    require_window()!;
    plat::disable_cursor();
}

fn void? Cursor.enable(&self) @Method
{
    require_window()!;
    plat::enable_cursor();
}

fn void? require_window() @local
{
    if (!window::ready())
    {
        return CURSOR_REQUIRES_WINDOW~;
    }
}
