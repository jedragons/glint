module glint::modules::dim2;
import glint::core, glint::ecs, glint::meta;
import std::core::mem;

faultdef ATLAS_UNAVAILABLE, MISSING_FRAME, MISSING_ANIMATION, ALLOCATION_FAILED;

struct AtlasRef meta::@Resource("glint.dim2.Atlas")
{
    AtlasAsset* asset meta::@Ignore;
}

<*
 Detached values share a name, never a pointer into reloadable frame storage.
 A loaded selection retains its original atlas. Path constructors defer lookup
 until attachment, when the target world and its cache are available.
*>
struct Selection @private
{
    Allocator allocator;
    usz refs;
    AtlasAsset* owner;
    ZString path;
    ZString name;
}

struct Sprite meta::@Component("glint.dim2.Sprite")
{
    Selection* selection meta::@Ignore;
    AtlasAsset* asset meta::@Ignore;
    Frame* frame meta::@Ignore;
}

struct AnimatedSprite meta::@Component("glint.dim2.AnimatedSprite")
{
    Selection* selection meta::@Ignore;
    AtlasAsset* asset meta::@Ignore;
    Player player meta::@Ignore;
}

macro AtlasRef.statics(AtlasRef* $unused = null) => meta::@statics(load_atlas);
macro Sprite.statics(Sprite* $unused = null) => meta::@statics(load_sprite);
macro AnimatedSprite.statics(AnimatedSprite* $unused = null) => meta::@statics(load_animation);

fn AtlasRef? load_atlas(CallContext context, ZString path) meta::@Name("load")
{
    AtlasAsset* asset = lookup(context.world, path)!;
    asset.refs += 1;
    return { asset };
}

fn bool AtlasRef.alive(&self) meta::@Alive => self.asset && self.asset.dim;

fn void AtlasRef.release(&self) meta::@Destructor
{
    if (self.asset)
    {
        self.asset.release();
        self.asset = null;
    }
}

fn Sprite? AtlasRef.sprite(&self, ZString name) meta::@Method
{
    if (!self.alive() || !find_frame(&self.asset.atlas, name))
    {
        return MISSING_FRAME~;
    }
    return { .selection = select(&self.asset.allocator, self.asset, self.asset.path, name)! };
}

fn AnimatedSprite? AtlasRef.animation(&self, ZString name) meta::@Method
{
    if (!self.alive() || !find_animation(&self.asset.atlas, name))
    {
        return MISSING_ANIMATION~;
    }
    return { .selection = select(&self.asset.allocator, self.asset, self.asset.path, name)! };
}

fn Sprite? load_sprite(CallContext context, ZString atlas, ZString name) meta::@Name("load")
{
    AtlasRef ref = load_atlas(context, atlas)!;
    defer ref.release();
    return ref.sprite(name);
}

fn AnimatedSprite? load_animation(CallContext context, ZString atlas, ZString name) meta::@Name("load")
{
    AtlasRef ref = load_atlas(context, atlas)!;
    defer ref.release();
    return ref.animation(name);
}

fn void? Sprite.init(&self, ZString atlas, ZString name) meta::@Constructor
{
    self.selection = select(core::malloc_allocator(), null, atlas, name)!;
}

fn void? AnimatedSprite.init(&self, ZString atlas, ZString name) meta::@Constructor
{
    self.selection = select(core::malloc_allocator(), null, atlas, name)!;
}

fn bool Sprite.alive(&self) meta::@Alive => self.selection && (!self.selection.owner || self.selection.owner.dim);

fn bool AnimatedSprite.alive(&self) meta::@Alive
{
    return self.selection && (!self.selection.owner || self.selection.owner.dim);
}

<* Keep the selected frame when the original component is removed or replaced. *>
fn Sprite? Sprite.snapshot(&self) meta::@Method
{
    return { .selection = detach(self.selection, self.asset)! };
}

