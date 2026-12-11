//! The sample's view: the list as the screen shows it.

use serde::{Deserialize, Serialize};

use crate::domain::todo_model::{TodoId, TodoModel, TodoState};

/// The list, oldest first, and how many todos are open.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TodoList {
    pub todos: Vec<TodoRow>,
    pub open_count: u32,
}

/// One todo as the list shows it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TodoRow {
    pub id: TodoId,
    pub title: String,
    pub state: TodoState,
    /// When it was added, in milliseconds since 1970 (UTC); the shell
    /// formats it.
    pub created_ms: i64,
}

/// The todos, oldest first (the ids grow with each add).
#[amboss::view]
pub fn todo_list(todos: &TodoModel) -> TodoList {
    let mut rows: Vec<TodoRow> = todos
        .todos
        .iter()
        .map(|(id, todo)| TodoRow {
            id: *id,
            title: todo.title.as_str().to_string(),
            state: todo.state,
            created_ms: todo.created_ms,
        })
        .collect();
    rows.sort_by_key(|row| row.id.0);
    let open_count = rows
        .iter()
        .filter(|row| matches!(row.state, TodoState::Open))
        .count();
    TodoList {
        todos: rows,
        open_count: u32::try_from(open_count).unwrap_or(u32::MAX),
    }
}

#[cfg(test)]
mod tests {
    use pretty_assertions::assert_eq;

    use super::*;
    use crate::domain::todo_model::TodoTitle;
    use crate::test_clock::At;

    // Scenario: the list shows the todos oldest first, and the count of the
    // open ones.
    #[test]
    fn the_list_is_oldest_first_with_the_open_count() {
        let mut model = TodoModel::default();
        for (title, at) in [("first", 10), ("second", 20), ("third", 30)] {
            let title = TodoTitle::try_new(title.to_string()).unwrap();
            model.add(title, &At(at)).unwrap();
        }
        model.toggle_done(TodoId(2)).unwrap();
        let list = todo_list(&model);
        let shown: Vec<(u64, &str, TodoState, i64)> = list
            .todos
            .iter()
            .map(|row| (row.id.0, row.title.as_str(), row.state, row.created_ms))
            .collect();
        assert_eq!(
            shown,
            [
                (1, "first", TodoState::Open, 10),
                (2, "second", TodoState::Done, 20),
                (3, "third", TodoState::Open, 30),
            ]
        );
        assert_eq!(list.open_count, 2);
    }
}
