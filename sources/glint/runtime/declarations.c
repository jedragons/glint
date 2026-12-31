#include "./declarations.h"

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct gdecl_Registry {
    galloc_Allocator* alloc;
    gdecl_Binder* modules;
    gdecl_Declaration* entries;
    size_t count;
    size_t capacity;
    bool binding;
    char error[512];
};

struct gdecl_Binder {
    gdecl_Registry* registry;
    gdecl_Binder* next;
    char name[];
};

static bool gdecl__fail(gdecl_Registry* registry, GLINT_PRINTF_STRING const char* fmt, ...) GLINT_PRINTF_FORMAT(2, 3);
static bool gdecl__named(const char* name);
static void gdecl__truncate(gdecl_Registry* registry, size_t count);
static bool gdecl__reserve(gdecl_Registry* registry);
static int gdecl__compare(const void* left, const void* right);
static bool gdecl__unique(gdecl_Registry* registry, size_t index);
static bool gdecl__has_name(const gdecl_Declaration* entry, const char* name);
static bool gdecl__references(gdecl_Registry* registry, const gdecl_Declaration* entry);
static bool gdecl__check(
    gdecl_Registry* registry,
    const gdecl_Declaration* entry,
    const char* member,
    const char* parameter,
    const gmeta_TypeDesc* type
);

gdecl_Registry* gdecl_Registry_new(galloc_Allocator* alloc) {
    if (alloc == NULL) {
        return NULL;
    }

    gdecl_Registry* registry = galloc_calloc(alloc, 1, sizeof(*registry));
    if (registry != NULL) {
        registry->alloc = alloc;
    }

    return registry;
}

void gdecl_Registry_free(gdecl_Registry* registry) {
    if (registry == NULL || registry->binding) {
        return;
    }

    gdecl__truncate(registry, 0);
    galloc_free(registry->alloc, registry->entries);
    while (registry->modules != NULL) {
        gdecl_Binder* module = registry->modules;
        registry->modules = module->next;
        galloc_free(registry->alloc, module);
    }
    galloc_free(registry->alloc, registry);
}

bool gdecl_Registry_bind(gdecl_Registry* registry, const gmod_Module* module) {
    if (registry == NULL || registry->binding) {
        return false;
    }

    registry->error[0] = '\0';

    if (module == NULL || module->abi_version != GMOD_ABI_VERSION || module->struct_size < sizeof(*module)) {
        return gdecl__fail(registry, "Invalid module descriptor or incompatible ABI");
    }
    if (!gdecl__named(module->name)) {
        return gdecl__fail(registry, "Missing module name");
    }
    if (module->bind == NULL) {
        return true;
    }

    for (const gdecl_Binder* bound = registry->modules; bound != NULL; bound = bound->next) {
        if (strcmp(bound->name, module->name) == 0) {
            return gdecl__fail(registry, "%s: module already bound", module->name);
        }
    }

    size_t size = strlen(module->name) + 1;
    gdecl_Binder* binder = NULL;
    if (size <= SIZE_MAX - sizeof(*binder)) {
        binder = galloc_alloc(registry->alloc, sizeof(*binder) + size);
    }
    if (binder == NULL) {
        return gdecl__fail(registry, "%s: out of memory", module->name);
    }

    memcpy(binder->name, module->name, size);
    binder->registry = registry;

    size_t first = registry->count;
    registry->binding = true;
    bool ok = module->bind(binder, module->user);
    registry->binding = false;
    if (!ok || registry->error[0] != '\0') {
        if (registry->error[0] == '\0') {
            gdecl__fail(registry, "%s: bind hook failed", binder->name);
        }

        gdecl__truncate(registry, first);
        galloc_free(registry->alloc, binder);
        return false;
    }

    // Keep one copy of the module name shared by all its declarations.
    binder->registry = NULL;
    binder->next = registry->modules;
    registry->modules = binder;
    return true;
}

