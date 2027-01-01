#include <glint/platform/windowing.h>

int gtest_window_bindings(const char* root);

static int window_open_calls;
static int window_close_calls;

int main(int argc, char** argv) {
    if (argc != 2 || gtest_window_bindings(argv[1]) != 0) {
        return 1;
    }

    return window_open_calls == 1 && window_close_calls == 0 ? 0 : 1;
}

bool gplatform_window_open(int width, int height, const char* title, bool vsync, bool resizable, int fps) {
    window_open_calls += 1;
    return false;
}

void gplatform_window_close(void) {
    window_close_calls += 1;
}

float gplatform_frame_time(void) {
    return 0.5f;
}

double gplatform_time(void) {
    return 123.5;
}

int gplatform_width(void) {
    return 800;
}

int gplatform_height(void) {
    return 600;
}
