#pragma once

#include "./script.h"

#ifdef __cplusplus
extern "C" {
#endif

/// Bind entities, components and native @glint/ imports to a world. The world must outlive the state.
bool gscript_bindings_bind_world(gscript_Runtime* script, gecs_World* world);

/// Release fields after native destruction. The behavior manager does this
/// automatically while installed; standalone hosts must call it themselves.
void gscript_bindings_forget_entity(gscript_Runtime* script, gecs_Entity entity);

#ifdef __cplusplus
}
#endif