bool gdecl_declare(gdecl_Binder* binder, const char* name, const gmeta_TypeDesc* type, const char* global_name) {
    if (binder == NULL || binder->registry == NULL) {
        return false;
    }

    gdecl_Registry* registry = binder->registry;
    if (registry->error[0] != '\0') {
        return false;
    }

    if (!gdecl__named(name) || type == NULL || !gdecl__named(type->name)) {
        return gdecl__fail(registry, "%s: missing public name or type descriptor", binder->name);
    }
    if (type->kind < GMETA_ENUM || type->kind > GMETA_SINGLETON) {
        return gdecl__fail(registry, "%s: invalid type for %s", binder->name, name);
    }
    if (global_name != NULL && (type->kind != GMETA_SINGLETON || !gdecl__named(global_name))) {
        return gdecl__fail(registry, "%s: invalid singleton global for %s", binder->name, name);
    }

    size_t size = strlen(name) + 1;
    size_t extra = global_name != NULL ? strlen(global_name) + 1 : 0;
    char* copy = NULL;
    if (size <= SIZE_MAX - extra && gdecl__reserve(registry)) {
        copy = galloc_alloc(registry->alloc, size + extra);
    }
    if (copy == NULL) {
        return gdecl__fail(registry, "%s: out of memory declaring %s", binder->name, name);
    }

    memcpy(copy, name, size);
    if (global_name != NULL) {
        memcpy(copy + size, global_name, extra);
    }

    registry->entries[registry->count] = (gdecl_Declaration) {
        .module_name = binder->name,
        .name = copy,
        .type = type,
        .global_name = global_name != NULL ? copy + size : NULL,
    };
    registry->count += 1;
    return true;
}

bool gdecl_Registry_resolve(gdecl_Registry* registry) {
    if (registry == NULL || registry->binding) {
        return false;
    }

    registry->error[0] = '\0';
    if (registry->count == 0) {
        return true;
    }

    qsort(registry->entries, registry->count, sizeof(*registry->entries), gdecl__compare);
    for (size_t i = 0; i < registry->count; i++) {
        if (!gdecl__unique(registry, i)) {
            return false;
        }
    }
    for (size_t i = 0; i < registry->count; i++) {
        if (!gdecl__references(registry, &registry->entries[i])) {
            return false;
        }
    }
    return true;
}

size_t gdecl_Registry_count(const gdecl_Registry* registry) {
    return registry != NULL ? registry->count : 0;
}

const gdecl_Declaration* gdecl_Registry_at(const gdecl_Registry* registry, size_t index) {
    if (registry == NULL || index >= registry->count) {
        return NULL;
    }

    return &registry->entries[index];
}

const gdecl_Declaration* gdecl_Registry_find(const gdecl_Registry* registry, const gmeta_TypeDesc* type) {
    if (registry == NULL) {
        return NULL;
    }
    for (size_t i = 0; i < registry->count; i++) {
        if (registry->entries[i].type == type) {
            return &registry->entries[i];
        }
    }
    return NULL;
}

const char* gdecl_Registry_error(const gdecl_Registry* registry) {
    return registry != NULL ? registry->error : "Missing declaration registry";
}

static bool gdecl__fail(gdecl_Registry* registry, const char* fmt, ...) {
    va_list args;
    va_start(args, fmt);
    vsnprintf(registry->error, sizeof(registry->error), fmt, args);
    va_end(args);
    return false;
}

static bool gdecl__named(const char* name) {
    return name != NULL && name[0] != '\0';
}

static void gdecl__truncate(gdecl_Registry* registry, size_t count) {
    while (registry->count > count) {
        registry->count -= 1;
        galloc_free(registry->alloc, (void*)registry->entries[registry->count].name);
    }
}

