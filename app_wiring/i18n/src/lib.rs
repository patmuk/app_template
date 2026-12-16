//! The app's texts in every language it speaks, English the source, two
//! files per language: `locales/<tag>.core.ftl` – the phrases, what the
//! core tells and Rust names – and `locales/<tag>.shell.ftl` – the texts a
//! screen names itself. Here: the generated `Phrase` – a variant per
//! phrase, its arguments typed –, `Language` and `text` to word a phrase
//! in Rust, and the phrase of every value the domain tells. The shells word
//! a phrase and name their own texts from their platform's files, which
//! `cargo xtask i18n` writes.

#![cfg_attr(
    not(test),
    deny(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::indexing_slicing
    )
)]

use app_core::api::runtime_api::ProcessingError;

amboss_i18n::include_phrases!();

/// A phrase as a shell that speaks bytes reads it: a `PhraseMessage`.
pub use amboss_i18n::to_flat;

mod todo;

/// The phrase a shell shows for a command's refusal the user can answer
/// (a title to fix); None for an error that is no refusal.
pub fn refusal(error: &ProcessingError) -> Option<Phrase> {
    todo::refusal(error)
}

#[cfg(test)]
mod tests {
    use amboss_i18n::Phrases;

    use super::Phrase;

    // Scenario: every language the app speaks words every phrase – a text
    // missing in one would show the English in its place.
    #[test]
    fn every_language_words_every_phrase() {
        for (tag, table) in Phrase::TAGS.iter().zip(Phrase::TABLES) {
            let missing = table.iter().filter(|wording| wording.is_none()).count();
            assert_eq!(missing, 0, "{tag} lacks {missing} phrases");
        }
    }
}
