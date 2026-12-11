//! A REPL on the real core with a store in memory – for trying the domain
//! without a device. Like every shell it emits events, reads views and
//! words what the core tells from the catalog, all as the bytes the
//! schema's typed layer writes and reads (`rust_shell_client`); it holds no
//! domain state. Its own lines (the prompt, the help) are a developer's, in
//! English.

use std::fmt;
use std::io::{self, BufRead, Write};
use std::process::ExitCode;

use amboss_capabilities::clock::SystemClock;
use amboss_capabilities::persistence::InMemoryPersistence;
use app_wiring::api::shell_api::capabilities::AppCapabilitiesImpl;
use app_wiring::i18n::Language;
use app_wiring::runtime::{LoadedRuntime, ShellRuntime, StaleViews, store_failed};
use rust_shell_client::{Client, CoreError, StartFailed, instruction_phrase};

mod todo_commands;

/// The parts of the REPL, each with its lines: a listing.
const PARTS: &[Part] = &[todo_commands::PART];

pub(crate) type CliClient = Client<AppCapabilitiesImpl<InMemoryPersistence, SystemClock>>;

/// A part's lines: their help, and what a line of them asks for (none
/// when its word is not the part's).
pub(crate) struct Part {
    pub(crate) help: &'static str,
    pub(crate) parse: fn(&str, &CliClient, Language) -> Option<Result<Line, String>>,
}

/// What a line asks the REPL to do.
pub(crate) enum Line {
    /// Emit the event (its bytes), its command's change made with all it
    /// leads to.
    #[allow(
        dead_code,
        reason = "only a part's line emits; an app without parts has none"
    )]
    Emit(Vec<u8>),
    /// Print the views' lines.
    Show(Vec<String>),
    Help,
    Quit,
}

/// A failed start or a broken terminal is told on stderr as its text – the
/// core's, the store's –, never as its `Debug`, and the exit is non-zero.
fn main() -> ExitCode {
    exit_with(run(), &mut io::stderr())
}

fn exit_with(result: Result<(), Box<dyn std::error::Error>>, stderr: &mut impl Write) -> ExitCode {
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            // Nothing is left to tell when stderr cannot be written either.
            let _ = writeln!(stderr, "{error}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let language = Language::negotiate(&preferred_languages());
    let loaded = InMemoryPersistence::new()
        .map_err(|error| store_failed(&error))
        .and_then(|persistence| {
            LoadedRuntime::new(AppCapabilitiesImpl::new(persistence, SystemClock))
        });
    let shell = match loaded {
        Ok(loaded) => ShellRuntime::without_job_thread(loaded),
        Err(failed) => {
            let failed = StartFailed::of_open(failed)?;
            return Err(Box::new(NotStarted { failed, language }));
        }
    };
    // The REPL pulls what it shows when it shows it: no stale notices, no
    // view named at the open. An error no domain code handled is printed.
    let listener = StaleViews::default().with_unhandled_told_to(|message| println!("{message}"));
    let (client, constants) = Client::open(shell, listener, Vec::new())?;
    client.start();

    println!("{}\n{}", constants.app_name, help());
    let stdin = io::stdin();
    loop {
        print!("> ");
        io::stdout().flush()?;
        let mut line = String::new();
        if stdin.lock().read_line(&mut line)? == 0 {
            return Ok(());
        }
        match parse(line.trim(), &client, language) {
            Ok(Line::Emit(event)) => {
                if let Err(error) = emit(&client, &event) {
                    println!("{}", worded(&error, language));
                }
            }
            Ok(Line::Show(lines)) => lines.iter().for_each(|line| println!("{line}")),
            Ok(Line::Help) => println!("{}", help()),
            Ok(Line::Quit) => return Ok(()),
            Err(usage) => println!("{usage}"),
        }
    }
}

/// A start that failed, told as every shell's start-failed screen tells
/// it: what to do – the core's start-failed rule –, then the core's text of
/// the error, in the user's language; where the rule cannot be asked, the
/// error's line alone. The REPL offers none of the screen's actions: its
/// store is in memory, opened afresh by the next run.
#[derive(Debug)]
struct NotStarted {
    failed: StartFailed,
    language: Language,
}

impl fmt::Display for NotStarted {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        let error_line = self.failed.error_line().text(self.language);
        match self.failed.help() {
            Ok(help) => write!(
                formatter,
                "{}\n{error_line}",
                instruction_phrase(help.instruction).text(self.language)
            ),
            Err(_) => formatter.write_str(&error_line),
        }
    }
}

impl std::error::Error for NotStarted {}

