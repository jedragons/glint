module glint::modules::input;
import glint::meta;
import glint::platform::input;
import glint::platform::window;
alias plat @local = module glint::platform::input;

struct Keyboard @Object("glint.input.Keyboard")
{
    char reserved @Ignore;
}

// The associated code is a platform constant, independent of the reflected ordinal.
enum KeyboardKey : (plat::KeyboardKey code)
{
    NULL          { NULL }, // No key pressed
    APOSTROPHE    { APOSTROPHE },
    COMMA         { COMMA },
    MINUS         { MINUS },
    PERIOD        { PERIOD },
    SLASH         { SLASH },
    ZERO          { ZERO },
    ONE           { ONE },
    TWO           { TWO },
    THREE         { THREE },
    FOUR          { FOUR },
    FIVE          { FIVE },
    SIX           { SIX },
    SEVEN         { SEVEN },
    EIGHT         { EIGHT },
    NINE          { NINE },
    SEMICOLON     { SEMICOLON },
    EQUAL         { EQUAL },
    A             { A },
    B             { B },
    C             { C },
    D             { D },
    E             { E },
    F             { F },
    G             { G },
    H             { H },
    I             { I },
    J             { J },
    K             { K },
    L             { L },
    M             { M },
    N             { N },
    O             { O },
    P             { P },
    Q             { Q },
    R             { R },
    S             { S },
    T             { T },
    U             { U },
    V             { V },
    W             { W },
    X             { X },
    Y             { Y },
    Z             { Z },
    LEFT_BRACKET  { LEFT_BRACKET },
    BACKSLASH     { BACKSLASH },
    RIGHT_BRACKET { RIGHT_BRACKET },
    GRAVE         { GRAVE },

    // Function keys
    SPACE         { SPACE },
    ESCAPE        { ESCAPE },
    ENTER         { ENTER },
    TAB           { TAB },
    BACKSPACE     { BACKSPACE },
    INSERT        { INSERT },
    DELETE        { DELETE },
    RIGHT         { RIGHT },
    LEFT          { LEFT },
    DOWN          { DOWN },
    UP            { UP },
    PAGE_UP       { PAGE_UP },
    PAGE_DOWN     { PAGE_DOWN },
    HOME          { HOME },
    END           { END },
    CAPS_LOCK     { CAPS_LOCK },
    SCROLL_LOCK   { SCROLL_LOCK },
    NUM_LOCK      { NUM_LOCK },
    PRINT_SCREEN  { PRINT_SCREEN },
    PAUSE         { PAUSE },
    F1            { F1 },
    F2            { F2 },
    F3            { F3 },
    F4            { F4 },
    F5            { F5 },
    F6            { F6 },
    F7            { F7 },
    F8            { F8 },
    F9            { F9 },
    F10           { F10 },
    F11           { F11 },
    F12           { F12 },
    LEFT_SHIFT    { LEFT_SHIFT },
    LEFT_CONTROL  { LEFT_CONTROL },
    LEFT_ALT      { LEFT_ALT },
    LEFT_SUPER    { LEFT_SUPER },
    RIGHT_SHIFT   { RIGHT_SHIFT },
    RIGHT_CONTROL { RIGHT_CONTROL },
    RIGHT_ALT     { RIGHT_ALT },
    RIGHT_SUPER   { RIGHT_SUPER },
    KB_MENU       { KB_MENU },

    // Keypad keys
    KP_0        { KP_0 },
    KP_1        { KP_1 },
    KP_2        { KP_2 },
    KP_3        { KP_3 },
    KP_4        { KP_4 },
    KP_5        { KP_5 },
    KP_6        { KP_6 },
    KP_7        { KP_7 },
    KP_8        { KP_8 },
    KP_9        { KP_9 },
    KP_DECIMAL  { KP_DECIMAL },
    KP_DIVIDE   { KP_DIVIDE },
    KP_MULTIPLY { KP_MULTIPLY },
    KP_SUBTRACT { KP_SUBTRACT },
    KP_ADD      { KP_ADD },
    KP_ENTER    { KP_ENTER },
    KP_EQUAL    { KP_EQUAL },

    // Android key buttons
    BACK        { BACK },
    MENU        { MENU },
    VOLUME_UP   { VOLUME_UP },
    VOLUME_DOWN { VOLUME_DOWN },
}

fn bool Keyboard.pressed(&self, KeyboardKey key) @Method => plat::is_key_pressed(key.code);
fn bool Keyboard.pressed_repeat(&self, KeyboardKey key) @Method => plat::is_key_pressed_repeat(key.code);
fn bool Keyboard.down(&self, KeyboardKey key) @Method => plat::is_key_down(key.code);
fn bool Keyboard.released(&self, KeyboardKey key) @Method => plat::is_key_released(key.code);
fn bool Keyboard.up(&self, KeyboardKey key) @Method => plat::is_key_up(key.code);

// A key without a printable name on this layout returns an empty string.
fn String Keyboard.name(&self, KeyboardKey key) @Method
{
    if (!window::ready() || key == NULL) return "";
    ZString name = plat::get_key_name(key.code);
    return name ? name.str_view() : "";
}

fn void Keyboard.set_exit_key(&self, KeyboardKey key) @Method => plat::set_exit_key(key.code);

// These consume separate queues. NULL and code point zero mark an empty queue.
fn KeyboardKey Keyboard.next_key(&self) @Method
{
    plat::KeyboardKey code = plat::get_key_pressed();
    foreach (key : KeyboardKey::values)
    {
        if (key.code == code) return key;
    }
    return NULL;
}

fn int Keyboard.next_char(&self) @Method => plat::get_char_pressed();
