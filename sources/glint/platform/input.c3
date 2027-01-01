module glint::platform::input;
import glint::math;

// EndDrawing normally polls once per frame. Only poll manually for custom frame control.
extern fn void poll_input_events() @cname("PollInputEvents");

// Keyboard
extern fn bool is_key_pressed(KeyboardKey key) @cname("IsKeyPressed");
extern fn bool is_key_pressed_repeat(KeyboardKey key) @cname("IsKeyPressedRepeat");
extern fn bool is_key_down(KeyboardKey key) @cname("IsKeyDown");
extern fn bool is_key_released(KeyboardKey key) @cname("IsKeyReleased");
extern fn bool is_key_up(KeyboardKey key) @cname("IsKeyUp");
extern fn ZString get_key_name(KeyboardKey key) @cname("GetKeyName");
extern fn void set_exit_key(KeyboardKey key) @cname("SetExitKey");

// These consume separate queues. An empty queue returns KeyboardKey.NULL or code point 0.
extern fn KeyboardKey get_key_pressed() @cname("GetKeyPressed");
extern fn int get_char_pressed() @cname("GetCharPressed");

// Mouse
extern fn bool is_mouse_button_pressed(MouseButton button) @cname("IsMouseButtonPressed");
extern fn bool is_mouse_button_down(MouseButton button) @cname("IsMouseButtonDown");
extern fn bool is_mouse_button_released(MouseButton button) @cname("IsMouseButtonReleased");
extern fn bool is_mouse_button_up(MouseButton button) @cname("IsMouseButtonUp");
extern fn int get_mouse_x() @cname("GetMouseX");
extern fn int get_mouse_y() @cname("GetMouseY");
extern fn Vec2 get_mouse_position() @cname("GetMousePosition");
extern fn Vec2 get_mouse_delta() @cname("GetMouseDelta");
extern fn void set_mouse_position(int x, int y) @cname("SetMousePosition");
extern fn float get_mouse_wheel_move() @cname("GetMouseWheelMove");
extern fn Vec2 get_mouse_wheel_move_v() @cname("GetMouseWheelMoveV");

// Cursor
extern fn void set_mouse_cursor(MouseCursor cursor) @cname("SetMouseCursor");
extern fn void show_cursor() @cname("ShowCursor");
extern fn void hide_cursor() @cname("HideCursor");
extern fn bool is_cursor_hidden() @cname("IsCursorHidden");
extern fn void enable_cursor() @cname("EnableCursor");
extern fn void disable_cursor() @cname("DisableCursor");
extern fn bool is_cursor_on_screen() @cname("IsCursorOnScreen");

// Gamepads
extern fn bool is_gamepad_available(int gamepad) @cname("IsGamepadAvailable");
extern fn ZString get_gamepad_name(int gamepad) @cname("GetGamepadName");
extern fn bool is_gamepad_button_pressed(int gamepad, GamepadButton button) @cname("IsGamepadButtonPressed");
extern fn bool is_gamepad_button_down(int gamepad, GamepadButton button) @cname("IsGamepadButtonDown");
extern fn bool is_gamepad_button_released(int gamepad, GamepadButton button) @cname("IsGamepadButtonReleased");
extern fn bool is_gamepad_button_up(int gamepad, GamepadButton button) @cname("IsGamepadButtonUp");
extern fn GamepadButton get_gamepad_button_pressed() @cname("GetGamepadButtonPressed");
extern fn int get_gamepad_axis_count(int gamepad) @cname("GetGamepadAxisCount");
extern fn float get_gamepad_axis_movement(int gamepad, GamepadAxis axis) @cname("GetGamepadAxisMovement");
extern fn int set_gamepad_mappings(ZString mappings) @cname("SetGamepadMappings");
extern fn void set_gamepad_vibration(int gamepad, float left, float right, float duration) @cname("SetGamepadVibration");

// Touch
extern fn int get_touch_x() @cname("GetTouchX");
extern fn int get_touch_y() @cname("GetTouchY");
extern fn Vec2 get_touch_position(int index) @cname("GetTouchPosition");
extern fn int get_touch_point_id(int index) @cname("GetTouchPointId");
extern fn int get_touch_point_count() @cname("GetTouchPointCount");

// Gestures
extern fn void set_gestures_enabled(uint flags) @cname("SetGesturesEnabled");
extern fn bool is_gesture_detected(Gesture gesture) @cname("IsGestureDetected");
extern fn int get_gesture_detected() @cname("GetGestureDetected");
extern fn float get_gesture_hold_duration() @cname("GetGestureHoldDuration");
extern fn Vec2 get_gesture_drag_vector() @cname("GetGestureDragVector");
extern fn float get_gesture_drag_angle() @cname("GetGestureDragAngle");
extern fn Vec2 get_gesture_pinch_vector() @cname("GetGesturePinchVector");
extern fn float get_gesture_pinch_angle() @cname("GetGesturePinchAngle");

