//! The sample app's one model: a list of todos, each with a title, done or
//! open, and the instant it was created. `just remove-sample` removes this
//! file with the rest of the sample.

use std::collections::HashMap;

use amboss::ordered;
use amboss_capabilities::clock::ClockEffects;
use presentation::todo_title::{MAX_TITLE_CHARS, checked_title};
use serde::{Deserialize, Serialize};

use crate::api::{DomainModel, EventOutcome};

/// Why a title was refused (the title rule's, `presentation::todo_title`);
/// the shell words it.
pub use presentation::todo_title::TitleRefusal;

/// A todo's id: unique in the list, the next one above the highest.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct TodoId(pub u64);

impl TodoId {
    /// The id a new todo gets: one above the highest, 1 for an empty list.
    /// An id may come back once its todo was deleted.
    pub(crate) fn after(highest: Option<TodoId>) -> TodoId {
        TodoId(highest.map_or(1, |TodoId(id)| id.saturating_add(1)))
    }
}

/// What a todo says: trimmed, not empty, at most [`TodoTitle::MAX_CHARS`]
/// characters. Made only by [`TodoTitle::try_new`] – a shell's title too:
/// the core builds it with that function as it reads the shell's bytes, and
/// a title it refuses is the event's `RefusedArgument`, no command called.
#[amboss::validated(by = try_new)]
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TodoTitle(String);

impl TodoTitle {
    /// The longest title, in characters.
    pub const MAX_CHARS: u32 = MAX_TITLE_CHARS;

    /// The title of `raw`, trimmed; refused when nothing or too much is
    /// left – the rule a shell asks while the user types
    /// (`presentation::todo_title`).
    ///
    /// # Errors
    /// The title rule's refusal.
    pub fn try_new(raw: String) -> Result<Self, TitleRefusal> {
        checked_title(&raw).map(|title| Self(title.to_string()))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

/// Whether a todo is still to do.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum TodoState {
    #[default]
    Open,
    Done,
}

impl TodoState {
    /// Done for an open todo, open for a done one.
    pub fn toggled(self) -> Self {
        match self {
            TodoState::Open => TodoState::Done,
            TodoState::Done => TodoState::Open,
        }
    }
}

/// One todo of the list.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Todo {
    pub title: TodoTitle,
    pub state: TodoState,
    /// When it was added, in milliseconds since 1970 (UTC).
    pub created_ms: i64,
}

/// The list of todos (hashmap of struct: a row per todo).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, amboss::Model)]
pub struct TodoModel {
    #[persist]
    pub todos: HashMap<TodoId, Todo>,
}

#[derive(thiserror::Error, Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum TodoModelProcessingError {
    #[error("there is no todo {id:?}")]
    UnknownTodo { id: TodoId },
}

impl TodoModel {
    /// Adds an open todo titled `title`, created now.
    ///
    /// # Errors
    /// None: its title was checked as it was made ([`TodoTitle`]).
    pub fn add(
        &mut self,
        title: TodoTitle,
        clock: &impl ClockEffects,
    ) -> Result<EventOutcome, TodoModelProcessingError> {
        let id = TodoId::after(self.todos.keys().max_by_key(|TodoId(id)| *id).copied());
        self.todos.insert(
            id,
            Todo {
                title,
                state: TodoState::Open,
                created_ms: clock.now_ms(),
            },
        );
        Ok(EventOutcome::no_further_follow_ups())
    }

    /// Marks an open todo done, a done one open again.
    ///
    /// # Errors
    /// `UnknownTodo` when the list holds no such todo.
    #[ordered(todos, by_id = id)]
    pub fn toggle_done(&mut self, id: TodoId) -> Result<EventOutcome, TodoModelProcessingError> {
        let todo = self.todo_mut(id)?;
        todo.state = todo.state.toggled();
        Ok(EventOutcome::no_further_follow_ups())
    }

