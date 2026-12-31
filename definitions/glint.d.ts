// Native Glint globals. Include this file in the game's TypeScript project.

interface Entity {
    name: string | null;
    [key: string]: unknown;
    valid(): boolean;
    destroy(): void;
    attach_module(path: string): void;
}

declare const Entity: {
    find(name: string): Entity;
    try_find(name: string): Entity | null;
};

declare function spawn(scriptPath?: string | null): Entity;

declare function log_trace(...args: unknown[]): void;
declare function log_debug(...args: unknown[]): void;
declare function log_info(...args: unknown[]): void;
declare function log_warn(...args: unknown[]): void;
declare function log_error(...args: unknown[]): void;
declare function log_fatal(...args: unknown[]): never;
