module glint::modules::dim2;
import glint::core, glint::ecs, glint::math, glint::meta, glint::modules::script, luau, libc;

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

struct TransformRef @local luau::@Type("glint.Transform2D")
{
    Bindings* bindings;
    ComponentRef attachment;
    Transform* storage;
}

enum Field @local { POSITION, SCALE, ORIGIN }
faultdef NO_FIELD;

struct VectorRef @local luau::@Type("glint.Transform2D.Vector")
{
    TransformRef* parent;
    Field field;
}

struct AtlasValue @local luau::@Type("glint.Atlas")
{
    AtlasAsset* asset;
}

struct SpriteValue @local luau::@Type("glint.SpriteValue")
{
    AtlasAsset* asset;
    ZString name;
}

struct AnimatedValue @local luau::@Type("glint.AnimatedSpriteValue")
{
    AtlasAsset* asset;
    ZString name;
    usz current_frame;
    float time;
}

fn Bindings* new_bindings(Allocator* allocator, Dim2* dim) @export("gdim2_bindings__new")
{
    Bindings* bindings = core::alloc(allocator, Bindings::size);
    if (bindings)
    {
        *bindings = { allocator, dim, 1 };
    }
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
    if (!--self.references)
    {
        core::free(self.allocator, self);
    }
}

fn void Handle.luau_destroy(&self)
{
    if (self.bindings)
    {
        self.bindings.release();
    }
}

struct BindArgs @local
{
    Allocator* allocator;
    Dim2* dim;
}

fn bool install(Allocator* allocator, Dim2* dim, Lua* lua) @export("gdim2_bindings_install")
{
    if (!dim || !lua)
    {
        return false;
    }
    BindArgs args = { allocator, dim };
    return @ok(lua.exec_raw(&install_protected, &args));
}

fn int install_protected(Lua* lua) @local
{
    BindArgs* args = lua.context();
    if (!bind(args.allocator, args.dim, lua))
    {
        lua.raise("could not register 2D bindings");
    }
    return 0;
}

<* Keep one reference per installation. Each saved constructor retains its own context. *>
fn bool bind(Allocator* allocator, Dim2* dim, Lua* lua) @export("gdim2_bindings_bind")
{
    if (!dim || !lua || dim.bindings.references == usz::max)
    {
        return false;
    }
    Handle* handle = lua.create_userdata(Handle);
    handle.bindings = dim.bindings;
    handle.bindings.references++;
    int context = lua.top();

    lua.register_type(TransformRef);
    lua.register_type(VectorRef);
    lua.get_metatable(VectorRef::get_tag("luau"));
    script::register_value_view(lua, meta::describe(Vec2));
    lua.pop();

    lua.register_type(AtlasValue, context);
    lua.register_type(SpriteValue);
    lua.register_type(AnimatedValue);

    lua.set_global_table("Transform2D", {
        { "new", &transform_new },
        { "set", &transform_set },
        { "get", &transform_get },
        { "has", luau::wrap(&transform_has) },
        { "remove", luau::wrap(&transform_remove) },
    }, context);
    lua.set_global_table("Atlas", { { "load", &atlas_load } }, context);
    lua.set_global_table("Sprite", {
        { "load", &sprite_load },
        { "set", &sprite_set },
        { "get", &sprite_get },
        { "has", luau::wrap(&sprite_has) },
        { "remove", luau::wrap(&sprite_remove) },
    }, context);
    lua.set_global_table("AnimatedSprite", {
        { "load", &animated_load },
        { "set", &animated_set },
        { "get", &animated_get },
        { "has", luau::wrap(&animated_has) },
        { "remove", luau::wrap(&animated_remove) },
    }, context);
    lua.pop();
    return true;
}

fn Dim2* Bindings.live(&self, Lua* lua)
{
    if (!self.dim)
    {
        lua.raise("2D module is no longer available");
    }
    return self.dim;
}

fn Dim2* module_for(Lua* lua) @local
{
    Handle* handle = lua.capture();
    return handle.bindings.live(lua);
}

