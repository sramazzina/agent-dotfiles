# Anchor rename `~/.agent-dotfiles` → `~/.dotfiles` — design

Date: 2026-12-11. Size: small change.

## Intent

The repo is now `sramazzina/dotfiles`; the installed clone should be `~/.dotfiles` for consistency. A new machine with the clone at `~/.dotfiles` must be clean under `--check` with no trace of the old name. Existing machines (sera01 and the others) still use `~/.agent-dotfiles` and must migrate without silently losing rules.

## Goals

- `~/.dotfiles` is the only anchor: code, layers (`agents/claude/CLAUDE.md`, `agents/claude/dev.md`), hook command in `agents/claude/settings.fragment.json`, `--enable-dev` imports, README, active handoffs, tests, `agents/goose/NOTES.md`, `install.sh` header comment.
- Backup directory becomes `~/.dotfiles-backups`; the test knob `AGENT_DOTFILES_TS` becomes `DOTFILES_TS`.
- The installer never creates or expects `~/.agent-dotfiles`.
- If `~/.agent-dotfiles` exists (directory or link), the installer reports it as `drift` (`legacy anchor ~/.agent-dotfiles: migrate to ~/.dotfiles`), in `--check` and in a normal run. Report-only: never moved, deleted or relinked.
- `--enable-dev <dir>` rewrites legacy imports `@~/.agent-dotfiles/` to `@~/.dotfiles/` in `<dir>/CLAUDE.local.md`, idempotent, without creating duplicate lines.
- README documents the migration of an existing machine: (1) `mv ~/.agent-dotfiles ~/.dotfiles`, (2) `~/.dotfiles/install.sh`, (3) `--enable-dev` in each dev project. Steps run back to back: between 1 and 3 the imports of projects not yet rewritten do not load.

## Non-goals

- No automatic move of the clone (moving a git directory from a script running inside it is fragile; the manual step is one line).
- No scan of the filesystem for projects with legacy imports; the per-server project list lives in `docs/HANDOFF-2026-11-25-other-servers.md`.
- Historical specs, plans and handoffs keep the old name (they record the past). Old backups in `~/.agent-dotfiles-backups` are left alone.

## Anti-goals

- A machine where rules stop loading without any signal.
- `--check` on a fresh `~/.dotfiles` machine reporting anything about the old name.

## Approaches

- **A — new anchor plus a permanent compatibility link `~/.agent-dotfiles`.** Rejected by the user: `--check` keeps requiring the old name, also on new machines.
- **B — hard switch, manual `sed` on project imports.** Rejected: a forgotten project loses its rules silently.
- **A' — new anchor only; old name reported as drift; `--enable-dev` rewrites legacy imports.** Chosen by the user (2026-12-11).

## Notes for the builder

- A transitional state also works: on an unmigrated machine, running the new `install.sh` from `~/.agent-dotfiles` creates `~/.dotfiles` as a symlink to the clone (existing `link_to` behaviour) and reports the legacy drift. Rules keep loading through both paths until the user moves the directory.
- The `~/.zshrc` link points to the clone's real path; after the `mv` it dangles until `install.sh` relinks it (existing drift handling).
- Builder's call: where the legacy check lives (agents component, next to the anchor link, is the natural place) and the exact log wording, within the existing `ok/missing/drift/skipped` vocabulary.
