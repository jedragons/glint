module glint::tests::atlas;
import glint::modules::dim2, glint::tests::allocator;
import std::io;

const String DOCUMENT = `{"frames":{"f0":{"x":16,"w":16,"h":16,"duration":150},"f1":{"duration":100}},
    "animations":{"walk":["f0","f1"]}}`;

fn int run(int argc, char** argv) @export("gtest_atlas_run")
{
    Allocations counts;
    Allocator* alloc = allocator::new_test_allocator(&counts);
    bool ok = @ok(exercise(alloc, &counts));
    return allocator::free_test_allocator(alloc) == 0 && ok ? 0 : 1;
}

fn void? exercise(Allocator* alloc, Allocations* counts) @local
{
    Atlas atlas;
    defer dim2::destroy_atlas(alloc, &atlas);
    check(parse(alloc, DOCUMENT, &atlas), "parse atlas")!;
    check(atlas.frame_count == 2 && atlas.animation_count == 1, "read two frames and one animation")!;
    Frame* first = dim2::find_frame(&atlas, "f0");
    Frame* second = dim2::find_frame(&atlas, "f1");
    check(first && second && first.x == 16 && first.width == 16, "look up frames by name")!;
    check(first.duration > 0.149f && first.duration < 0.151f, "convert milliseconds to seconds")!;
    check(!dim2::find_frame(&atlas, "missing"), "missing frame")!;
    Animation* walk = dim2::find_animation(&atlas, "walk");
    check(walk && walk.count == 2, "look up animation")!;
    Player player = dim2::new_player(&atlas, walk);
    check(dim2::player_frame(&player) == first, "start at first frame")!;
    dim2::player_update(&player, 0.16f);
    check(dim2::player_frame(&player) == second, "advance to second frame")!;
    dim2::player_update(&player, 0.11f);
    check(dim2::player_frame(&player) == first, "wrap to first frame")!;
    dim2::destroy_atlas(alloc, &atlas);
    check(!counts.live, "release the parsed atlas")!;

    usz calls = counts.calls;
    for (usz i = 1; i <= calls; i++)
    {
        *counts = { .fail_at = i };
        check(!parse(alloc, DOCUMENT, &atlas), "report allocation failure")!;
        check(!counts.live && !atlas.frames && !atlas.animations, "release partially parsed atlas")!;
    }
    *counts = {};
    check(parse(alloc, "{}", &atlas), "accept empty document")!;
    player = { .atlas = &atlas };
    check(!dim2::player_frame(&player), "no current frame without an animation")!;
    dim2::destroy_atlas(alloc, &atlas);

    String[] invalid = {
        `{"animations":{"bad":["missing"]}}`,
        `{"frames":{"bad":{"x":-1}}}`,
        `{"frames":{"bad":{"x":1.5}}}`,
        `{"frames":{"x":{},"x":{}}}`,
        `{"frames":{"x\u0000y":{}}}`,
        `{"frames":{"x":{}},"animations":{"a":["x\u0000y"]}}`,
        `{"animations":{"a":[],"a":[]}}`,
        `[1,2]`,
    };
    foreach (document : invalid)
    {
        check(!parse(alloc, document, &atlas), document)!;
        check(!atlas.frames && !atlas.animations && !counts.live, "clear invalid document")!;
    }
}

fn bool parse(Allocator* alloc, String text, Atlas* atlas) @local
{
    return dim2::parse_atlas(alloc, text.ptr, (usz)text.len, atlas);
}

faultdef FAILED;

fn void? check(bool ok, String message) @local
{
    if (!ok)
    {
        io::eprintfn("atlas: %s", message);
        return FAILED~;
    }
}