<* Only standalone transforms have inline storage. An old view cannot follow a reattachment. *>
fn Transform* TransformRef.resolve(&self, Lua* lua)
{
    self.bindings.live(lua);
    if (self.storage)
    {
        return self.storage;
    }
    Transform* transform = self.attachment.resolve();
    if (!transform)
    {
        if (!self.attachment.entity.alive()) lua.raise("Entity is no longer valid");
        lua.raise("Transform2D component no longer exists");
    }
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

fn Vec2* VectorRef.resolve(&self, Lua* lua)
{
    return self.parent.resolve(lua).vector(self.field);
}

fn Vec2 read_vector(Lua* lua, Dim2* dim, int index) @local
{
    VectorRef* ref = lua.try_borrow_userdata(VectorRef, index);
    if (ref)
    {
        if (ref.parent.bindings.live(lua) != dim)
        {
            lua.raise("Vec2 belongs to a different 2D module");
        }
        return *ref.resolve(lua);
    }
    lua.check_table(index);
    index = lua.absolute(index);
    lua.get_field(index, "x");
    lua.get_field(index, "y");
    Vec2 value = { lua.check_float(-2), lua.check_float(-1) };
    lua.pop(2);
    return value;
}

fn float VectorRef.get_x(&self, Lua* lua) luau::@Get("x") => self.resolve(lua).x;
fn float VectorRef.get_y(&self, Lua* lua) luau::@Get("y") => self.resolve(lua).y;
fn void VectorRef.set_x(&self, Lua* lua) luau::@Set("x") => self.resolve(lua).x = lua.check_float(3);
fn void VectorRef.set_y(&self, Lua* lua) luau::@Set("y") => self.resolve(lua).y = lua.check_float(3);

fn int VectorRef.luau_index(&self, Lua* lua)
{
    self.resolve(lua);
    return script::value_method(lua, meta::describe(Vec2));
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

fn int TransformRef.luau_index(&self, Lua* lua)
{
    self.resolve(lua);
    if (try field = vector_field(lua.check_string(2)))
    {
        VectorRef* view = lua.create_userdata(VectorRef);
        *view = { self, field };
        lua.retain_owner(1);
    }
    else
    {
        lua.push_nil();
    }
    return 1;
}

fn void TransformRef.set_vector(&self, Lua* lua, Field field)
{
    Dim2* dim = self.bindings.live(lua);
    // Reading a table can call back into Luau and relocate the target component.
    Vec2 value = read_vector(lua, dim, 3);
    *self.resolve(lua).vector(field) = value;
}

fn void TransformRef.set_position(&self, Lua* lua) luau::@Set("position") => self.set_vector(lua, POSITION);
fn void TransformRef.set_scale(&self, Lua* lua) luau::@Set("scale") => self.set_vector(lua, SCALE);
fn void TransformRef.set_origin(&self, Lua* lua) luau::@Set("origin") => self.set_vector(lua, ORIGIN);

fn Transform read_transform(Lua* lua, Dim2* dim, int first) @local
{
    Transform value;
    value.position = read_vector(lua, dim, first);
    value.scale = read_vector(lua, dim, first + 1);
    value.origin = read_vector(lua, dim, first + 2);
    value.rotation = lua.check_float(first + 3);
    return value;
}

fn int transform_new(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Transform value = { .scale = { 1, 1 } };
    switch (lua.top())
    {
        case 0: break;
        case 4: value = read_transform(lua, dim, 1);
        default: lua.raise("Transform2D.new expects no arguments or position, scale, origin, rotation");
    }
    TransformRef* ref = lua.create_userdata(TransformRef, Transform::size);
    ref.bindings = dim.bindings;
    ref.storage = (Transform*)(ref + 1);
    *ref.storage = value;
    lua.retain_owner(luau::upvalue());
    return 1;
}

fn int transform_set(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Entity entity = script::check_live_entity(lua, dim.world);
    Transform value = { .scale = { 1, 1 } };
    TransformRef* ref = lua.try_borrow_userdata(TransformRef, 2);
    if (ref)
    {
        if (ref.bindings.live(lua) != dim)
        {
            lua.raise("Transform2D belongs to a different 2D module");
        }
        value = *ref.resolve(lua);
    }
    else if (!lua.is_none_or_nil(2))
    {
        value = read_transform(lua, dim, 2);
    }
    // Allocate before changing the world, then capture the installed attachment.
    TransformRef* output = push_transform(lua, dim);
    if (!entity.set(dim.transform, &value))
    {
        lua.raise("could not allocate Transform2D component");
    }
    output.attachment = entity.ref(dim.transform);
    return 1;
}

fn int transform_get(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Entity entity = script::check_live_entity(lua, dim.world);
    TransformRef* ref = push_transform(lua, dim);
    ref.attachment = entity.ref(dim.transform);
    if (!ref.attachment.instance) lua.raise("Transform2D component no longer exists");
    return 1;
}

fn TransformRef* push_transform(Lua* lua, Dim2* dim) @local
{
    TransformRef* ref = lua.create_userdata(TransformRef);
    ref.bindings = dim.bindings;
    lua.retain_owner(luau::upvalue());
    return ref;
}

fn bool has_component(Lua* lua, Dim2* dim, Component component) @local
{
    return script::check_live_entity(lua, dim.world).get(component) != null;
}

fn void remove_component(Lua* lua, Dim2* dim, Component component) @local
{
    script::check_live_entity(lua, dim.world).remove(component);
}

fn bool transform_has(Lua* lua, Ctx{Handle} ctx) @local
{
    Dim2* dim = ctx.ptr.bindings.live(lua);
    return has_component(lua, dim, dim.transform);
}

fn void transform_remove(Lua* lua, Ctx{Handle} ctx) @local
{
    Dim2* dim = ctx.ptr.bindings.live(lua);
    remove_component(lua, dim, dim.transform);
}

fn bool sprite_has(Lua* lua, Ctx{Handle} ctx) @local
{
    Dim2* dim = ctx.ptr.bindings.live(lua);
    return has_component(lua, dim, dim.sprite);
}

fn void sprite_remove(Lua* lua, Ctx{Handle} ctx) @local
{
    Dim2* dim = ctx.ptr.bindings.live(lua);
    remove_component(lua, dim, dim.sprite);
}

fn bool animated_has(Lua* lua, Ctx{Handle} ctx) @local
{
    Dim2* dim = ctx.ptr.bindings.live(lua);
    return has_component(lua, dim, dim.animated);
}

fn void animated_remove(Lua* lua, Ctx{Handle} ctx) @local
{
    Dim2* dim = ctx.ptr.bindings.live(lua);
    remove_component(lua, dim, dim.animated);
}

<* Check the owner before comparing asset addresses, which can be reused after module teardown. *>
fn void check_asset(Lua* lua, Dim2* dim, int index, AtlasAsset* asset) @local
{
    lua.push_owner(index);
    Handle* owner = lua.pointer(-1);
    if (!owner || owner.bindings != dim.bindings)
    {
        lua.raise("Atlas belongs to a different 2D module");
    }
    lua.pop();
    for (AtlasAsset* it = dim.assets; it; it = it.next)
    {
        if (it == asset)
        {
            return;
        }
    }
    lua.raise("Atlas is no longer available");
}

<* Copy the name into the userdata. Frame and animation pointers expire on reload. *>
macro snapshot(Lua* lua, $Type, AtlasAsset* asset, ZString name) @local
{
    usz size = (usz)name.len() + 1;
    $Type* value = lua.create_userdata($Type, size);
    value.asset = asset;
    value.name = (ZString)(value + 1);
    libc::memcpy(value.name, name, size);
    lua.retain_owner(luau::upvalue());
    return value;
}

fn int atlas_load(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    ZString path = lua.check_zstring(1);
    AtlasAsset* asset = load_asset(dim.bindings.allocator, dim, path);
    if (!asset)
    {
        lua.raisef("could not load atlas '%s'", path);
    }
    lua.create_userdata(AtlasValue).asset = asset;
    lua.retain_owner(luau::upvalue());
    return 1;
}

fn int AtlasValue.sprite(&self, Lua* lua) luau::@Raw
{
    Dim2* dim = module_for(lua);
    check_asset(lua, dim, 1, self.asset);
    ZString name = lua.check_zstring(2);
    if (!find_frame(&self.asset.atlas, name))
    {
        lua.raisef("atlas '%s' has no sprite '%s'", self.asset.path, name);
    }
    snapshot(lua, SpriteValue, self.asset, name);
    return 1;
}

fn int AtlasValue.animation(&self, Lua* lua) luau::@Raw
{
    Dim2* dim = module_for(lua);
    check_asset(lua, dim, 1, self.asset);
    ZString name = lua.check_zstring(2);
    Animation* animation = find_animation(&self.asset.atlas, name);
    if (!animation)
    {
        lua.raisef("atlas '%s' has no animation '%s'", self.asset.path, name);
    }
    snapshot(lua, AnimatedValue, self.asset, animation.name);
    return 1;
}

<* Validate the entire input before replacing an existing sprite component. *>
fn Sprite read_sprite(Lua* lua, Dim2* dim, int index, SpriteValue* value = null) @local
{
    AtlasAsset* asset;
    ZString name, path;
    if (value)
    {
        asset = value.asset;
        check_asset(lua, dim, index, asset);
        name = value.name;
        path = asset.path;
    }
    else
    {
        path = lua.check_zstring(index);
        name = lua.check_zstring(index + 1);
        asset = load_asset(dim.bindings.allocator, dim, path);
    }
    Frame* frame = asset ? find_frame(&asset.atlas, name) : null;
    if (!frame)
    {
        lua.raisef("could not load sprite '%s' from atlas '%s'", name, path);
    }
    return { asset, frame };
}

<* Resolve a saved animation by name and keep the playback position if the frame still exists. *>
fn AnimatedSprite read_animated(Lua* lua, Dim2* dim, int index, AnimatedValue* value = null) @local
{
    AtlasAsset* asset;
    ZString name, path;
    if (value)
    {
        asset = value.asset;
        check_asset(lua, dim, index, asset);
        name = value.name;
        path = asset.path;
    }
    else
    {
        path = lua.check_zstring(index);
        name = lua.check_zstring(index + 1);
        asset = load_asset(dim.bindings.allocator, dim, path);
    }
    Animation* animation = asset ? find_animation(&asset.atlas, name) : null;
    if (!animation)
    {
        lua.raisef("could not load animation '%s' from atlas '%s'", name, path);
    }
    Player player = new_player(&asset.atlas, animation);
    if (value)
    {
        if (value.current_frame < animation.count)
        {
            player.current_frame = value.current_frame;
        }
        player.time = value.time;
    }
    return { asset, player };
}

fn int sprite_load(Lua* lua) @local
{
    Sprite sprite = read_sprite(lua, module_for(lua), 1);
    snapshot(lua, SpriteValue, sprite.asset, sprite.frame.name);
    return 1;
}

fn int animated_load(Lua* lua) @local
{
    AnimatedSprite sprite = read_animated(lua, module_for(lua), 1);
    snapshot(lua, AnimatedValue, sprite.asset, sprite.player.animation.name);
    return 1;
}

fn int sprite_set(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Entity entity = script::check_live_entity(lua, dim.world);
    Sprite sprite = read_sprite(lua, dim, 2, lua.try_borrow_userdata(SpriteValue, 2));
    if (!entity.set(dim.sprite, &sprite))
    {
        lua.raise("could not allocate Sprite component");
    }
    return 0;
}

fn int animated_set(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Entity entity = script::check_live_entity(lua, dim.world);
    AnimatedSprite sprite = read_animated(lua, dim, 2, lua.try_borrow_userdata(AnimatedValue, 2));
    if (!entity.set(dim.animated, &sprite))
    {
        lua.raise("could not allocate AnimatedSprite component");
    }
    return 0;
}

fn int sprite_get(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Entity entity = script::check_live_entity(lua, dim.world);
    Sprite* sprite = entity.get(dim.sprite);
    if (!sprite)
    {
        lua.raise("Entity does not have a Sprite component");
    }
    snapshot(lua, SpriteValue, sprite.asset, sprite.frame.name);
    return 1;
}

fn int animated_get(Lua* lua) @local
{
    Dim2* dim = module_for(lua);
    Entity entity = script::check_live_entity(lua, dim.world);
    AnimatedSprite* sprite = entity.get(dim.animated);
    if (!sprite)
    {
        lua.raise("Entity does not have an AnimatedSprite component");
    }
    Player player = sprite.player;
    AnimatedValue* value = snapshot(lua, AnimatedValue, sprite.asset, player.animation.name);
    value.current_frame = player.current_frame;
    value.time = player.time;
    return 1;
}
