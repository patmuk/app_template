//! `locales/` as `$OUT_DIR/phrases.rs`: the `Phrase` enum and every
//! language's wordings (`amboss_i18n_catalog::build_phrases`).

fn main() -> std::process::ExitCode {
    amboss_i18n_catalog::build_phrases("locales")
}
