module glint::modules::script;
import glint::meta, glint::platform::log;

typedef Log meta::@Singleton("glint.log") = meta::Stateless;

fn void Log.trace(self, ZString message) @Method => log::trace("%s", message);
fn void Log.debug(self, ZString message) @Method => log::debug("%s", message);
fn void Log.info(self, ZString message) @Method => log::info("%s", message);
fn void Log.warn(self, ZString message) @Method => log::warn("%s", message);
fn void Log.error(self, ZString message) @Method => log::error("%s", message);

faultdef LOG_FATAL;

// Script errors must unwind the VM without terminating the host process.
fn void? Log.fatal(self, ZString message) @Method
{
    log::error("%s", message);
    return LOG_FATAL~;
}