/// The REPL's own words, then each part's.
fn parse(line: &str, client: &CliClient, language: Language) -> Result<Line, String> {
    match line.split_once(' ').map_or(line, |(word, _)| word) {
        "help" => Ok(Line::Help),
        "quit" | "exit" => Ok(Line::Quit),
        "" => Ok(Line::Show(Vec::new())),
        word => PARTS
            .iter()
            .find_map(|part| (part.parse)(line, client, language))
            .unwrap_or_else(|| Err(format!("unknown: {word}\n{}", help()))),
    }
}

fn help() -> String {
    PARTS
        .iter()
        .map(|part| part.help)
        .chain(["help                 this\nquit                 leave (the store is in memory: nothing is kept)"])
        .collect::<Vec<_>>()
        .join("\n")
}

fn emit(client: &CliClient, event: &[u8]) -> Result<(), CoreError> {
    client.process_event(event)?;
    client.run_due_jobs();
    Ok(())
}

/// A refusal in the user's language; any other error as the core says it.
fn worded(error: &CoreError, language: Language) -> String {
    match error {
        CoreError::Refused { phrase, .. } => phrase.text(language),
        other => other.to_string(),
    }
}

/// The languages the environment prefers (`LANG`, `de_CH.UTF-8` → `de-CH`).
fn preferred_languages() -> Vec<String> {
    std::env::var("LANG")
        .ok()
        .and_then(|lang| lang.split('.').next().map(|tag| tag.replace('_', "-")))
        .into_iter()
        .collect()
}

#[cfg(test)]
mod tests {
    use std::process::ExitCode;

    use app_wiring::i18n::Language;
    use rust_shell_client::layer::{OpenFailure, ProcessingError, TextPhrase};
    use rust_shell_client::{CoreError, StartFailed};

    use super::{NotStarted, exit_with};

    // Scenario: the start fails – the core answers an error – and the CLI
    // tells the core's text on stderr, not the error's Debug, and exits
    // non-zero.
    #[test]
    fn a_failed_start_is_told_as_its_text() {
        let failed = CoreError::Failed {
            error: ProcessingError::Malformed {
                reason: "no OpenMessage".to_string(),
            },
            message: "the store could not be opened".to_string(),
        };
        let mut stderr = Vec::new();
        assert_eq!(
            exit_with(Err(Box::new(failed)), &mut stderr),
            ExitCode::FAILURE
        );
        assert_eq!(
            String::from_utf8(stderr).unwrap(),
            "the store could not be opened\n"
        );
        assert_eq!(exit_with(Ok(()), &mut Vec::new()), ExitCode::SUCCESS);
    }

    // Scenario: the app's state does not load – a file of other bytes –:
    // the CLI prints what the start-failed screen tells – start fresh, then
    // the core's text – in the user's language, and exits non-zero.
    #[test]
    fn a_start_that_failed_is_told_as_the_screen_tells_it() {
        let failed = StartFailed {
            reason: Some(OpenFailure::Unreadable),
            may_open_again: false,
            message: "file is not a database".to_string(),
            constants: None,
        };
        Language::all().for_each(|language| {
            let mut stderr = Vec::new();
            let not_started = NotStarted {
                failed: failed.clone(),
                language,
            };
            assert_eq!(
                exit_with(Err(Box::new(not_started)), &mut stderr),
                ExitCode::FAILURE
            );
            let error_line = TextPhrase::StartFailed {
                reason: "file is not a database".to_string(),
            };
            assert_eq!(
                String::from_utf8(stderr).unwrap(),
                format!(
                    "{}\n{}\n",
                    TextPhrase::StartFailedUnreadable.text(language),
                    error_line.text(language)
                )
            );
        });
    }
}

// >>> sample
// The sample's refusal: `just remove-sample` removes these tests with it.
#[cfg(test)]
mod sample_tests {
    use app_wiring::i18n::Language;
    use rust_shell_client::CoreError;
    use rust_shell_client::layer::{ProcessingError, TextPhrase};

    use super::worded;

    fn refused() -> CoreError {
        CoreError::Refused {
            error: ProcessingError::RefusedArgument {
                field: "TodoModel::add.title (TodoTitle)".to_string(),
                reason: "the title is empty".to_string(),
            },
            phrase: TextPhrase::TitleEmpty,
        }
    }

    // Scenario: a refused command is printed as its phrase in the user's
    // language, never as the error's Debug.
    #[test]
    fn a_refusal_is_worded_in_the_users_language() {
        Language::all().for_each(|language| {
            let line = worded(&refused(), language);
            assert_eq!(line, TextPhrase::TitleEmpty.text(language));
            assert!(!line.contains("RefusedArgument"));
        });
    }
}
// <<< sample
