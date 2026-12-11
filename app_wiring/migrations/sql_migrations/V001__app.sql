-- The app's own model (app_core/src/domain/app_model.rs): its first start,
-- one row once set.
CREATE TABLE app (
    id    INTEGER PRIMARY KEY CHECK (id = 0),
    at_ms INTEGER NOT NULL
);
