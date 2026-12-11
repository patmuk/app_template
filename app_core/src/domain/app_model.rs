//! The app's own model: what the app knows of itself across launches. Its
//! `app_started` is what the start fires (`app_wiring`'s `start.rs`); an
//! app puts its start's work there – read what the start needs, name the
//! other models' start commands as follow-ups.

use amboss::internal;
use amboss_capabilities::clock::ClockEffects;
use serde::{Deserialize, Serialize};

use crate::api::{DomainModel, EventOutcome};

/// The app's state of itself (singleton: one row).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, amboss::Model)]
pub struct AppModel {
    #[persist]
    pub first_start: FirstStart,
}

/// When the app first started on this device; set once, never again.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub enum FirstStart {
    #[default]
    NotSet,
    Set(Started),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Started {
    /// In milliseconds since 1970 (UTC).
    pub at_ms: i64,
}

/// The app's model refuses nothing yet.
#[derive(thiserror::Error, Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum AppModelProcessingError {}

impl AppModel {
    /// The start of the app, once per launch (`app_wiring` reports it):
    /// the first one on this device is stamped.
    #[internal]
    pub fn app_started(
        &mut self,
        clock: &impl ClockEffects,
    ) -> Result<EventOutcome, AppModelProcessingError> {
        if self.first_start != FirstStart::NotSet {
            return Ok(EventOutcome::no_further_follow_ups());
        }
        self.first_start = FirstStart::Set(Started {
            at_ms: clock.now_ms(),
        });
        Ok(EventOutcome::no_further_follow_ups())
    }
}

#[cfg(test)]
mod tests {
    use pretty_assertions::assert_eq;

    use super::*;
    use crate::test_clock::At;

    // Scenario: the first start is stamped with the clock and saved; a
    // later start keeps the first one's instant and changes nothing.
    #[test]
    fn the_first_start_is_kept() {
        let mut app = AppModel::default();

        app.app_started(&At(5)).unwrap();
        let first = app.clone();
        app.app_started(&At(9)).unwrap();

        assert_eq!(app.first_start, FirstStart::Set(Started { at_ms: 5 }));
        assert_eq!(app, first);
    }
}
