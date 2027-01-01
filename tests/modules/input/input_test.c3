module glint::tests::input;
import glint::math, glint::modules::input;
import std::io;

faultdef FAILED;

fn int run(int argc, char** argv) @export("gtest_input_run")
{
    return @ok(exercise()) ? 0 : 1;
}

fn void? exercise() @local
{
    Input devices;
    devices.init(null);
    defer devices.destroy();
    Cursor* pointer = devices.get_cursor();
    check(!pointer.get_on_screen() && !@ok(pointer.hide()), "cursor requires a window")!;
    ready = true;
    defer ready = false;
    exercise_mouse(devices.get_mouse())!;
    exercise_keyboard(devices.get_keyboard())!;
    exercise_gamepad(devices.get_gamepad())!;
    exercise_touch(devices.get_touch())!;
    exercise_cursor(pointer)!;
}

fn void? exercise_mouse(Mouse* mouse) @local
{
    cursor = { 23, 17 };
    check(mouse.get_x() == 23 && mouse.get_y() == 17, "identity transform")!;
    mouse.set_offset(-3, 4);
    mouse.set_scale(0.5f, -2)!;
    check(mouse.get_x() == 10 && mouse.get_y() == -42, "offset before scale")!;
    check(mouse.get_delta_x() == 1.5f && mouse.get_delta_y() == 10, "scale frame motion without offset")!;
    check(mouse.wheel_move().y == 1 && mouse.get_wheel() == 1, "wheel motion is independent of cursor scale")!;

    mouse.set_position(20, -40);
    check(cursor.x == 43 && cursor.y == 16, "invert logical position")!;
    cursor.x = 44;
    mouse.set_y(-46);
    check(cursor.x == 44 && cursor.y == 19 && mouse.position().x == 20.5f, "setting y preserves fractional logical x")!;
    mouse.set_x(11);
    check(cursor.x == 25 && cursor.y == 19, "setting x preserves y")!;

    check(!@ok(mouse.set_scale(3, 0)) && !@ok(mouse.set_scale_x(0)), "reject singular transforms")!;
    check(mouse.scale().x == 0.5f && mouse.scale().y == -2, "invalid scale update is atomic")!;
    Input other;
    other.init(null);
    defer other.destroy();
    check(other.mouse.get_x() == 25 && other.mouse.get_y() == 19, "each input owns its transform")!;
}

fn void? exercise_keyboard(Keyboard* keyboard) @local
{
    check(keyboard.name(A) == "q" && keyboard.name(LEFT_SHIFT) == "", "layout-dependent key name")!;
    keyboard.set_exit_key(ESCAPE);
    check(exit_key == 256, "translate exit key")!;
    queued_key = 65;
    queued_char = 0x1f409;
    check(keyboard.next_key() == A && keyboard.next_key() == NULL, "key queue uses platform codes")!;
    check(keyboard.next_char() == 0x1f409 && keyboard.next_char() == 0, "independent Unicode queue")!;
}

fn void? exercise_gamepad(Gamepad* pad) @local
{
    check(pad.available(0) && !pad.available(-1) && !pad.available(int::max), "check gamepad slots")!;
    check(pad.name(0)! == "Test pad" && pad.axis_count(0)! == 6, "gamepad metadata")!;
    check(pad.pressed(0, RIGHT_FACE_DOWN) && pad.down(0, RIGHT_FACE_DOWN), "pressed gamepad button")!;
    check(pad.released(0, LEFT_THUMB) && pad.up(0, LEFT_THUMB), "released gamepad button")!;
    check(pad.get_last_button() == RIGHT_FACE_DOWN, "last button across devices")!;
    check(pad.axis_movement(0, RIGHT_TRIGGER)! == 0.75f, "gamepad axis")!;
    check(pad.set_mappings("test mapping"), "forward gamepad mappings")!;
    pad.vibrate(0, 0.25f, 0.75f, 0.5f)!;
    check(vibrated && !@ok(pad.vibrate(0, 2, 0, 1)) && !@ok(pad.vibrate(0, 1, 1, -1)), "motor bounds")!;
    connected = false;
    defer connected = true;
    check(!pad.down(0, RIGHT_FACE_DOWN) && !@ok(pad.name(0)) && !@ok(pad.axis_count(0)) &&
        !@ok(pad.axis_movement(0, LEFT_X)) && !@ok(pad.vibrate(0, 1, 1, 1)), "recheck disconnected pad")!;
}

