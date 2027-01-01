module glint::modules::input;
import glint::meta;
import glint::platform::input, glint::platform::window;
import std::math;
alias plat @local = module glint::platform::input;

faultdef GAMEPAD_UNAVAILABLE, INVALID_GAMEPAD_VIBRATION;

struct Gamepad @Object("glint.input.Gamepad")
{
    char reserved @Ignore;
}

enum GamepadButton : (plat::GamepadButton code)
{
    UNKNOWN          { UNKNOWN },
    LEFT_FACE_UP     { LEFT_FACE_UP },
    LEFT_FACE_RIGHT  { LEFT_FACE_RIGHT },
    LEFT_FACE_DOWN   { LEFT_FACE_DOWN },
    LEFT_FACE_LEFT   { LEFT_FACE_LEFT },
    RIGHT_FACE_UP    { RIGHT_FACE_UP },
    RIGHT_FACE_RIGHT { RIGHT_FACE_RIGHT },
    RIGHT_FACE_DOWN  { RIGHT_FACE_DOWN },
    RIGHT_FACE_LEFT  { RIGHT_FACE_LEFT },
    LEFT_TRIGGER_1   { LEFT_TRIGGER_1 },
    LEFT_TRIGGER_2   { LEFT_TRIGGER_2 },
    RIGHT_TRIGGER_1  { RIGHT_TRIGGER_1 },
    RIGHT_TRIGGER_2  { RIGHT_TRIGGER_2 },
    MIDDLE_LEFT      { MIDDLE_LEFT },
    MIDDLE           { MIDDLE },
    MIDDLE_RIGHT     { MIDDLE_RIGHT },
    LEFT_THUMB       { LEFT_THUMB },
    RIGHT_THUMB      { RIGHT_THUMB },
}

enum GamepadAxis : (plat::GamepadAxis code)
{
    LEFT_X        { LEFT_X },
    LEFT_Y        { LEFT_Y },
    RIGHT_X       { RIGHT_X },
    RIGHT_Y       { RIGHT_Y },
    LEFT_TRIGGER  { LEFT_TRIGGER },
    RIGHT_TRIGGER { RIGHT_TRIGGER },
}

// Device slots are zero-based. The platform only checks the upper bound.
fn bool Gamepad.available(&self, int index) @Method => index >= 0 && plat::is_gamepad_available(index);

fn String? Gamepad.name(&self, int index) @Method
{
    if (!self.available(index)) return GAMEPAD_UNAVAILABLE~;
    ZString name = plat::get_gamepad_name(index);
    return name ? name.str_view() : "";
}

fn bool Gamepad.pressed(&self, int index, GamepadButton button) @Method
    => self.available(index) && plat::is_gamepad_button_pressed(index, button.code);

fn bool Gamepad.down(&self, int index, GamepadButton button) @Method
    => self.available(index) && plat::is_gamepad_button_down(index, button.code);

fn bool Gamepad.released(&self, int index, GamepadButton button) @Method
    => self.available(index) && plat::is_gamepad_button_released(index, button.code);

fn bool Gamepad.up(&self, int index, GamepadButton button) @Method
    => self.available(index) && plat::is_gamepad_button_up(index, button.code);

// Raylib reports one button across all connected devices.
fn GamepadButton Gamepad.get_last_button(&self) @Get("last_button")
{
    plat::GamepadButton code = plat::get_gamepad_button_pressed();
    foreach (button : GamepadButton::values)
    {
        if (button.code == code) return button;
    }
    return UNKNOWN;
}

fn int? Gamepad.axis_count(&self, int index) @Method
{
    if (!self.available(index)) return GAMEPAD_UNAVAILABLE~;
    return plat::get_gamepad_axis_count(index);
}

fn float? Gamepad.axis_movement(&self, int index, GamepadAxis axis) @Method
{
    if (!self.available(index)) return GAMEPAD_UNAVAILABLE~;
    return plat::get_gamepad_axis_movement(index, axis.code);
}

fn bool Gamepad.set_mappings(&self, ZString mappings) @Method
    => window::ready() && plat::set_gamepad_mappings(mappings) > 0;

// Motor strengths are normalized. Duration is in seconds; support depends on the platform.
fn void? Gamepad.vibrate(&self, int index, float left, float right, float duration) @Method
{
    if (!self.available(index)) return GAMEPAD_UNAVAILABLE~;
    if (!(left >= 0 && left <= 1 && right >= 0 && right <= 1 && duration > 0 && math::is_finite(duration)))
    {
        return INVALID_GAMEPAD_VIBRATION~;
    }
    plat::set_gamepad_vibration(index, left, right, duration);
}
