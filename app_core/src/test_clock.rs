//! The clock a unit test hands a command: it stands at the instant the
//! test names, in UTC. Amboss's `MockClock` runs on with real time, which
//! a test's exact instants cannot take.

use amboss_capabilities::clock::ClockEffects;

/// The clock at the given milliseconds since 1970.
pub(crate) struct At(pub(crate) i64);

impl ClockEffects for At {
    fn now_ms(&self) -> i64 {
        self.0
    }

    fn utc_offset_seconds(&self, _at_ms: i64) -> i32 {
        0
    }
}
