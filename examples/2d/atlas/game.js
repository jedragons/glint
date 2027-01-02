import ecs from "@glint/ecs";
import Atlas from "@glint/dim2/Atlas";
import Transform2D from "@glint/dim2/Transform2D";
import Sprite from "@glint/dim2/Sprite";
import AnimatedSprite from "@glint/dim2/AnimatedSprite";

function spawnAt(x, y) {
    const entity = ecs.spawn();
    Transform2D.set(entity).position = Vec2.new(x, y);
    return entity;
}

export default {
    setup() {
        const atlas = Atlas.load("/atlas.json");
        Sprite.set(spawnAt(96, 64), atlas.sprite("frame0"));
        AnimatedSprite.set(spawnAt(224, 64), atlas.animation("walk"));
    },
};
