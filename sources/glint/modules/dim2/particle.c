#include "./dim2_internal.h"
#include <glint/modules/render/render.h>
#include <math.h>
#include <stdlib.h>

static float gdim2__random_float(void) {
    return (float)rand() / (float)RAND_MAX;
}

void gdim2__particle_update(gdim2_ParticleEmitter* em, gdim2_Transform2D* transform, float dt) {
    if (em == NULL || transform == NULL) return;

    em->accumulator += dt * em->rate;
    while (em->accumulator >= 1.0f && em->count < em->limit) {
        gdim2_Particle* p = &em->items[em->count++];
        float angle = gdim2__random_float() * 6.2831853f;
        float speed = em->velocity_min + gdim2__random_float() * (em->velocity_max - em->velocity_min);
        *p = (gdim2_Particle) {
            .position = transform->position,
            .velocity = {cosf(angle) * speed, sinf(angle) * speed},
            .age = 0.0f,
            .lifetime = em->lifetime,
            .rotation = 0.0f,
            .size = 1.0f,
            .color = {.r = 255, .g = 255, .b = 255, .a = 255},
            .frame_index = 0,
        };
        em->accumulator -= 1.0f;
    }
    if (em->count >= em->limit) em->accumulator = 0.0f;

    for (size_t i = 0; i < em->count;) {
        gdim2_Particle* p = &em->items[i];
        p->position.x += p->velocity.x * dt;
        p->position.y += p->velocity.y * dt;
        p->velocity.y += em->gravity * dt;
        p->age += dt;
        float t = p->age / p->lifetime;
        p->color.a = (t >= 1.0f) ? 0 : (uint8_t)(255 * (1.0f - t));
        if (p->age >= p->lifetime) {
            em->items[i] = em->items[em->count - 1];
            em->count--;
        } else {
            i++;
        }
    }
}

void gdim2__particle_render(gdim2_ParticleEmitter* em, gvec2_Vec2 spawn_pos) {
    if (em == NULL || em->asset == NULL || em->frame_name == NULL) return;
    const gdim2_atlas_Frame* frame = gdim2_atlas_frame(&em->asset->atlas, em->frame_name);
    if (frame == NULL) return;
    for (size_t i = 0; i < em->count; i++) {
        gdim2_Particle* p = &em->items[i];
        grender_draw_texture_params(
            em->asset->texture->texture,
            (grender_TextureDrawParams) {
                .source = {.x = frame->x, .y = frame->y, .w = frame->width, .h = frame->height},
                .dest =
                    {.x = p->position.x, .y = p->position.y, .w = frame->width * p->size, .h = frame->height * p->size},
                .origin = {.x = 0, .y = 0},
                .rotation = p->rotation,
                .tint = p->color,
            }
        );
    }
}