fn void? exercise_touch(Touch* touch) @local
{
    check(touch.get_count() == 2 && touch.get_x()! == 13 && touch.get_y()! == 42, "primary touch")!;
    check(touch.id(1)! == 93 && touch.position(1)!.y == 17.5f, "second touch and stable ID")!;
    check(!@ok(touch.id(-1)) && !@ok(touch.position(2)), "check touch bounds")!;
    points = 0;
    defer points = 2;
    check(!@ok(touch.get_x()) && !@ok(touch.get_y()) && !@ok(touch.id(0)), "no stale primary touch")!;
    check(touch.get_gesture() == PINCH_OUT && touch.detected(PINCH_OUT), "translate gesture flag")!;
    touch.set_gesture_enabled(PINCH_OUT, false)!;
    touch.set_gesture_enabled(DOUBLE_TAP, false)!;
    check(touch.get_gesture() == NONE && !touch.detected(PINCH_OUT) && gestures == 509, "compose filters")!;
    touch.set_gesture_enabled(PINCH_OUT, true)!;
    check(touch.detected(PINCH_OUT) && gestures == 1021 && !@ok(touch.set_gesture_enabled(NONE, true)),
        "enable one gesture")!;
    touch.reset();
    check(gestures == 1023, "restore gesture defaults")!;
    check(touch.get_hold_duration() == 0.5f && touch.drag_vector().x == 4 && touch.get_drag_angle() == 90 &&
        touch.pinch_vector().y == 8 && touch.get_pinch_angle() == 180, "gesture measurements")!;
}

fn void? exercise_cursor(Cursor* pointer) @local
{
    pointer.set_shape(POINTING_HAND)!;
    check(shape == 4 && pointer.get_on_screen(), "select cursor shape")!;
    pointer.hide()!;
    check(pointer.get_hidden() && !captured, "hide without capture")!;
    pointer.show()!;
    check(!pointer.get_hidden(), "show cursor")!;
    pointer.disable()!;
    check(captured && pointer.get_hidden(), "capture cursor")!;
    pointer.enable()!;
    check(!captured && !pointer.get_hidden(), "release cursor")!;
}

fn void? check(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("input: %s", message);
        return FAILED~;
    }
}

// The suite runner uses test doubles for raylib. Only this test opens a simulated window.
bool ready @local;
Vec2 cursor @local;

fn bool window_ready() @export("IsWindowReady") => ready;
fn Vec2 position() @export("GetMousePosition") => cursor;
fn Vec2 delta() @export("GetMouseDelta") => { 3, -5 };
fn Vec2 wheel() @export("GetMouseWheelMoveV") => { 0, 1 };
fn float wheel_move() @export("GetMouseWheelMove") => 1;
fn void move(int x, int y) @export("SetMousePosition")
{
    assert(ready);
    cursor = { (float)x, (float)y };
}

fn bool pressed(int key) @export("IsKeyPressed") => false;
fn bool repeated(int key) @export("IsKeyPressedRepeat") => false;
fn bool down(int key) @export("IsKeyDown") => key == 65; // Raylib KEY_A
fn bool released(int key) @export("IsKeyReleased") => false;
fn bool up(int key) @export("IsKeyUp") => !down(key);
fn bool mouse_pressed(int button) @export("IsMouseButtonPressed") => false;
fn bool mouse_down(int button) @export("IsMouseButtonDown") => button == 1;
fn bool mouse_released(int button) @export("IsMouseButtonReleased") => false;
fn bool mouse_up(int button) @export("IsMouseButtonUp") => !mouse_down(button);

