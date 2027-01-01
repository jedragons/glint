module glint::modules::input;
import glint::meta;
import glint::platform::input;
import glint::math;
import glint::platform::window;
import std::math;
alias plat @local = module glint::platform::input;
alias Vec2 @local = glint::math::Vec2;

faultdef INVALID_MOUSE_SCALE;

struct Mouse @Object("glint.input.Mouse")
{
    int offset_x @Ignore;
    int offset_y @Ignore;
    float scale_x @Ignore;
    float scale_y @Ignore;
    Vec2 headless_position @Ignore;
}

enum MouseButton : int (plat::MouseButton code)
{
    LEFT    { LEFT },
    RIGHT   { RIGHT },
    MIDDLE  { MIDDLE },
    SIDE    { SIDE },
    EXTRA   { EXTRA },
    FORWARD { FORWARD },
    BACK    { BACK },
}

fn bool Mouse.pressed(&self, MouseButton button) @Method => plat::is_mouse_button_pressed(button.code);
fn bool Mouse.down(&self, MouseButton button) @Method => plat::is_mouse_button_down(button.code);
fn bool Mouse.released(&self, MouseButton button) @Method => plat::is_mouse_button_released(button.code);
fn bool Mouse.up(&self, MouseButton button) @Method => plat::is_mouse_button_up(button.code);

fn int Mouse.get_x(&self) @Get("x") => coordinate(self.position().x);
fn int Mouse.get_y(&self) @Get("y") => coordinate(self.position().y);

// Preserve the other axis in window coordinates, even when its logical value is fractional.
fn void Mouse.set_x(&self, int x) @Set("x")
{
    self.move(window_coordinate(x, self.offset_x, self.scale_x), coordinate(self.window_position().y));
}

fn void Mouse.set_y(&self, int y) @Set("y")
{
    self.move(coordinate(self.window_position().x), window_coordinate(y, self.offset_y, self.scale_y));
}

fn Vec2 Mouse.position(&self) @Method
{
    Vec2 pos = self.window_position();
    return { (pos.x + self.offset_x) * self.scale_x, (pos.y + self.offset_y) * self.scale_y };
}

fn void Mouse.set_position(&self, int x, int y) @Method
{
    self.move(window_coordinate(x, self.offset_x, self.scale_x), window_coordinate(y, self.offset_y, self.scale_y));
}

fn float Mouse.get_delta_x(&self) @Get("delta_x") => self.delta().x;
fn float Mouse.get_delta_y(&self) @Get("delta_y") => self.delta().y;

fn Vec2 Mouse.delta(&self) @Method
{
    Vec2 delta = plat::get_mouse_delta();
    return { delta.x * self.scale_x, delta.y * self.scale_y };
}

fn Vec2 Mouse.wheel_move(&self) @Method => plat::get_mouse_wheel_move_v();
fn float Mouse.get_wheel(&self) @Get("wheel") => plat::get_mouse_wheel_move();

fn int Mouse.get_offset_x(&self) @Get("offset_x") => self.offset_x;
fn void Mouse.set_offset_x(&self, int x) @Set("offset_x") => self.offset_x = x;

fn int Mouse.get_offset_y(&self) @Get("offset_y") => self.offset_y;
fn void Mouse.set_offset_y(&self, int y) @Set("offset_y") => self.offset_y = y;

fn Vec2 Mouse.offset(&self) @Method => { (float)self.offset_x, (float)self.offset_y };

fn void Mouse.set_offset(&self, int x, int y) @Method
{
    self.offset_x = x;
    self.offset_y = y;
}

fn float Mouse.get_scale_x(&self) @Get("scale_x") => self.scale_x;
fn void? Mouse.set_scale_x(&self, float x) @Set("scale_x") => self.set_scale(x, self.scale_y);

fn float Mouse.get_scale_y(&self) @Get("scale_y") => self.scale_y;
fn void? Mouse.set_scale_y(&self, float y) @Set("scale_y") => self.set_scale(self.scale_x, y);

fn Vec2 Mouse.scale(&self) @Method => { self.scale_x, self.scale_y };

fn void? Mouse.set_scale(&self, float x, float y) @Method
{
    if (x == 0 || y == 0 || !std::math::is_finite(x) || !std::math::is_finite(y))
    {
        return INVALID_MOUSE_SCALE~;
    }
    self.scale_x = x;
    self.scale_y = y;
}

fn Vec2 Mouse.window_position(&self)
{
    return window::ready() ? plat::get_mouse_position() : self.headless_position;
}

fn void Mouse.move(&self, int x, int y)
{
    if (window::ready())
    {
        plat::set_mouse_position(x, y);
    }
    else
    {
        self.headless_position = { (float)x, (float)y };
    }
}

fn int window_coordinate(int logical, int offset, float scale) @local
{
    return coordinate((double)logical / scale - offset);
}

// The platform only accepts integer positions. Round once, at the boundary.
fn int coordinate(double value) @local
{
    return (int)value.round().clamp(int::min, int::max);
}