<* Preserve playback without retaining pointers into reloadable animation data. *>
fn AnimatedSprite? AnimatedSprite.snapshot(&self) meta::@Method
{
    return {
        .selection = detach(self.selection, self.asset)!,
        .player = { .current_frame = self.player.current_frame, .time = self.player.time },
    };
}

fn void? Sprite.attach(&self, Entity entity) meta::@OnAttach
{
    AtlasAsset* asset = resolve(self.selection, entity.world)!;
    Frame* frame = find_frame(&asset.atlas, self.selection.name);
    if (!frame)
    {
        return MISSING_FRAME~;
    }
    self.asset = asset;
    self.frame = frame;
}

fn void? AnimatedSprite.attach(&self, Entity entity) meta::@OnAttach
{
    AtlasAsset* asset = resolve(self.selection, entity.world)!;
    Animation* animation = find_animation(&asset.atlas, self.selection.name);
    if (!animation)
    {
        return MISSING_ANIMATION~;
    }
    self.asset = asset;
    self.player.atlas = &asset.atlas;
    self.player.animation = animation;
    if (self.player.current_frame >= animation.count)
    {
        self.player.current_frame = 0;
        self.player.time = 0;
    }
}

fn void Sprite.retain(&self) meta::@Retain
{
    self.selection.refs += 1;
    self.asset = null;
    self.frame = null;
}

fn void AnimatedSprite.retain(&self) meta::@Retain
{
    self.selection.refs += 1;
    self.asset = null;
    self.player.atlas = null;
    self.player.animation = null;
}

fn void Sprite.release(&self) meta::@Destructor
{
    release_selection(self.selection);
    *self = {};
}

fn void AnimatedSprite.release(&self) meta::@Destructor
{
    release_selection(self.selection);
    *self = {};
}

fn AtlasAsset*? lookup(World* world, ZString path) @local
{
    Service* service = world ? get_service(world) : null;
    AtlasAsset* asset = service && service.instance ? load_asset(world.mem(), service.instance, path) : null;
    if (!asset)
    {
        return ATLAS_UNAVAILABLE~;
    }
    return asset;
}

fn AtlasAsset*? resolve(Selection* selection, World* world) @local
{
    if (!selection)
    {
        return ATLAS_UNAVAILABLE~;
    }
    if (!selection.owner)
    {
        return lookup(world, selection.path);
    }
    if (!selection.owner.dim || selection.owner.dim.world != world)
    {
        return ATLAS_UNAVAILABLE~;
    }
    return selection.owner;
}

fn Selection*? detach(Selection* selection, AtlasAsset* asset) @local
{
    if (asset && !selection.owner)
    {
        return select(&asset.allocator, asset, asset.path, selection.name);
    }
    selection.refs += 1;
    return selection;
}

fn Selection*? select(Allocator* alloc, AtlasAsset* owner, ZString path, ZString name) @local
{
    usz path_size = owner ? 0 : (usz)path.len() + 1;
    usz name_size = (usz)name.len() + 1;
    if (path_size > (usz)sz::max - Selection::size || name_size > (usz)sz::max - Selection::size - path_size)
    {
        return ALLOCATION_FAILED~;
    }
    Selection* selection = core::alloc(alloc, Selection::size + path_size + name_size);
    if (!selection)
    {
        return ALLOCATION_FAILED~;
    }
    char* data = (char*)(selection + 1);
    *selection = { *alloc, 1, owner, (ZString)data, (ZString)(data + path_size) };
    if (owner)
    {
        owner.refs += 1;
        selection.path = owner.path;
    }
    else
    {
        mem::copy(data, path, (sz)path_size);
    }
    mem::copy(selection.name, name, (sz)name_size);
    return selection;
}

fn void release_selection(Selection* selection) @local
{
    if (!selection)
    {
        return;
    }
    selection.refs -= 1;
    if (!selection.refs)
    {
        if (selection.owner)
        {
            selection.owner.release();
        }
        Allocator alloc = selection.allocator;
        core::free(&alloc, selection);
    }
}
