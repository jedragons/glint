module glint::tools::definitions;

extern fn int export_definitions(int argc, ZString* argv) @cname("gscript_export_definitions");

fn int run(int argc, ZString* argv) @export("main") => export_definitions(argc, argv);
