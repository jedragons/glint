module glint::modules::audio;

struct Device
{
    bool open;
    bool owns_device;
}

extern fn bool open(Allocator* alloc, Device* device, uint buffer_size) @cname("gaudio_Device_open");
extern fn void close(Device* device) @cname("gaudio_Device_close");
extern fn bool ready(Device* device) @cname("gaudio_Device_ready");
