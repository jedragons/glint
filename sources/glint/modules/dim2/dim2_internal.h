#pragma once

#include "./atlas.h"
#include "./dim2.h"
#include "./particle.h"
#include <glint/modules/texture/texture_asset.h>

typedef struct gdim2_bindings_State gdim2_bindings_State;

typedef struct gdim2__AtlasAsset {
    struct gdim2__AtlasAsset* next;
    char* path;
    bool dirty;
    gdim2_atlas_Atlas atlas;
    gtexture_Asset* texture;
} gdim2__AtlasAsset;

typedef struct gdim2__Sprite {
    gdim2__AtlasAsset* asset;
    const gdim2_atlas_Frame* frame;
} gdim2__Sprite;

typedef struct gdim2__AnimatedSprite {
    gdim2__AtlasAsset* asset;
    gdim2_atlas_AnimationPlayer player;
} gdim2__AnimatedSprite;

typedef struct gdim2_ParticleEmitter {
    // Настройки
    float rate;
    float lifetime;
    size_t limit;
    
    // Данные
    gdim2_Particle* items;
    size_t count;
    float accumulator;
    float gravity;
    float velocity_min;
    float velocity_max;
    
    // Текстура
    gdim2__AtlasAsset* asset;
    const char* frame_name;
} gdim2_ParticleEmitter;

struct gdim2_Dim2 {
    gecs_World* world;
    gvfs_Vfs* vfs;
    gecs_Component transform;
    gecs_Component sprite;
    gecs_Component animated;
    gecs_Component emitter;
    
    gdim2__AtlasAsset* assets;
    gasset_Cache* cache;
    bool owns_cache;
    gtexture_Assets* textures;
    bool owns_textures;
    gdim2_bindings_State* bindings;
};

#ifdef __cplusplus
extern "C" {
#endif

gdim2__AtlasAsset* gdim2__load_asset(galloc_Allocator alloc, gdim2_Dim2* dim2, const char* path);

gdim2_bindings_State* gdim2_bindings__new(galloc_Allocator alloc, gdim2_Dim2* dim2);

void gdim2_bindings__destroy(gdim2_bindings_State* bindings);

void gdim2__particle_update(gdim2_ParticleEmitter* emitter, gdim2_Transform2D* transform, float dt);
void gdim2__particle_render(gdim2_ParticleEmitter* emitter, gvec2_Vec2 spawn_pos);

#ifdef __cplusplus
}
#endif