    /// Gives a todo a new title; the last one emitted wins.
    ///
    /// # Errors
    /// `UnknownTodo` when the list holds no such todo.
    #[ordered(todos, by_id = id, superseded)]
    pub fn rename(
        &mut self,
        id: TodoId,
        title: TodoTitle,
    ) -> Result<EventOutcome, TodoModelProcessingError> {
        let todo = self.todo_mut(id)?;
        if todo.title == title {
            return Ok(EventOutcome::no_further_follow_ups());
        }
        todo.title = title;
        Ok(EventOutcome::no_further_follow_ups())
    }

    /// Removes a todo from the list.
    ///
    /// # Errors
    /// `UnknownTodo` when the list holds no such todo.
    #[ordered(todos, by_id = id)]
    pub fn delete(&mut self, id: TodoId) -> Result<EventOutcome, TodoModelProcessingError> {
        self.todos
            .remove(&id)
            .ok_or(TodoModelProcessingError::UnknownTodo { id })?;
        Ok(EventOutcome::no_further_follow_ups())
    }

    /// Removes every done todo; the open ones stay.
    pub fn clear_done(&mut self) -> Result<EventOutcome, TodoModelProcessingError> {
        let before = self.todos.len();
        self.todos
            .retain(|_, todo| matches!(todo.state, TodoState::Open));
        if self.todos.len() == before {
            return Ok(EventOutcome::no_further_follow_ups());
        }
        Ok(EventOutcome::no_further_follow_ups())
    }

    fn todo_mut(&mut self, id: TodoId) -> Result<&mut Todo, TodoModelProcessingError> {
        self.todos
            .get_mut(&id)
            .ok_or(TodoModelProcessingError::UnknownTodo { id })
    }
}

#[cfg(test)]
mod tests {
    use pretty_assertions::assert_eq;

    use super::*;
    use crate::test_clock::At;

    const NOW: i64 = 1_790_000_000_000;

    fn title(raw: &str) -> TodoTitle {
        TodoTitle::try_new(raw.to_string()).unwrap()
    }

    // Scenario: a title is trimmed; one of blanks only is refused as empty,
    // one of 201 characters as too long, one of 200 is taken.
    #[test]
    fn a_title_is_trimmed_and_held_to_its_bounds() {
        assert_eq!(title("  milk \n").as_str(), "milk");
        assert_eq!(
            TodoTitle::try_new(" \t ".to_string()),
            Err(TitleRefusal::Empty)
        );
        assert_eq!(
            TodoTitle::try_new("é".repeat(201)),
            Err(TitleRefusal::TooLong { max: 200 })
        );
        assert_eq!(title(&"é".repeat(200)).as_str().chars().count(), 200);
    }

    // Scenario: an added todo is in the list, open, with the instant it was
    // created.
    #[test]
    fn an_added_todo_is_open_and_stamped() {
        let mut model = TodoModel::default();
        model.add(title("  buy milk "), &At(NOW)).unwrap();
        assert_eq!(
            model.todos,
            HashMap::from([(
                TodoId(1),
                Todo {
                    title: title("buy milk"),
                    state: TodoState::Open,
                    created_ms: NOW,
                },
            )])
        );
    }

    // Scenario: a new id is one above the highest, whatever ids lie below
    // it.
    #[test]
    fn a_new_id_is_one_above_the_highest() {
        let mut model = TodoModel::default();
        model.add(title("a"), &At(NOW)).unwrap();
        model.add(title("b"), &At(NOW)).unwrap();
        model.delete(TodoId(1)).unwrap();
        model.add(title("c"), &At(NOW)).unwrap();
        let mut ids: Vec<u64> = model.todos.keys().map(|TodoId(id)| *id).collect();
        ids.sort_unstable();
        assert_eq!(ids, [2, 3]);
    }

