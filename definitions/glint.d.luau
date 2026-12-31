-- Glint globals for luau-lsp. Load as a definition file, never as a runtime script.

-- Map "game" to the asset root and "glint" to definitions/glint for native
-- module typing, or to the project's glint/ directory for scripts. Changes reload
-- importers before update; keep persistent state on the entity across reloads.

-- Handles to one live entity share script fields. Reusing its slot starts with fresh fields.
declare extern type Entity with
    name: string?
    [string]: any
    function valid(self): boolean
    -- Runs the destroy hook once. A rejected destroy leaves the entity alive.
    function destroy(self): ()
    -- Replaces the behavior with a fresh state table and runs setup.
    function attach_module(self, path: string): ()
end

-- The engine calls each supplied hook with the entity that owns the behavior.
export type Behavior = {
    setup: ((entity: Entity) -> ())?,
    update: ((entity: Entity) -> ())?,
    destroy: ((entity: Entity) -> ())?,
}

declare Entity: {
    -- Raises an error when no entity has this name.
    find: (name: string) -> Entity,
    try_find: (name: string) -> Entity?,
}

-- Failed behavior attachment destroys the new entity and raises an error.
declare function spawn(scriptPath: string?): Entity

-- A detached value owns its data. A live attachment survives replacement but not removal.
-- Nested values are table copies. Assign a table back to update a nested field.
declare extern type ComponentRef with
    [string]: any
end

export type ComponentType = {
    -- Present when the component declares a constructor. Returns a detached value.
    new: ((...any) -> ComponentRef)?,
    -- Copies the supplied value and returns a live attachment.
    set: (entity: Entity, value: (ComponentRef | { [string]: any })?) -> ComponentRef,
    get: (entity: Entity) -> ComponentRef,
    has: (entity: Entity) -> boolean,
    remove: (entity: Entity) -> (),
    -- Additional static functions depend on the component registered by the game.
    [string]: (...any) -> ...any,
}

declare Component: {
    -- Look up a registered, reflected component by its public name. Raises if unavailable.
    find: (name: string) -> ComponentType,
}

-- Logging converts arguments to strings and separates them with spaces.
declare function log_trace(...: any): ()
declare function log_debug(...: any): ()
declare function log_info(...: any): ()
declare function log_warn(...: any): ()
declare function log_error(...: any): ()
-- Logs at error level and raises a Luau error.
declare function log_fatal(...: any): never

-- require("@glint/window") returns the same live Window as the window global.
-- Reads fail if the owning window module has been unloaded.
declare extern type Window with
    read dt: number
    read time: number
    read width: number
    read height: number
end

declare Window: {}
declare window: Window

-- Timers and stopwatches measure seconds. Omitting dt uses the frame delta.
-- get and set return live references. Access after component removal raises an error.
-- Existing values keep their original clock when the host rebinds the time module.
declare extern type Stopwatch with
    elapsed: number
    function is_paused(self): boolean
    function reset(self): Stopwatch
    function tick(self, dt: number?): Stopwatch
    function pause(self): Stopwatch
    function unpause(self): Stopwatch
end

declare Stopwatch: {
    new: () -> Stopwatch,
    set: (entity: Entity, value: Stopwatch?) -> Stopwatch,
    get: (entity: Entity) -> Stopwatch,
    has: (entity: Entity) -> boolean,
    remove: (entity: Entity) -> (),
}

export type TimerMode = "once" | "repeating"

declare extern type Timer with
    duration: number
    mode: TimerMode
    elapsed: number
    read times_finished_this_tick: number
    read is_finished: boolean
    read just_finished: boolean
    read is_paused: boolean
    read remaining: number
    read fraction: number
    function reset(self): Timer
    function pause(self): Timer
    function unpause(self): Timer
    function finish(self): Timer
    function almost_finish(self): Timer
    function tick(self, dt: number?): Timer
end