// Match the key codes in vendor/raylib/src/raylib.h, including the gaps.
constset KeyboardKey : int
{
    NULL = 0,
    SPACE = 32,
    APOSTROPHE = 39,
    COMMA = 44,
    MINUS = 45,
    PERIOD = 46,
    SLASH = 47,
    ZERO = 48,
    ONE = 49,
    TWO = 50,
    THREE = 51,
    FOUR = 52,
    FIVE = 53,
    SIX = 54,
    SEVEN = 55,
    EIGHT = 56,
    NINE = 57,
    SEMICOLON = 59,
    EQUAL = 61,
    A = 65,
    B = 66,
    C = 67,
    D = 68,
    E = 69,
    F = 70,
    G = 71,
    H = 72,
    I = 73,
    J = 74,
    K = 75,
    L = 76,
    M = 77,
    N = 78,
    O = 79,
    P = 80,
    Q = 81,
    R = 82,
    S = 83,
    T = 84,
    U = 85,
    V = 86,
    W = 87,
    X = 88,
    Y = 89,
    Z = 90,
    LEFT_BRACKET = 91,
    BACKSLASH = 92,
    RIGHT_BRACKET = 93,
    GRAVE = 96,

    ESCAPE = 256,
    ENTER = 257,
    TAB = 258,
    BACKSPACE = 259,
    INSERT = 260,
    DELETE = 261,
    RIGHT = 262,
    LEFT = 263,
    DOWN = 264,
    UP = 265,
    PAGE_UP = 266,
    PAGE_DOWN = 267,
    HOME = 268,
    END = 269,
    CAPS_LOCK = 280,
    SCROLL_LOCK = 281,
    NUM_LOCK = 282,
    PRINT_SCREEN = 283,
    PAUSE = 284,
    F1 = 290,
    F2 = 291,
    F3 = 292,
    F4 = 293,
    F5 = 294,
    F6 = 295,
    F7 = 296,
    F8 = 297,
    F9 = 298,
    F10 = 299,
    F11 = 300,
    F12 = 301,

    KP_0 = 320,
    KP_1 = 321,
    KP_2 = 322,
    KP_3 = 323,
    KP_4 = 324,
    KP_5 = 325,
    KP_6 = 326,
    KP_7 = 327,
    KP_8 = 328,
    KP_9 = 329,
    KP_DECIMAL = 330,
    KP_DIVIDE = 331,
    KP_MULTIPLY = 332,
    KP_SUBTRACT = 333,
    KP_ADD = 334,
    KP_ENTER = 335,
    KP_EQUAL = 336,

    LEFT_SHIFT = 340,
    LEFT_CONTROL = 341,
    LEFT_ALT = 342,
    LEFT_SUPER = 343,
    RIGHT_SHIFT = 344,
    RIGHT_CONTROL = 345,
    RIGHT_ALT = 346,
    RIGHT_SUPER = 347,
    KB_MENU = 348,

    // Android
    BACK = 4,
    MENU = 5,
    VOLUME_UP = 24,
    VOLUME_DOWN = 25,
}

constset MouseButton : int
{
    LEFT = 0,
    RIGHT = 1,
    MIDDLE = 2,
    SIDE = 3,
    EXTRA = 4,
    FORWARD = 5,
    BACK = 6,
}

constset MouseCursor : int
{
    DEFAULT = 0,
    ARROW = 1,
    IBEAM = 2,
    CROSSHAIR = 3,
    POINTING_HAND = 4,
    RESIZE_EW = 5,
    RESIZE_NS = 6,
    RESIZE_NWSE = 7,
    RESIZE_NESW = 8,
    RESIZE_ALL = 9,
    NOT_ALLOWED = 10,
}

constset GamepadButton : int
{
    UNKNOWN = 0,
    LEFT_FACE_UP = 1,
    LEFT_FACE_RIGHT = 2,
    LEFT_FACE_DOWN = 3,
    LEFT_FACE_LEFT = 4,
    RIGHT_FACE_UP = 5,
    RIGHT_FACE_RIGHT = 6,
    RIGHT_FACE_DOWN = 7,
    RIGHT_FACE_LEFT = 8,
    LEFT_TRIGGER_1 = 9,
    LEFT_TRIGGER_2 = 10,
    RIGHT_TRIGGER_1 = 11,
    RIGHT_TRIGGER_2 = 12,
    MIDDLE_LEFT = 13,
    MIDDLE = 14,
    MIDDLE_RIGHT = 15,
    LEFT_THUMB = 16,
    RIGHT_THUMB = 17,
}

constset GamepadAxis : int
{
    LEFT_X = 0,
    LEFT_Y = 1,
    RIGHT_X = 2,
    RIGHT_Y = 3,
    LEFT_TRIGGER = 4,
    RIGHT_TRIGGER = 5,
}

constset Gesture : inline uint
{
    NONE = 0,
    TAP = 1,
    DOUBLETAP = 2,
    HOLD = 4,
    DRAG = 8,
    SWIPE_RIGHT = 16,
    SWIPE_LEFT = 32,
    SWIPE_UP = 64,
    SWIPE_DOWN = 128,
    PINCH_IN = 256,
    PINCH_OUT = 512,
}
