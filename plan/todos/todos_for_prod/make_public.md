# Make Amboss and app_template public

DECIDED 2026-12-08 (user): an app built on Amboss never goes public;
Amboss and app_template do, quietly, whenever convenient. The
announcement (Hacker News and the like) only after two apps built on
Amboss launched: a framework with two shipped apps is the stronger
post. Not blocked by anything; no code.

It replaces the index line "publishing this repository — `!needs` Amboss
public, after its security review": no review first, the README says
"unaudited".

## Open items

Before the switch, per repository (Amboss, app_template):

- [ ] scan the FULL history for secrets and private data: keys, signing
  material, the Apple team id, emails, device names, absolute home
  paths, private app ids. Visibility can be undone, copies cannot.
  2026-12-11: the public repositories start from one fresh commit
  (below), so the history stays private; the trees are scanned (below).
- [ ] settle the licence. 2026-12-11: Amboss MPL-2.0 (`LICENSE`,
  `CONTRIBUTING.md`), this repository MIT, llm_rules MIT.
- [ ] README: "unaudited", no support promised (issues off, or a note
  that there is no support). 2026-12-11: neither README says it yet.
- [ ] nothing in either repository describes an app's security design –
  an app's protocol lives in the app's own crates.
- [ ] an Amboss change reaches GitHub by a push of the user's – the
  agents never push.

Then:

- [ ] the switch, quietly – the checklist below, in its order.
- [ ] after both apps launched: the announcement.

## Pre-public checklist (2026-12-11)

DECIDED 2026-12-11 (user): the trees are made neutral first, the
history is not rewritten – each public repository is one fresh commit.
Done 2026-12-11: Amboss `zqnopsnx` (the plan doc of an app's additions
moved into that app's plan) and `quymuwon` (no app named in comments,
docs, tests); this repository `yzupwopk` (no app named in `plan/`).

### What the trees hold (scan 2026-12-11)

- Amboss: no app named, no `/Users/` path, no email, no key, no signing
  material, no high-entropy string. Left: one app's name as an English
  word in the SAS word list (`capabilities/crypto/src/sas_wordlist_en.txt`
  – a changed list changes every fingerprint's words); the Kotlin
  packages `ch.smithery.amboss.*`, the JNI names made of them and the
  fixture app id `ch.smithery.amboss.fixture` – Amboss's namespace; the
  author's name where it claims authorship (`Cargo.toml` `authors`, the
  README's copyright line).
- This repository: no app named; `LICENSE` and `.envrc` stay;
  `DEVELOPMENT_TEAM` empty in both Xcode projects; release signing only
  from a properties file outside the repository; the long strings are
  nix hashes. `plan/done/amboss_latest.md` names the local checkouts
  (`~/code/own/deepen-modules/…`) – no personal data, left.
- The history, private: the personal email is every commit's author;
  258 of Amboss's and 6 of this repository's commit messages carry the
  `Co-Authored-By` / `Claude-Session: https://claude.ai/code/session_…`
  trailers (the cleanup's commits too), 23 of Amboss's name the apps.
  The fresh commit leaves all of it behind.

### One fresh commit per repository

- Making the existing repository public exposes every ref GitHub holds
  of it – each branch and tag ever pushed, and `refs/pull/*` of every
  pull request, which the owner cannot delete – and through them the
  whole history. An orphan branch in the same repository hides none of
  that. The safe path is a NEW repository whose only commit is the tree.
- Per repository:
  1. the revision: its `main` after the neutral commits (this
     repository's after `Cargo.lock` follows the public Amboss, below);
  2. its tracked files only (`jj file list -r <rev>`; no `target/`,
     `.jj/`, `.git/`) copied into an empty directory;
  3. `git init` there, one commit by the public identity (below), its
     message without trailers;
  4. the new GitHub repository created private, that one commit pushed
     to `main` from that directory – never from the jj repository, whose
     other bookmarks a push can carry –, the tree looked at on GitHub,
     then switched public;
  5. the old repository stays private (archived, or renamed out of the
     way when the public one takes its name).
- The public identity: the GitHub noreply address
  (`<id>+<login>@users.noreply.github.com`), not the personal email.

### URLs that follow a new repository

When the public Amboss gets another URL than
`https://github.com/dr-mukherjees-smithery/amboss`:

- Amboss: `Cargo.toml` `repository`; the README's dependency lines and
  its `[patch."https://github.com/dr-mukherjees-smithery/amboss"]`.
- This repository: `Cargo.toml`'s eight `git =` lines, the README's
  link and checkout list, `xtask/init.sh` (`amboss_url`).
- The apps on Amboss build it by path; their `Cargo.toml` names the git
  URL in a comment only.

Whatever the URL:

- This repository's `Cargo.lock` pins a private commit
  (`#d77a92ff…`) the fresh repository does not hold: re-resolved
  against the public Amboss (`cargo update -p amboss_core`) before this
  repository's fresh commit.
- `.cargo/config.toml` (`git-fetch-with-cli`, "The Amboss repository is
  private") loses its reason once Amboss is public.
  2026-12-16: gone with the release on the public Amboss 1.0.0
  (`3b23258`); the lock pins that commit.
- llm_rules' `https://github.com/patmuk/llm_rules` (`AGENTS.md`, the
  README, `xtask/init.sh`'s `rules_url`, `xtask/tests/init_test.sh`)
  stays if llm_rules goes public there.

### Order

1. Amboss – this repository builds on it (the git lines, `Cargo.lock`).
2. llm_rules – this repository's `AGENTS.md` and `xtask/init.sh` name
   it, and the agents read it. Already public (GitHub, seen 2026-12-11):
   its tree names no project and holds no secret, but its pushed history
   – the personal email on every commit, `Claude-Session` trailers on
   six messages – is public with it; a fresh commit now hides nothing
   already copied. Its local `main` (v1.2.0) is one commit ahead of
   GitHub's.
3. This repository – once `Cargo.lock` follows the public Amboss and the
   URLs above are right.

### Open decisions (the user's)

- [ ] !decide the public identity: the noreply login, and the name the
  trees show – `LICENSE` here and in llm_rules ("Patrick Mukherjee
  (patmuk)"), Amboss's `authors` and copyright line.
- [ ] !decide the public URLs: the same names (the private repositories
  renamed) or new ones – which of the lines above change.
- [ ] !decide whether `plan/` and `todo.md` go public with this
  repository – this doc plans the announcement. Amboss's tree has no
  `plan/` any more.
- [ ] !decide the README's "unaudited" and "no support" lines (above).
- [ ] !decide llm_rules' public history (above): leave it, or a new
  repository from one fresh commit in its place.
