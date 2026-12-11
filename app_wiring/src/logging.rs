//! The process's `log` sink: on Apple platforms the unified log (subsystem
//! `app.myapp`, category `rust`), on Android logcat (tag `myapp`).
//! Installed once, by the first runtime a bridge builds; every bridge
//! calls it.

use std::sync::OnceLock;

/// What reaches the platform's log: the domain's traces (`info`) and up.
#[cfg(any(target_os = "ios", target_os = "macos", target_os = "android"))]
const NATIVE_LOG_LEVEL: log::LevelFilter = log::LevelFilter::Info;

#[cfg(any(target_os = "ios", target_os = "macos"))]
struct UnifiedLog(oslog::OsLog);

#[cfg(any(target_os = "ios", target_os = "macos"))]
impl log::Log for UnifiedLog {
    fn enabled(&self, metadata: &log::Metadata) -> bool {
        metadata.level() <= NATIVE_LOG_LEVEL
    }

    fn log(&self, record: &log::Record) {
        if self.enabled(record.metadata()) {
            self.0.with_level(
                record.level().into(),
                &format!("{}: {}", record.target(), record.args()),
            );
        }
    }

    fn flush(&self) {}
}

/// Installs the sink; a second call, or another logger already installed,
/// changes nothing.
pub fn install() {
    static INSTALLED: OnceLock<()> = OnceLock::new();
    INSTALLED.get_or_init(|| {
        #[cfg(any(target_os = "ios", target_os = "macos"))]
        {
            static SINK: OnceLock<UnifiedLog> = OnceLock::new();
            let sink = SINK.get_or_init(|| UnifiedLog(oslog::OsLog::new("app.myapp", "rust")));
            if log::set_logger(sink).is_ok() {
                log::set_max_level(NATIVE_LOG_LEVEL);
            }
        }
        #[cfg(target_os = "android")]
        android_logger::init_once(
            android_logger::Config::default()
                .with_max_level(NATIVE_LOG_LEVEL)
                .with_tag("myapp"),
        );
    });
}
