#pragma once

#include <glint/runtime/modules.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Install Vec2, Rect and Color in the host VM or the VM provided by glint.window.
gmod_Module gmath_module(void);

#ifdef __cplusplus
}
#endif
