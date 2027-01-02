import logger from "@glint/log";

function exerciseBindings(): void {
    const entity: Entity = ecs.spawn();
    entity.name = "fixture";
    const behavior: Behavior = entity.set(Behavior, "fixture.js");
    const active: Behavior | null = entity.try_get(Behavior);
    logger.debug(`active: ${active === behavior}, attached: ${entity.get(Behavior) === behavior}`);
    logger.debug(`has behavior: ${entity.has(Behavior)}`);
    entity.remove(Behavior);
    // @ts-expect-error Behavior requires a path or a detached value.
    entity.set(Behavior);
    // @ts-expect-error Behavior and Timer have distinct type tokens.
    const wrong: Timer = entity.get(Behavior);
    const found: Entity | null = Entity.try_find(entity.name);
    logger.debug(`valid: ${Entity.find("fixture").valid()}, found: ${found !== null}`);
    logger.debug(`spawned: ${ecs.spawn().valid()}`);
    // @ts-expect-error ecs.spawn takes no arguments.
    ecs.spawn(null);

    const tint: Tint = Tint.new(1, 2).add(Tint.black);
    const normalized: Tint | null = Tint.new().normalize();
    const shape = Shape.set(entity, Shape.new(normalized ?? tint));
    Shape.set(entity, tint);
    // @ts-expect-error Shape has no default constructor.
    Shape.set(entity);
    shape.tint.x = 2;
    const mode: FixtureMode = shape.mode;
    const ticks: number = shape.tick() + shape.tick(null) + shape.tick(0);
    const answer: number = utility.answer();
    logger.info(`${mode} ${ticks} ${answer} ${Shape.get(entity).echo("test")}`);

    const dial: Dial = mixer.dial;
    dial.level = dial.adjust(1);
    // @ts-expect-error The mixer owns its dial.
    mixer.dial = dial;
    // @ts-expect-error A borrowed object has no global type table.
    Dial.new();

    const sheet: Atlas = Atlas.load("/atlas.json");
    entity.set(Transform2D).position.x = 1;
    entity.set(Sprite, sheet.sprite("frame"));
    entity.set(AnimatedSprite, sheet.animation("walk"));
    // @ts-expect-error Static and animated sprites have distinct component types.
    entity.set(Sprite, sheet.animation("walk"));

    const atlas: FixtureAtlas = FixtureAtlas.load("image");
    const ticket: Ticket = FixtureAtlas.duplicate(FixtureAtlas.ticket());
    logger.debug(`${ticket.valid()} ${ticket.number()}`);
    // @ts-expect-error Tickets have no script constructor.
    Ticket.new();
    // @ts-expect-error The native serial is private.
    ticket.serial;
    const sprite: FixtureSprite = atlas.sprite("frame");
    FixtureSprite.set(entity, sprite);
    const present: boolean = FixtureSprite.has(entity);
    logger.trace(`${present} ${FixtureSprite.get(entity).id} ${FixtureAtlas.inspect(atlas)}`);
    FixtureSprite.remove(entity);

    const options: FixtureOptions = FixtureOptions.make(null) ?? FixtureOptions.make() ?? FixtureOptions.new(true, 0);
    options.active = !options.default;
    logger.warn(String(options.active));

    // @ts-expect-error Constructors are methods on the type object.
    new Tint();
    // @ts-expect-error No one-argument overload.
    Tint.new(1);
    // @ts-expect-error Nullable results must be checked.
    Tint.black.normalize().add(tint);
    // @ts-expect-error The native context is hidden.
    shape.tick(null, 2);
    // @ts-expect-error Constants cannot be replaced.
    Tint.black = tint;
    // @ts-expect-error Read-only field.
    sprite.id = 1;
    // @ts-expect-error Getter without a setter.
    shape.mode = "once";
    // @ts-expect-error Enum values are lowercase.
    const invalid: FixtureMode = "ONCE";
    // @ts-expect-error A resource is not a component.
    FixtureSprite.set(entity, atlas);
    // @ts-expect-error Operator aliases are Luau-specific.
    tint.__add(tint);

    entity.destroy();
    logger.error("destroyed");
    logger.fatal("done");
    // @ts-expect-error Logging takes one formatted string.
    logger.info("value", 42);
    // @ts-expect-error Logging is only available through the singleton.
    log_info("done");
}