    /// A model holding open todos of these titles, ids 1, 2, ….
    fn with_todos(titles: &[&str]) -> TodoModel {
        let mut model = TodoModel::default();
        for raw in titles {
            model.add(title(raw), &At(NOW)).unwrap();
        }
        model
    }

    fn state(model: &TodoModel, id: u64) -> TodoState {
        model.todos[&TodoId(id)].state
    }

    // Scenario: toggling marks an open todo done, and a done one open again.
    #[test]
    fn toggling_flips_the_state() {
        let mut model = with_todos(&["a"]);
        model.toggle_done(TodoId(1)).unwrap();
        assert_eq!(state(&model, 1), TodoState::Done);
        model.toggle_done(TodoId(1)).unwrap();
        assert_eq!(state(&model, 1), TodoState::Open);
    }

    // Scenario: a rename replaces the title; the same title changes
    // nothing.
    #[test]
    fn a_rename_replaces_the_title() {
        let mut model = with_todos(&["a"]);
        model.rename(TodoId(1), title(" b ")).unwrap();
        assert_eq!(model.todos[&TodoId(1)].title, title("b"));
        let renamed = model.clone();
        model.rename(TodoId(1), title("b")).unwrap();
        assert_eq!(model, renamed, "the same title changed nothing");
    }

    // Scenario: a delete removes the todo; a todo the list does not hold is
    // refused by toggle, rename and delete alike.
    #[test]
    fn a_delete_removes_and_an_unknown_id_is_refused() {
        let mut model = with_todos(&["a", "b"]);
        model.delete(TodoId(1)).unwrap();
        assert_eq!(model.todos.keys().copied().collect::<Vec<_>>(), [TodoId(2)]);
        let unknown = TodoModelProcessingError::UnknownTodo { id: TodoId(1) };
        assert_eq!(model.delete(TodoId(1)).unwrap_err(), unknown);
        assert_eq!(model.toggle_done(TodoId(1)).unwrap_err(), unknown);
        assert_eq!(model.rename(TodoId(1), title("c")).unwrap_err(), unknown);
    }

    // Scenario: a toggle, a rename and a delete of one todo keep one
    // order – emitted as quick taps, they land in the order emitted (the
    // runtime's order book, tested in Amboss) –, another todo's keep their
    // own; only a rename may be superseded by the next rename; add and
    // clear keep none.
    #[test]
    fn the_taps_on_one_todo_keep_one_order() {
        use crate::api::{Events, TodoModelCommand};
        use amboss_core::CoreEvent;

        let order = |command: TodoModelCommand| Events::from(command).ordered_on();
        let toggle = order(TodoModelCommand::ToggleDone(TodoId(1))).unwrap();
        let rename = order(TodoModelCommand::Rename(TodoId(1), title("b"))).unwrap();
        let delete = order(TodoModelCommand::Delete(TodoId(1))).unwrap();
        let other = order(TodoModelCommand::Delete(TodoId(2))).unwrap();
        assert_eq!((toggle.key, rename.key), (delete.key, delete.key));
        assert_ne!(other.key, delete.key);
        assert_eq!(
            [
                toggle.supersedable.is_some(),
                rename.supersedable.is_some(),
                delete.supersedable.is_some()
            ],
            [false, true, false]
        );
        assert!(order(TodoModelCommand::Add(title("a"))).is_none());
        assert!(order(TodoModelCommand::ClearDone).is_none());
    }

    // Scenario: clearing removes the done todos and keeps the open ones;
    // with none done it changes nothing.
    #[test]
    fn clearing_removes_the_done_ones() {
        let mut model = with_todos(&["a", "b", "c"]);
        let none_done = model.clone();
        model.clear_done().unwrap();
        assert_eq!(model, none_done);
        model.toggle_done(TodoId(2)).unwrap();
        model.clear_done().unwrap();
        let mut ids: Vec<u64> = model.todos.keys().map(|TodoId(id)| *id).collect();
        ids.sort_unstable();
        assert_eq!(ids, [1, 3]);
    }
}
