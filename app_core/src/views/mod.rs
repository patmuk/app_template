//! What the shells show: one view function per information need, over the
//! models it reads. `#[amboss::view]` makes each a view query, and
//! `#[generate_core_api]` derives from its signature which steps make it
//! stale (`dirty_views`). `views` may use `domain`, never the reverse.

pub mod todo_list;
