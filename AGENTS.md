# AGENTS.md — MyApp

The general rules are defined in ../llm_rules/LLM_RULES.md
(imported below); they are mandatory and override default behavior.
Every path they name under `LLM_GENERAL/` or `stacks/` is relative to
that directory; `LLM/` is this project's.

The latest version read was v1.2.0. If the imported file carries a later
version, read the CHANGELOG.md beside it for the entries in between,
adapt this project where an entry asks for it, and update the number
here in a commit of its own. If it carries an older one, report to the
user and stop.

If the directory is missing, tell the user and read the online backup
(https://github.com/patmuk/llm_rules), which may be older than the
local version.

@../llm_rules/LLM_RULES.md

## Amboss

This app is built on Amboss. The rules every Amboss app follows are
Amboss's own file (imported below); they are mandatory, as the general
rules are. Its paths under `app_core/`, `app_wiring/`, `shells/` and
`tests/` are this project's; a file it names without a folder lies
beside it.

@../amboss/LLM_AMBOSS_APP_RULES.md

## This project

**MyApp** is the product's name, `myapp` the name of the repository and
of its crates, `app.myapp` the id it is published under.

@LLM/LLM_PROJECT.md

@LLM/LLM_REPO_MAP.md
