//! The phrases of what the sample's model tells.

use app_core::api::runtime_api::ProcessingError;
use app_core::domain::todo_model::TitleRefusal;

use crate::Phrase;

/// The phrase of a refused title.
pub fn title_refusal(refusal: TitleRefusal) -> Phrase {
    match refusal {
        TitleRefusal::Empty => Phrase::TitleEmpty,
        TitleRefusal::TooLong { max } => Phrase::TitleTooLong {
            max: i64::from(max),
        },
    }
}

/// The phrase of a title the core refused as it read a shell's bytes
/// (`TodoTitle`, validated by the title rule): the rule's refusal, read back
/// by its type.
pub(crate) fn refusal(error: &ProcessingError) -> Option<Phrase> {
    match error {
        ProcessingError::RefusedArgument { refusal, .. } => refusal
            .error::<TitleRefusal>()
            .map(|refusal| title_refusal(*refusal)),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use amboss_core::flat::ArgumentRefusal;

    use crate::{Language, text};

    use super::*;

    // Scenario: a refused title is worded in English and in German.
    #[test]
    fn a_refused_title_is_worded_in_each_language() {
        let german = Language::from_tag("de");
        let too_long = title_refusal(TitleRefusal::TooLong { max: 200 });
        assert_eq!(
            text(Language::ENGLISH, &title_refusal(TitleRefusal::Empty)),
            "A todo needs a title."
        );
        assert_eq!(
            text(Language::ENGLISH, &too_long),
            "A title has at most 200 characters."
        );
        assert_eq!(
            text(german, &title_refusal(TitleRefusal::Empty)),
            "Ein Todo braucht einen Titel."
        );
        assert_eq!(
            text(german, &too_long),
            "Ein Titel hat höchstens 200 Zeichen."
        );
    }

    // Scenario: a title the core refused as it read a shell's bytes – the
    // command's argument `title`, built by `TodoTitle::try_new` – is worded
    // as the title rule words it, its arguments kept; an argument refused
    // with another type's error is no refusal of a title.
    #[test]
    fn a_title_refused_at_the_read_is_worded_by_the_title_rule() {
        let refused = |refusal: TitleRefusal| ProcessingError::RefusedArgument {
            field: "TodoModel::add.title (TodoTitle)".to_string(),
            reason: refusal.to_string(),
            refusal: ArgumentRefusal::new(refusal),
        };
        assert_eq!(
            refusal(&refused(TitleRefusal::Empty)),
            Some(Phrase::TitleEmpty)
        );
        assert_eq!(
            refusal(&refused(TitleRefusal::TooLong { max: 200 })),
            Some(Phrase::TitleTooLong { max: 200 })
        );
        let other = ProcessingError::RefusedArgument {
            field: "TodoModel::add.title (TodoTitle)".to_string(),
            reason: "no".to_string(),
            refusal: ArgumentRefusal::new("no"),
        };
        assert_eq!(refusal(&other), None);
    }

    // Scenario: the count of the open todos is one choice on the number.
    #[test]
    fn the_open_count_is_worded_by_its_number() {
        let german = Language::from_tag("de");
        assert_eq!(
            text(Language::ENGLISH, &Phrase::OpenTodos { count: 1 }),
            "1 open todo"
        );
        assert_eq!(
            text(Language::ENGLISH, &Phrase::OpenTodos { count: 3 }),
            "3 open todos"
        );
        assert_eq!(
            text(german, &Phrase::OpenTodos { count: 1 }),
            "1 offenes Todo"
        );
        assert_eq!(
            text(german, &Phrase::OpenTodos { count: 3 }),
            "3 offene Todos"
        );
    }
}
