module glint::modules::dim2;
import glint::core, glint::ecs, glint::modules::script, glint::modules::types, luau, libc;

<* Native owner shared by the module and each VM installation. *>
struct Bindings @private
{
    Allocator* allocator;
    Dim2* dim;
    usz references;
}

struct Handle @local
{
    Bindings* bindings;
}

struct TransformRef @local @tag("luau", "glint.Transform2D")
{
    Bindings* bindings;
    Id entity;
    Transform* storage;
}

enum Field @local { POSITION, SCALE, ORIGIN }
faultdef NO_FIELD;

struct VectorRef @local @tag("luau", "glint.Transform2D.Vector")
{
    TransformRef* parent;
    Field field;
}

struct AtlasValue @local @tag("luau", "glint.Atlas")
{
    AtlasAsset* asset;
}

struct SpriteValue @local @tag("luau", "glint.SpriteValue")
{
    AtlasAsset* asset;
    ZString name;
}

struct AnimatedValue @local @tag("luau", "glint.AnimatedSpriteValue")
{
    AtlasAsset* asset;
    ZString name;
    usz current_frame;
    float time;
}

fn Bindings* new_bindings(Allocator* allocator, Dim2* dim) @export("gdim2_bindings__new")
{
    Bindings* bindings = core::alloc(allocator, Bindings::size);
    if (bindings) *bindings = { allocator, dim, 1 };
    return bindings;
}

<* Invalidate outstanding views before freeing native module storage. *>
fn void destroy_bindings(Bindings* bindings) @export("gdim2_bindings__destroy")
{
    bindings.dim = null;
    bindings.release();
}

<*
 The allocator must outlive the last VM holding a handle.
 @require self.references > 0 : "A 2D handle can release its reference only once."
*>
fn void Bindings.release(&self)
{
    if (!--self.references) core::free(self.allocator, self);
}

fn void release_handle(State* l, void* data) @local
{
    Handle* handle = data;
    if (handle.bindings) handle.bindings.release();
}

struct BindArgs @local
{
    Allocator* allocator;
    Dim2* dim;
}

fn bool install(Allocator* allocator, Dim2* dim, State* l) @export("gdim2_bindings_install")
{
    if (!dim || !l) return false;
    BindArgs args = { allocator, dim };
    return @ok(l.protect(&install_protected, &args));
}

fn int install_protected(State* l) @local
{
    BindArgs* args = l.context();
    if (!bind(args.allocator, args.dim, l)) l.raise("could not register 2D bindings");
    return 0;
}

<* Keep one reference per installation. Each saved constructor retains its own context. *>
fn bool bind(Allocator* allocator, Dim2* dim, State* l) @export("gdim2_bindings_bind")
{
    if (!dim || !l || dim.bindings.references == usz::max) return false;
    Handle* handle = l.new_userdata(Handle, destroy: &release_handle);
    handle.bindings = dim.bindings;
    handle.bindings.references++;
    int context = l.top();

    l.register_type(TransformRef, { { "__index", &transform_index }, { "__newindex", &transform_newindex } });
    l.new_metatable(VectorRef::get_tag("luau"));
    types::install_vec2_ops(allocator, l, -1);
    l.methods({ { "__index", &vector_index }, { "__newindex", &vector_newindex } });
    l.pop();

    l.new_metatable(AtlasValue::get_tag("luau"));
    l.new_table();
    l.methods({ { "sprite", &atlas_sprite }, { "animation", &atlas_animation } }, context);
    l.set_field(-2, "__index");
    l.pop();
    l.register_type(SpriteValue, {});
    l.register_type(AnimatedValue, {});

    l.namespace("Transform2D", {
        { "new", &transform_new }, { "set", &transform_set }, { "get", &transform_get },
        { "has", &transform_has }, { "remove", &transform_remove },
    }, context);
    l.namespace("Atlas", { { "load", &atlas_load } }, context);
    l.namespace("Sprite", {
        { "load", &sprite_load }, { "set", &sprite_set }, { "get", &sprite_get },
        { "has", &sprite_has }, { "remove", &sprite_remove },
    }, context);
    l.namespace("AnimatedSprite", {
        { "load", &animated_load }, { "set", &animated_set }, { "get", &animated_get },
        { "has", &animated_has }, { "remove", &animated_remove },
    }, context);
    l.pop();
    return true;
}

