module glint::platform::audio;

extern fn bool ready() @cname("gplatform_audio_ready");
extern fn void open(int buffer_size) @cname("gplatform_audio_open");
extern fn void close() @cname("gplatform_audio_close");