static bool gdecl__reserve(gdecl_Registry* registry) {
    if (registry->count < registry->capacity) {
        return true;
    }

    size_t capacity = registry->capacity == 0 ? 8 : registry->capacity * 2;
    if (capacity < registry->capacity || capacity > SIZE_MAX / sizeof(*registry->entries)) {
        return false;
    }

    gdecl_Declaration* entries = galloc_realloc(registry->alloc, registry->entries, capacity * sizeof(*entries));
    if (entries == NULL) {
        return false;
    }

    registry->entries = entries;
    registry->capacity = capacity;
    return true;
}

static int gdecl__compare(const void* left, const void* right) {
    const gdecl_Declaration* a = left;
    const gdecl_Declaration* b = right;
    int order = strcmp(a->name, b->name);
    return order != 0 ? order : strcmp(a->module_name, b->module_name);
}

static bool gdecl__unique(gdecl_Registry* registry, size_t index) {
    const gdecl_Declaration* entry = &registry->entries[index];
    if (entry->global_name != NULL && strcmp(entry->name, entry->global_name) == 0) {
        return gdecl__fail(registry, "%s.%s: singleton global duplicates type name", entry->module_name, entry->name);
    }

    for (size_t i = 0; i < index; i++) {
        const gdecl_Declaration* other = &registry->entries[i];
        const char* duplicate;
        if (gdecl__has_name(other, entry->name)) {
            duplicate = entry->name;
        } else if (entry->global_name != NULL && gdecl__has_name(other, entry->global_name)) {
            duplicate = entry->global_name;
        } else if (entry->type == other->type) {
            duplicate = entry->type->name;
        } else {
            continue;
        }

        return gdecl__fail(
            registry,
            "%s.%s and %s.%s: duplicate declaration '%s'",
            other->module_name,
            other->name,
            entry->module_name,
            entry->name,
            duplicate
        );
    }
    return true;
}

static bool gdecl__has_name(const gdecl_Declaration* entry, const char* name) {
    return strcmp(entry->name, name) == 0 || (entry->global_name != NULL && strcmp(entry->global_name, name) == 0);
}

static bool gdecl__references(gdecl_Registry* registry, const gdecl_Declaration* entry) {
    const gmeta_TypeDesc* type = entry->type;
    if ((type->field_count > 0 && type->fields == NULL) || (type->method_count > 0 && type->methods == NULL)) {
        return gdecl__fail(registry, "%s.%s: missing members", entry->module_name, entry->name);
    }
    for (size_t i = 0; i < type->field_count; i++) {
        const gmeta_Field* field = &type->fields[i];
        if (!gdecl__check(registry, entry, field->name, NULL, field->type)) {
            return false;
        }
    }
    for (size_t i = 0; i < type->method_count; i++) {
        const gmeta_Method* method = &type->methods[i];
        if (!gdecl__named(method->name) || (method->parameter_count > 0 && method->parameters == NULL)) {
            return gdecl__fail(registry, "%s.%s: invalid method", entry->module_name, entry->name);
        }
        for (size_t j = 0; j < method->parameter_count; j++) {
            const gmeta_Parameter* param = &method->parameters[j];
            if (!gdecl__check(registry, entry, method->name, param->name, param->type)) {
                return false;
            }
        }
        if (method->result != NULL && !gdecl__check(registry, entry, method->name, NULL, method->result)) {
            return false;
        }
    }
    return true;
}

static bool gdecl__check(
    gdecl_Registry* registry,
    const gdecl_Declaration* entry,
    const char* member,
    const char* parameter,
    const gmeta_TypeDesc* type
) {
    if (!gdecl__named(member)) {
        return gdecl__fail(registry, "%s.%s: unnamed member", entry->module_name, entry->name);
    }
    if (type != NULL && (type->kind <= GMETA_FLOAT || gdecl_Registry_find(registry, type) != NULL)) {
        return true;
    }

    const char* name = type != NULL && gdecl__named(type->name) ? type->name : "<unknown>";
    return gdecl__fail(
        registry,
        "%s.%s.%s%s%s: missing type '%s'",
        entry->module_name,
        entry->name,
        member,
        parameter != NULL ? "." : "",
        parameter != NULL ? parameter : "",
        name
    );
}
