module glint::modules::input;
import glint::ecs;
import glint::meta;

struct Input @Singleton("glint.input")
{
    Keyboard keyboard @Ignore;
    Mouse mouse @Ignore;
    Gamepad gamepad @Ignore;
    Touch touch @Ignore;
    Cursor cursor @Ignore;
}

fn void Input.init(&self, World* world) @Constructor
{
    self.mouse = { .scale_x = 1.0f, .scale_y = 1.0f };
    self.touch.init();
}

fn void Input.destroy(&self) @Destructor => self.touch.reset();

fn Keyboard* Input.get_keyboard(&self) @Get("key") => &self.keyboard;
fn Mouse* Input.get_mouse(&self) @Get("mouse") => &self.mouse;
fn Gamepad* Input.get_gamepad(&self) @Get("gamepad") => &self.gamepad;
fn Touch* Input.get_touch(&self) @Get("touch") => &self.touch;
fn Cursor* Input.get_cursor(&self) @Get("cursor") => &self.cursor;
