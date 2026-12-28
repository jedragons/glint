module glint::modules::names;
import glint::ecs;

extern fn bool set(Entity entity, ZString name) @cname("gname_set");
extern fn ZString get(Entity entity) @cname("gname_get");
extern fn Entity find(World* world, ZString name) @cname("gname_find");
extern fn bool exists(World* world, ZString name) @cname("gname_exists");
extern fn bool rename(Entity entity, ZString new_name) @cname("gname_rename");
extern fn bool remove(Entity entity) @cname("gname_remove");