declare Timer: {
    new: (duration: number, mode: TimerMode) -> Timer,
    set: ((entity: Entity, timer: Timer) -> Timer)
        & ((entity: Entity, duration: number, mode: TimerMode) -> Timer),
    get: (entity: Entity) -> Timer,
    has: (entity: Entity) -> boolean,
    remove: (entity: Entity) -> (),
}

declare extern type Vec2 with
    x: number
    y: number
    function __add(self, other: Vec2): Vec2
    function __sub(self, other: Vec2): Vec2
    function __mul(self, other: Vec2): Vec2
    function __div(self, other: Vec2): Vec2
    function scale(self, factor: number): Vec2
    function length(self): number
    -- Returns nil for a zero-length vector.
    function normalize(self): Vec2?
end

declare Vec2: {
    new: (x: number, y: number) -> Vec2,
    zero: () -> Vec2,
    dot: (a: Vec2, b: Vec2) -> number,
}

export type Rect = { x: number, y: number, w: number, h: number }
declare Rect: { new: (x: number, y: number, w: number, h: number) -> Rect }

export type Color = { r: number, g: number, b: number, a: number }
declare Color: {
    -- Packed 0xRRGGBBAA or integer channels from 0 to 255. RGB defaults to opaque.
    new: (() -> Color) & ((rgba: number) -> Color)
        & ((r: number, g: number, b: number, a: number?) -> Color),
    -- Named colors return fresh copies that scripts can modify.
    lightgray: Color, gray: Color, darkgray: Color,
    yellow: Color, gold: Color, orange: Color,
    pink: Color, red: Color, maroon: Color,
    green: Color, lime: Color, darkgreen: Color,
    skyblue: Color, blue: Color, darkblue: Color,
    purple: Color, violet: Color, darkpurple: Color,
    beige: Color, brown: Color, darkbrown: Color,
    white: Color, black: Color, blank: Color, magenta: Color,
}

-- The following globals are installed by the 2D module.
-- Vector views keep standalone transforms alive. Access after component removal raises an error.
declare extern type Transform2D with
    position: Vec2
    scale: Vec2
    origin: Vec2
    rotation: number
end

declare Transform2D: {
    new: (() -> Transform2D)
        & ((position: Vec2, scale: Vec2, origin: Vec2, rotation: number) -> Transform2D),
    set: ((entity: Entity) -> Transform2D)
        & ((entity: Entity, value: Transform2D) -> Transform2D)
        & ((entity: Entity, position: Vec2, scale: Vec2, origin: Vec2, rotation: number) -> Transform2D),
    get: (entity: Entity) -> Transform2D,
    has: (entity: Entity) -> boolean,
    remove: (entity: Entity) -> (),
}

-- A sprite resolves its frame by name when applied after an atlas reload.
declare extern type Sprite with end
declare Sprite: {
    load: (atlas: string, name: string) -> Sprite,
    set: ((entity: Entity, sprite: Sprite) -> ()) & ((entity: Entity, atlas: string, name: string) -> ()),
    get: (entity: Entity) -> Sprite,
    has: (entity: Entity) -> boolean,
    remove: (entity: Entity) -> (),
}

-- An animation snapshot retains playback time and frame while the frame remains available.
declare extern type AnimatedSprite with end
declare AnimatedSprite: {
    load: (atlas: string, name: string) -> AnimatedSprite,
    set: ((entity: Entity, animation: AnimatedSprite) -> ()) & ((entity: Entity, atlas: string, name: string) -> ()),
    get: (entity: Entity) -> AnimatedSprite,
    has: (entity: Entity) -> boolean,
    remove: (entity: Entity) -> (),
}

-- An atlas belongs to the 2D module that loaded it.
declare extern type Atlas with
    function animation(self, name: string): AnimatedSprite
    function sprite(self, name: string): Sprite
end

declare Atlas: { load: (path: string) -> Atlas }
