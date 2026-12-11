-- The sample app's todos (app_core/src/domain/todo_model.rs).
CREATE TABLE todo (
    todo_id    INTEGER NOT NULL PRIMARY KEY,
    title      TEXT    NOT NULL,
    state      TEXT    NOT NULL,
    created_ms INTEGER NOT NULL,
    CHECK (state IN ('Open', 'Done'))
);
