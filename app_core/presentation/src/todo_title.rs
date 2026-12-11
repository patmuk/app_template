//! The sample's title rule: what a todo's title may be, the one rule an
//! added, a renamed and a typed title are held to. `app_core`'s
//! `TodoTitle` is made by it; a shell asks it while the user types
//! ([`title_refusal`]). `just remove-sample` removes this file with the
//! rest of the sample.

use std::fmt;

use serde::{Deserialize, Serialize};

/// The longest title, in characters.
pub const MAX_TITLE_CHARS: u32 = 200;

/// Why a title was refused; the shell words it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TitleRefusal {
    /// Nothing but blanks.
    Empty,
    /// More than `max` characters.
    TooLong { max: u32 },
}

/// The refusal's text where no phrase words it: a developer's, in English.
impl fmt::Display for TitleRefusal {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Empty => formatter.write_str("the title is empty"),
            Self::TooLong { max } => write!(formatter, "the title has more than {max} characters"),
        }
    }
}

/// The title `raw` makes, trimmed; refused when nothing or more than
/// [`MAX_TITLE_CHARS`] characters are left.
///
/// # Errors
/// The refusal: [`TitleRefusal::Empty`] for blanks only,
/// [`TitleRefusal::TooLong`] for a title too long.
pub fn checked_title(raw: &str) -> Result<&str, TitleRefusal> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(TitleRefusal::Empty);
    }
    if trimmed.chars().count() > MAX_TITLE_CHARS as usize {
        return Err(TitleRefusal::TooLong {
            max: MAX_TITLE_CHARS,
        });
    }
    Ok(trimmed)
}

/// The refusal a title typed so far would meet if it were added or a todo
/// renamed to it now; none when it would be taken. A shell calls it as the
/// user types, within the frame.
#[amboss::shell_fn]
pub fn title_refusal(draft: &str) -> Option<TitleRefusal> {
    checked_title(draft).err()
}

#[cfg(test)]
mod tests {
    use pretty_assertions::assert_eq;

    use super::*;

    // Scenario: a title is trimmed; one of blanks only is refused as empty,
    // one of 201 characters as too long, one of 200 is taken.
    #[test]
    fn a_title_is_trimmed_and_held_to_its_bounds() {
        assert_eq!(checked_title("  milk \n"), Ok("milk"));
        assert_eq!(checked_title(" \t "), Err(TitleRefusal::Empty));
        assert_eq!(
            checked_title(&"é".repeat(201)),
            Err(TitleRefusal::TooLong { max: 200 })
        );
        assert_eq!(
            checked_title(&"é".repeat(200)).map(|title| title.chars().count()),
            Ok(200)
        );
    }

    // Scenario: a draft is refused as an added title would be, and a title
    // that would be taken meets no refusal.
    #[test]
    fn a_draft_meets_the_refusal_an_added_title_would() {
        assert_eq!(title_refusal(""), Some(TitleRefusal::Empty));
        assert_eq!(
            title_refusal(&"a".repeat(201)),
            Some(TitleRefusal::TooLong { max: 200 })
        );
        assert_eq!(title_refusal(" buy milk "), None);
    }
}