fn Dim2* Bindings.live(&self, State* l)
{
    if (!self.dim) l.raise("2D module is no longer available");
    return self.dim;
}

fn Dim2* module_for(State* l) @local
{
    Handle* handle = l.capture();
    return handle.bindings.live(l);
}

<* Only standalone transforms have inline storage. Always resolve live components after pool moves. *>
fn Transform* TransformRef.resolve(&self, State* l)
{
    Dim2* dim = self.bindings.live(l);
    if (self.storage) return self.storage;
    Entity entity = { dim.world, self.entity };
    if (!entity.alive()) l.raise("Entity is no longer valid");
    Transform* transform = entity.get(dim.transform);
    if (!transform) l.raise("Transform2D component no longer exists");
    return transform;
}

fn Vec2* Transform.vector(&self, Field field)
{
    switch (field)
    {
        case POSITION: return &self.position;
        case SCALE: return &self.scale;
        case ORIGIN: return &self.origin;
    }
}

fn Vec2 read_vector(State* l, Dim2* dim, int index) @local
{
    VectorRef* ref = l.test_userdata(VectorRef, index);
    if (ref)
    {
        if (ref.parent.bindings.live(l) != dim) l.raise("Vec2 belongs to a different 2D module");
        return *ref.parent.resolve(l).vector(ref.field);
    }
    l.check_table(index);
    return l.check(Vec2, index);
}

fn int vector_index(State* l) @local
{
    VectorRef* ref = l.check_userdata(VectorRef, 1);
    Vec2 value = *ref.parent.resolve(l).vector(ref.field);
    switch (l.check_string(2))
    {
        case "x": l.push(value.x);
        case "y": l.push(value.y);
        default:
            l.get_metatable(VectorRef::get_tag("luau"));
            l.get_field(-1, "__vec2_methods");
            l.get_field(-1, l.check_zstring(2));
    }
    return 1;
}

fn int vector_newindex(State* l) @local
{
    VectorRef* ref = l.check_userdata(VectorRef, 1);
    String key = l.check_string(2);
    float value = l.check_float(3);
    Vec2* vector = ref.parent.resolve(l).vector(ref.field);
    switch (key)
    {
        case "x": vector.x = value;
        case "y": vector.y = value;
        default: l.raisef("unknown Vec2 field '%s'", l.check_zstring(2));
    }
    return 0;
}

fn Field? vector_field(String key) @local
{
    switch (key)
    {
        case "position": return POSITION;
        case "scale": return SCALE;
        case "origin": return ORIGIN;
        default: return NO_FIELD~;
    }
}

fn int transform_index(State* l) @local
{
    TransformRef* ref = l.check_userdata(TransformRef, 1);
    String key = l.check_string(2);
    Transform* transform = ref.resolve(l);
    if (key == "rotation")
    {
        l.push(transform.rotation);
    }
    else if (try field = vector_field(key))
    {
        VectorRef* view = l.new_userdata(VectorRef);
        *view = { ref, field };
        l.retain_owner(1);
    }
    else
    {
        l.push_nil();
    }
    return 1;
}

fn int transform_newindex(State* l) @local
{
    TransformRef* ref = l.check_userdata(TransformRef, 1);
    Dim2* dim = ref.bindings.live(l);
    String key = l.check_string(2);
    if (key == "rotation")
    {
        float value = l.check_float(3);
        ref.resolve(l).rotation = value;
    }
    else if (try field = vector_field(key))
    {
        // Reading a table can call back into Luau and relocate the target component.
        Vec2 value = read_vector(l, dim, 3);
        *ref.resolve(l).vector(field) = value;
    }
    else
    {
        l.raisef("unknown Transform2D field '%s'", l.check_zstring(2));
    }
    return 0;
}

fn Transform read_transform(State* l, Dim2* dim, int first) @local
{
    Transform value;
    value.position = read_vector(l, dim, first);
    value.scale = read_vector(l, dim, first + 1);
    value.origin = read_vector(l, dim, first + 2);
    value.rotation = l.check_float(first + 3);
    return value;
}

