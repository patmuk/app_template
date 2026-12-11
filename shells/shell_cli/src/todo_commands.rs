//! The sample's lines: what each emits or shows.

use app_wiring::api::runtime_api::call_shell_fn;
use app_wiring::i18n::{Language, Phrase, text};
use rust_shell_client::layer::shell_fns::ShellFns;
use rust_shell_client::layer::{
    TextPhrase, TitleRefusal, TodoId, TodoList, TodoState, TodoTitle, ViewKind, todo_model_event,
};
use rust_shell_client::shell_call;
use time::OffsetDateTime;

use crate::{CliClient, Line, Part};

pub(crate) const PART: Part = Part {
    help: "\
add <title>          add a todo
done <id>            mark it done, or open again
rename <id> <title>  give it another title
delete <id>          remove it
clear                remove the done ones
list                 the todos
check <title>        what the title rule says of it, as a shell asks while the user types",
    parse,
};

/// What `line` asks for; none when its word is not the sample's.
fn parse(line: &str, client: &CliClient, language: Language) -> Option<Result<Line, String>> {
    let (word, rest) = line.split_once(' ').unwrap_or((line, ""));
    Some(match word {
        "add" => Ok(Line::Emit(todo_model_event::add(TodoTitle(
            rest.to_string(),
        )))),
        "done" => todo_id(rest).map(|id| Line::Emit(todo_model_event::toggle_done(id))),
        "rename" => {
            let (id, title) = rest.split_once(' ').unwrap_or((rest, ""));
            todo_id(id)
                .map(|id| Line::Emit(todo_model_event::rename(id, TodoTitle(title.to_string()))))
        }
        "delete" => todo_id(rest).map(|id| Line::Emit(todo_model_event::delete(id))),
        "clear" => Ok(Line::Emit(todo_model_event::clear_done())),
        "list" => shown(client, language).map(Line::Show),
        "check" => checked(rest, language).map(Line::Show),
        _ => return None,
    })
}

fn todo_id(raw: &str) -> Result<TodoId, String> {
    raw.trim()
        .parse()
        .map(TodoId)
        .map_err(|_| format!("not a todo's id: {raw:?}"))
}

/// The refusal a title would meet, worded; "ok" when it would be taken.
fn checked(draft: &str, language: Language) -> Result<Vec<String>, String> {
    let refusal = ShellFns(|kind, args: &[u8]| shell_call(call_shell_fn(kind, args)))
        .title_refusal(draft.to_string())
        .map_err(|error| format!("the title rule did not answer: {error:?}"))?;
    let phrase = match refusal {
        None => return Ok(vec!["ok".to_string()]),
        Some(TitleRefusal::Empty) => TextPhrase::TitleEmpty,
        Some(TitleRefusal::TooLong { max }) => TextPhrase::TitleTooLong {
            max: i64::from(max),
        },
    };
    Ok(vec![phrase.text(language)])
}

fn shown(client: &CliClient, language: Language) -> Result<Vec<String>, String> {
    let list = client
        .view(ViewKind::TodoList.value(), &[], TodoList::from_bytes)
        .map_err(|error| error.to_string())?;
    if list.todos.is_empty() {
        return Ok(vec![text(language, &Phrase::NoTodos)]);
    }
    let count = i64::from(list.open_count);
    Ok(list
        .todos
        .iter()
        .map(|row| {
            let mark = match row.state {
                TodoState::Open => ' ',
                TodoState::Done => 'x',
            };
            format!(
                "{:>3} [{mark}] {}  ({})",
                row.id.0,
                row.title,
                utc_minute(row.created_ms)
            )
        })
        .chain([text(language, &Phrase::OpenTodos { count })])
        .collect())
}

/// `YYYY-MM-DD hh:mm UTC` of milliseconds since 1970. A REPL has no
/// locale: the shells format in the user's.
fn utc_minute(ms: i64) -> String {
    match OffsetDateTime::from_unix_timestamp(ms.div_euclid(1000)) {
        Ok(at) => format!(
            "{:04}-{:02}-{:02} {:02}:{:02} UTC",
            at.year(),
            u8::from(at.month()),
            at.day(),
            at.hour(),
            at.minute()
        ),
        Err(_out_of_range) => format!("{ms} ms"),
    }
}

#[cfg(test)]
mod tests {
    use super::utc_minute;

    // Scenario: an instant is shown as its UTC minute.
    #[test]
    fn an_instant_is_its_utc_minute() {
        assert_eq!(utc_minute(0), "1970-01-01 00:00 UTC");
        assert_eq!(utc_minute(1_790_000_000_000), "2026-09-21 14:13 UTC");
        assert_eq!(utc_minute(951_782_400_000), "2000-02-29 00:00 UTC");
    }
}
