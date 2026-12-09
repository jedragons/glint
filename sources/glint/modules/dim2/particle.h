#pragma once
#include <glint/math/color.h>
#include <glint/math/vec2.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct gdim2_Particle {
    gvec2_Vec2 position;
    gvec2_Vec2 velocity;
    float age;
    float lifetime;
    float rotation;
    float size;
    gcolor_Color color;
    uint32_t frame_index;
} gdim2_Particle;

#ifdef __cplusplus
}
#endif