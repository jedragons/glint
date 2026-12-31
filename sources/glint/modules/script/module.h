#pragma once

#include <glint/modules/script/behaviors.h>
#include <glint/runtime/modules.h>

#ifdef __cplusplus
extern "C" {
#endif

#define GSCRIPT_MODULE_NAME "glint.script"

/// Borrowed host VM. The host must keep it alive while modules use their bindings.
typedef struct gscript_LuaService {
    lua_State* lua;
} gscript_LuaService;

typedef struct gscript_Service {
    gscript_lua_Runtime* script;
    gscript_behavior_Behaviors* behaviors;
    bool module_owned;
    bool host_updates;
} gscript_Service;

gmod_Module gscript_module(void);

#ifdef __cplusplus
}
#endif
