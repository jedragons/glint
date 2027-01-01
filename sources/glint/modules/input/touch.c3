module glint::modules::input;
import glint::math, glint::meta;
import glint::platform::input;
alias plat @local = module glint::platform::input;

faultdef TOUCH_POINT_UNAVAILABLE, INVALID_GESTURE;

struct Touch @Object("glint.input.Touch")
{
    uint enabled @Ignore;
}

enum Gesture : (plat::Gesture code)
{
    NONE        { NONE },
    TAP         { TAP },
    DOUBLE_TAP  { DOUBLETAP },
    HOLD        { HOLD },
    DRAG        { DRAG },
    SWIPE_RIGHT { SWIPE_RIGHT },
    SWIPE_LEFT  { SWIPE_LEFT },
    SWIPE_UP    { SWIPE_UP },
    SWIPE_DOWN  { SWIPE_DOWN },
    PINCH_IN    { PINCH_IN },
    PINCH_OUT   { PINCH_OUT },
}

fn int Touch.get_count(&self) @Get("count") => plat::get_touch_point_count();

fn int? Touch.get_x(&self) @Get("x")
{
    self.check_point(0)!;
    return plat::get_touch_x();
}

fn int? Touch.get_y(&self) @Get("y")
{
    self.check_point(0)!;
    return plat::get_touch_y();
}

// Indices are zero-based and can change between frames. Track a finger by its ID.
fn int? Touch.id(&self, int index) @Method
{
    self.check_point(index)!;
    return plat::get_touch_point_id(index);
}

fn Vec2? Touch.position(&self, int index) @Method
{
    self.check_point(index)!;
    return plat::get_touch_position(index);
}

fn Gesture Touch.get_gesture(&self) @Get("gesture")
{
    int code = plat::get_gesture_detected();
    foreach (gesture : Gesture::values)
    {
        if ((int)gesture.code == code) return gesture;
    }
    return NONE;
}

fn bool Touch.detected(&self, Gesture gesture) @Method => plat::is_gesture_detected(gesture.code);

// Raylib accepts a complete bit mask. Keep individual gestures addressable by name in scripts.
fn void? Touch.set_gesture_enabled(&self, Gesture gesture, bool enabled) @Method
{
    if (gesture == NONE) return INVALID_GESTURE~;
    uint bit = gesture.code;
    self.enabled = enabled ? self.enabled | bit : self.enabled & ~bit;
    plat::set_gestures_enabled(self.enabled);
}

fn float Touch.get_hold_duration(&self) @Get("hold_duration") => plat::get_gesture_hold_duration();
fn Vec2 Touch.drag_vector(&self) @Method => plat::get_gesture_drag_vector();
fn float Touch.get_drag_angle(&self) @Get("drag_angle") => plat::get_gesture_drag_angle();
fn Vec2 Touch.pinch_vector(&self) @Method => plat::get_gesture_pinch_vector();
fn float Touch.get_pinch_angle(&self) @Get("pinch_angle") => plat::get_gesture_pinch_angle();

fn void Touch.init(&self)
{
    self.enabled = 0;
    foreach (gesture : Gesture::values)
    {
        self.enabled |= gesture.code;
    }
}

fn void Touch.reset(&self)
{
    uint previous = self.enabled;
    self.init();
    if (previous != self.enabled) plat::set_gestures_enabled(self.enabled);
}

fn void? Touch.check_point(&self, int index)
{
    if (index < 0 || index >= self.get_count()) return TOUCH_POINT_UNAVAILABLE~;
}