int exit_key @local;
int queued_key @local;
int queued_char @local;

fn ZString key_name(int key) @export("GetKeyName") => key == 65 ? (ZString)"q" : null;
fn void set_exit_key(int key) @export("SetExitKey") => exit_key = key;
fn int next_key() @export("GetKeyPressed")
{
    defer queued_key = 0;
    return queued_key;
}
fn int next_char() @export("GetCharPressed")
{
    defer queued_char = 0;
    return queued_char;
}

bool connected @local = true;
bool vibrated @local;

fn bool pad_available(int index) @export("IsGamepadAvailable")
{
    assert(index >= 0);
    return index == 0 && connected;
}
fn ZString pad_name(int index) @export("GetGamepadName")
{
    assert(pad_available(index));
    return "Test pad";
}
fn bool pad_pressed(int index, int button) @export("IsGamepadButtonPressed") => index == 0 && button == 7;
fn bool pad_down(int index, int button) @export("IsGamepadButtonDown") => pad_pressed(index, button);
fn bool pad_released(int index, int button) @export("IsGamepadButtonReleased") => index == 0 && button == 16;
fn bool pad_up(int index, int button) @export("IsGamepadButtonUp") => pad_released(index, button);
fn int last_button() @export("GetGamepadButtonPressed") => 7;
fn int axis_count(int index) @export("GetGamepadAxisCount")
{
    assert(pad_available(index));
    return 6;
}
fn float axis_movement(int index, int axis) @export("GetGamepadAxisMovement") => index == 0 && axis == 5 ? 0.75f : 0;
fn int mappings(ZString text) @export("SetGamepadMappings") => text.str_view() == "test mapping" ? 1 : 0;
fn void vibration(int index, float left, float right, float duration) @export("SetGamepadVibration")
{
    vibrated = index == 0 && left == 0.25f && right == 0.75f && duration == 0.5f;
}

int points @local = 2;
uint gestures @local = 1023;

fn int touch_count() @export("GetTouchPointCount") => points;
fn int touch_x() @export("GetTouchX") => 13;
fn int touch_y() @export("GetTouchY") => 42;
fn int touch_id(int index) @export("GetTouchPointId")
{
    assert(index >= 0 && index < points);
    return 92 + index;
}
fn Vec2 touch_position(int index) @export("GetTouchPosition")
{
    assert(index >= 0 && index < points);
    if (index == 0) return { 13, 42 };
    return { 25, 17.5f };
}
fn void set_gestures(uint flags) @export("SetGesturesEnabled") => gestures = flags;
fn bool gesture_detected(uint gesture) @export("IsGestureDetected") => (gestures & 512) == gesture;
fn int gesture() @export("GetGestureDetected") => (int)(gestures & 512);
fn float hold_duration() @export("GetGestureHoldDuration") => 0.5f;
fn Vec2 drag_vector() @export("GetGestureDragVector") => { 4, 5 };
fn float drag_angle() @export("GetGestureDragAngle") => 90;
fn Vec2 pinch_vector() @export("GetGesturePinchVector") => { 7, 8 };
fn float pinch_angle() @export("GetGesturePinchAngle") => 180;

int shape @local;
bool hidden @local;
bool captured @local;

fn bool cursor_hidden() @export("IsCursorHidden") => hidden;
fn bool cursor_on_screen() @export("IsCursorOnScreen") => ready;
fn void cursor_shape(int value) @export("SetMouseCursor") => shape = value;
fn void show() @export("ShowCursor") => hidden = false;
fn void hide() @export("HideCursor") => hidden = true;
fn void disable() @export("DisableCursor") => captured = hidden = true;
fn void enable() @export("EnableCursor") => captured = hidden = false;
