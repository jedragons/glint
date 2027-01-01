#pragma once

/// Shared world clock advanced by glint_frame, or by a host driving modules directly.
typedef struct gtime_FrameTime {
    float delta;
} gtime_FrameTime;