fn int transform_new(State* l) @local
{
    Dim2* dim = module_for(l);
    Transform value = { .scale = { 1, 1 } };
    switch (l.top())
    {
        case 0: break;
        case 4: value = read_transform(l, dim, 1);
        default: l.raise("Transform2D.new expects no arguments or position, scale, origin, rotation");
    }
    TransformRef* ref = l.new_userdata(TransformRef, Transform::size);
    ref.bindings = dim.bindings;
    ref.storage = (Transform*)(ref + 1);
    *ref.storage = value;
    l.retain_owner(luau::upvalue());
    return 1;
}

fn TransformRef* push_transform(State* l, Dim2* dim, Entity entity) @local
{
    TransformRef* ref = l.new_userdata(TransformRef);
    ref.bindings = dim.bindings;
    ref.entity = entity.id;
    l.retain_owner(luau::upvalue());
    return ref;
}

fn int transform_set(State* l) @local
{
    Dim2* dim = module_for(l);
    Entity entity = script::check_live_entity(l, dim.world);
    Transform value = { .scale = { 1, 1 } };
    TransformRef* ref = l.test_userdata(TransformRef, 2);
    if (ref)
    {
        if (ref.bindings.live(l) != dim) l.raise("Transform2D belongs to a different 2D module");
        value = *ref.resolve(l);
    }
    else if (!l.absent(2))
    {
        value = read_transform(l, dim, 2);
    }
    push_transform(l, dim, entity);
    if (!entity.set(dim.transform, &value)) l.raise("could not allocate Transform2D component");
    return 1;
}

fn int transform_get(State* l) @local
{
    Dim2* dim = module_for(l);
    Entity entity = script::check_live_entity(l, dim.world);
    push_transform(l, dim, entity).resolve(l);
    return 1;
}

fn int has(State* l, Component component) @local
{
    l.push(script::check_live_entity(l, module_for(l).world).get(component) != null);
    return 1;
}

fn int remove(State* l, Component component) @local
{
    script::check_live_entity(l, module_for(l).world).remove(component);
    return 0;
}

fn int transform_has(State* l) @local => has(l, module_for(l).transform);
fn int transform_remove(State* l) @local => remove(l, module_for(l).transform);
fn int sprite_has(State* l) @local => has(l, module_for(l).sprite);
fn int sprite_remove(State* l) @local => remove(l, module_for(l).sprite);
fn int animated_has(State* l) @local => has(l, module_for(l).animated);
fn int animated_remove(State* l) @local => remove(l, module_for(l).animated);

<* Check the owner before comparing asset addresses, which can be reused after module teardown. *>
fn void check_asset(State* l, Dim2* dim, int index, AtlasAsset* asset) @local
{
    l.push_owner(index);
    Handle* owner = l.pointer(-1);
    if (!owner || owner.bindings != dim.bindings) l.raise("Atlas belongs to a different 2D module");
    l.pop();
    for (AtlasAsset* it = dim.assets; it; it = it.next)
    {
        if (it == asset) return;
    }
    l.raise("Atlas is no longer available");
}

<* Copy the name into the userdata. Frame and animation pointers expire on reload. *>
macro snapshot(State* l, $Type, AtlasAsset* asset, ZString name) @local
{
    usz size = (usz)name.len() + 1;
    $Type* value = l.new_userdata($Type, size);
    value.asset = asset;
    value.name = (ZString)(value + 1);
    libc::memcpy(value.name, name, size);
    l.retain_owner(luau::upvalue());
    return value;
}

fn int atlas_load(State* l) @local
{
    Dim2* dim = module_for(l);
    ZString path = l.check_zstring(1);
    AtlasAsset* asset = load_asset(dim.bindings.allocator, dim, path);
    if (!asset) l.raisef("could not load atlas '%s'", path);
    l.new_userdata(AtlasValue).asset = asset;
    l.retain_owner(luau::upvalue());
    return 1;
}

fn AtlasAsset* check_atlas(State* l) @local
{
    Dim2* dim = module_for(l);
    AtlasAsset* asset = l.check_userdata(AtlasValue, 1).asset;
    check_asset(l, dim, 1, asset);
    return asset;
}

fn int atlas_sprite(State* l) @local
{
    AtlasAsset* asset = check_atlas(l);
    ZString name = l.check_zstring(2);
    if (!find_frame(&asset.atlas, name)) l.raisef("atlas '%s' has no sprite '%s'", asset.path, name);
    snapshot(l, SpriteValue, asset, name);
    return 1;
}

