module glint::modules::script;
import glint::ecs;

enum Language : int
{
    LUAU,
    LUA,
    QUICKJS,
}

<* Opaque within one runtime. Zero always denotes failure or an empty slot. *>
alias ScriptRef = int;

alias StartVm = fn bool(Runtime* rt);
alias CloseVm = fn void(Runtime* rt);
alias RunChunk = fn bool(Runtime* rt, String source, ZString path);
alias LoadExport = fn ScriptRef(Runtime* rt, String source, ZString path, bool behavior, bool* callable);
alias CallExport = fn bool(Runtime* rt, ScriptRef ref, ZString callback, Entity entity);
alias ReleaseExport = fn void(Runtime* rt, ScriptRef ref);
alias ForgetEntity = fn void(Runtime* rt, Entity entity);

<*
 An adapter owns the VM in Runtime.vm and translates every exception into
 a runtime diagnostic before returning. Only close may invalidate the VM.
 A loaded export belongs to the caller until release, even during reload.
*>
struct Backend @private
{
    StartVm open;
    CloseVm close;
    StartVm install;
    RunChunk run;
    LoadExport load;
    CallExport call;
    ReleaseExport release;
    ForgetEntity forget;
    ModulePaths paths;
}

<* Try file suffixes before package entry points. A package initializer
   can resolve ./ relative to its containing package's parent. *>
struct ModulePaths @private
{
    String[] files;
    String[] packages;
    bool package_siblings;
}

fn Backend backend_for(Language language) @private
{
    switch (language)
    {
        case LUAU:
            return luau_backend();
        case LUA:
            return lua_backend();
        case QUICKJS:
            return quickjs_backend();
    }
}

fn Language language_for(ZString path) @private
{
    String name = path ? path.str_view() : "";
    if (name.ends_with(".js") || name.ends_with(".mjs"))
    {
        return QUICKJS;
    }
    return name.ends_with(".lua") ? Language.LUA : Language.LUAU;
}