fn int atlas_animation(State* l) @local
{
    AtlasAsset* asset = check_atlas(l);
    ZString name = l.check_zstring(2);
    Animation* animation = find_animation(&asset.atlas, name);
    if (!animation) l.raisef("atlas '%s' has no animation '%s'", asset.path, name);
    snapshot(l, AnimatedValue, asset, animation.name);
    return 1;
}

<* Validate the entire input before replacing an existing sprite component. *>
fn Sprite read_sprite(State* l, Dim2* dim, int index, SpriteValue* value = null) @local
{
    AtlasAsset* asset;
    ZString name, path;
    if (value)
    {
        asset = value.asset;
        check_asset(l, dim, index, asset);
        name = value.name;
        path = asset.path;
    }
    else
    {
        path = l.check_zstring(index);
        name = l.check_zstring(index + 1);
        asset = load_asset(dim.bindings.allocator, dim, path);
    }
    Frame* frame = asset ? find_frame(&asset.atlas, name) : null;
    if (!frame) l.raisef("could not load sprite '%s' from atlas '%s'", name, path);
    return { asset, frame };
}

<* Resolve a saved animation by name and keep the playback position if the frame still exists. *>
fn AnimatedSprite read_animated(State* l, Dim2* dim, int index, AnimatedValue* value = null) @local
{
    AtlasAsset* asset;
    ZString name, path;
    if (value)
    {
        asset = value.asset;
        check_asset(l, dim, index, asset);
        name = value.name;
        path = asset.path;
    }
    else
    {
        path = l.check_zstring(index);
        name = l.check_zstring(index + 1);
        asset = load_asset(dim.bindings.allocator, dim, path);
    }
    Animation* animation = asset ? find_animation(&asset.atlas, name) : null;
    if (!animation) l.raisef("could not load animation '%s' from atlas '%s'", name, path);
    Player player = new_player(&asset.atlas, animation);
    if (value)
    {
        if (value.current_frame < animation.count) player.current_frame = value.current_frame;
        player.time = value.time;
    }
    return { asset, player };
}

fn int sprite_load(State* l) @local
{
    Sprite sprite = read_sprite(l, module_for(l), 1);
    snapshot(l, SpriteValue, sprite.asset, sprite.frame.name);
    return 1;
}

fn int animated_load(State* l) @local
{
    AnimatedSprite sprite = read_animated(l, module_for(l), 1);
    snapshot(l, AnimatedValue, sprite.asset, sprite.player.animation.name);
    return 1;
}

fn int sprite_set(State* l) @local
{
    Dim2* dim = module_for(l);
    Entity entity = script::check_live_entity(l, dim.world);
    Sprite sprite = read_sprite(l, dim, 2, l.test_userdata(SpriteValue, 2));
    if (!entity.set(dim.sprite, &sprite)) l.raise("could not allocate Sprite component");
    return 0;
}

fn int animated_set(State* l) @local
{
    Dim2* dim = module_for(l);
    Entity entity = script::check_live_entity(l, dim.world);
    AnimatedSprite sprite = read_animated(l, dim, 2, l.test_userdata(AnimatedValue, 2));
    if (!entity.set(dim.animated, &sprite)) l.raise("could not allocate AnimatedSprite component");
    return 0;
}

fn int sprite_get(State* l) @local
{
    Dim2* dim = module_for(l);
    Entity entity = script::check_live_entity(l, dim.world);
    Sprite* sprite = entity.get(dim.sprite);
    if (!sprite) l.raise("Entity does not have a Sprite component");
    snapshot(l, SpriteValue, sprite.asset, sprite.frame.name);
    return 1;
}

fn int animated_get(State* l) @local
{
    Dim2* dim = module_for(l);
    Entity entity = script::check_live_entity(l, dim.world);
    AnimatedSprite* sprite = entity.get(dim.animated);
    if (!sprite) l.raise("Entity does not have an AnimatedSprite component");
    Player player = sprite.player;
    AnimatedValue* value = snapshot(l, AnimatedValue, sprite.asset, player.animation.name);
    value.current_frame = player.current_frame;
    value.time = player.time;
    return 1;
}
