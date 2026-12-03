# HANDOFF — 2026-11-25 — project migration (#14) progress (supersedes HANDOFF-2026-11-25-resume.md)

Conversation language with the user: Italian. Artifacts: English. Dev clone: `/home/sramazzina/work/sramazzina/agent-dotfiles` (the older handoff named a wrong path under `work/serasoft/`). Installed clone: `~/.agent-dotfiles` (on `main`; may lag the dev clone by docs-only commits — `git -C ~/.agent-dotfiles pull` when convenient). All projects live under `/home/sramazzina/work/serasoft/`.

## Migration procedure (#14), as refined today

Per project, one at a time, the user names it:

1. Inspect: branch, unpushed commits, tracked `.claude/` files, secrets in tracked files or `.claude/settings.local.json` (report location/kind only, never values).
2. Ask the user whether the project is a development project. Dev → dry-run `install.sh --enable-dev <dir> [--lang <lang>]` (one `--lang` per language with a file in `languages/`; `java` and `bash` exist; a multi-language project passes several, e.g. `--lang java --lang bash`). Non-dev → no install.
3. Analyse `CLAUDE.md` against the layers (Sonnet subagent for long files) and trim it to non-derivable guidance (criterion recorded on #14): remove versions/trees/standard commands/architecture restating code/layer duplicates/precedence claims/heavy emphasis; keep pointer line (dev projects), purpose, non-standard build needs, deliberate choices with reasons, invariants, conventions, project policies. Source: https://code.claude.com/docs/en/memory and https://code.claude.com/docs/en/best-practices (neither user nor project instructions override each other; target < 200 lines; plain wording over IMPORTANT/MUST).
4. Propose, act on approval. `CLAUDE.md` and handoffs go directly on `main`. Push only when the user asks.

## Projects done

| Project | Type | Install | Notes |
|---|---|---|---|
| cardine | dev, Java | `--lang java` (earlier) | CLAUDE.md already minimal (Rules 17–19 + header) |
| data-loader-v2 | dev, Java | `--lang java` (earlier) | CLAUDE.md 162 → 66, pushed |
| hop-opentelemetry-plugin | dev, Java, development paused (Hop parent intentionally behind) | `--lang java` (earlier) | CLAUDE.md 137 → 76, pushed |
| hop-sqlserver-bulk-loader | dev, Java | `--lang java` today | CLAUDE.md trimmed, release doc fixed (patch by default, minor when planned, CHANGELOG decides), pushed |
| hop-parquet-plugin-enhanced | dev, Java, development paused | `--lang java` today | CLAUDE.md 95 → 35, tracked memory files removed, project `docs/HANDOFF-2026-11-25-resume.md` lists release inconsistencies; pushed. Local branch `fix/39-propagate-previous-fields` unpushed (user's WIP) |
| hop-process-template-plugins | dev, Java | `--lang java` today | CLAUDE.md 160 → 45 (commit `394f04b` on `main`, pushed after rebase on 6 new remote commits). Untracked `.claude/` removed (held an expired hard-coded GitHub token). Tracked `.serena/memories/*.md` overlap the removed content (left as is); `.serena/project.yml` has an unrelated uncommitted Serena regeneration |
| serasoft-vscan | dev, Bash | `--lang bash` today | CLAUDE.md 90 → 39 (`fdde61d`, `4992191`, pushed). Tracked `.claude/settings.local.json` removed and `.claude/` ignored. Stale `tests/run.sh` description and nonexistent Markdown report fixed. Untracked `targets/hop-*.yaml` and `.serena/` are the user's, left as is |
| coster-hop-plugins (`/home/sramazzina/work/customers/Coster/`) | dev, Java, customer project | `--lang java` 2026-11-26 | CLAUDE.md 87 → 28 (`4e0f980` on `main`). Untracked `.claude/` removed and ignored. JDK 11 fixed (Coster runtime). `Encrypted` passwords in `integration/metadata/rdbms/*.json` are dev passwords (user: not a concern). README/pom/adoc leftovers in SeraSoft/coster-hop-plugins#53, left to the project agent |
| iceberg-platform-lab (`/home/sramazzina/work/sramazzina/`; renamed from `iceberg-platform-poc` on 2026-11-26: directory, GitHub repo, remote URL, `~/.claude/projects` dir, Serena config; Compose stack stopped before the rename) | non-dev (lab platform) | none, by choice | CLAUDE.md 19 → 13 (`727b51a`, pushed): all previous content duplicated the layers; now purpose, git workflow (lab changes via branch + PR, docs direct to `main`, confirmed by the user) and the `NOTES.md` `Dnn`/`Fnn` convention |
| clickup-to-odoo | non-dev (Hop flow files) | none, by choice | CLAUDE.md trimmed; project keeps a temporary override: no issues, no branches, no PRs, commit on `main`. 29 local commits NOT pushed (user pushes). Odoo-write hook item recorded in its `docs/HANDOFF-2026-10-31.md` |
| openmetadata-demo | non-dev (demo environment) | none, by choice | CLAUDE.md 66 → 12 with an explicit git workflow (environment changes via branch + PR; docs/runbooks/slides/handoff direct to `main` — inferred from history, user to confirm); pushed |

## Session 2026-12-02 (layer changes, done on this machine)

- **Final review on Opus** (`d2080d7`): `agents/claude/CLAUDE.md` now runs the final whole-branch review (e.g. the SDD final review) on an Opus reviewer subagent (`model: "opus"`) unless the user says otherwise for that review; no escalation question. Per-task reviews and scoped re-reviews stay on Sonnet. The memory note that held this as a standing approval was deleted.
- **Idle compaction off** (`47ef3df`): `settings.fragment.json` enforces `"idleCompaction": false` (Claude Code ≥ 2.1.290; turns off only idle compaction, normal auto-compaction stays on — do not use `autoCompactEnabled: false` or `DISABLE_AUTO_COMPACT`, they turn off both). Test added in `tests/test_install_settings.sh` (107 pass). `install.sh` run on this machine: `changed: settings.idleCompaction`. Other servers get it with `git pull` + `install.sh`; `HANDOFF-2026-11-25-other-servers.md` step 3 now also checks that no project settings file sets `idleCompaction` or `autoCompactEnabled` (none does under `~/work` on this machine).
- **Cleanup**: removed the stale Claude project folder `~/.claude/projects/-home-sramazzina-work-serasoft-claude-config` (7 old session transcripts and memory), the leftover directory `~/work/serasoft/claude-config` (only a `.claude/settings.local.json`), and an empty untracked `CLAUDE.md` in this repo. `~/.agent-dotfiles` is in sync with `main`.
- Dev profile for this repo: enabled on 2026-12-03.

## Open items (the user picks; do not start on your own)

1. **#14 migration** — continue with the next project the user names.
2. **#29** — company-wide changelog/versioning/release strategy for company projects (cardine, data-loader-v2). Hop plugins are out of scope (they follow upstream). Comment on #29 proposes "the CHANGELOG content decides the bump".
3. **#30** — reduce emphasis (MANDATORY/NEVER/ALWAYS) in layers and project CLAUDE.md files; move never-bend rules to hooks/permissions.
4. **Unification list** → issue + PR into `profiles/dev.md`: merge guard (superseded on 2026-12-03: cardine Rule 19 now accepts an explicit merge statement or `gh pr view` state `MERGED`, asks only when ambiguous — use that version, not the literal-`merged` one); `git pull` of `main` at task start. Then trim cardine Rule 19.
5. **Permissions phase 2**: prune per-project `.claude/settings.local.json` (data-loader-v2 holds a hard-coded API key in a curl entry — security-relevant; hop-sqlserver-bulk-loader has one-off entries, a broad `Bash(git push *)` allow overlapping the push policy, old `mcp__plugin_serena_serena__*` names, stale `scheduled_tasks.lock`).
6. **Close #14** at the end: comment with server, date, enabled projects, and the non-dev projects left without the dev profile by choice (clickup-to-odoo, openmetadata-demo).
7. **Language files**: add `languages/<lang>.md` only with the first real project in that language (no placeholders). Done for Bash (#31, PR #32, with serasoft-vscan).
8. **Deferred minors** (unchanged from the previous handoff): guard `mvn -pl deploy verify` false ask; `docker -H x push` not caught; README `gh api` bullet lacks `--method`; push-policy and lang-import parked minors (dry run logs `created:` twice for `CLAUDE.local.md`).
9. Interactive live check of `--lang` (verification item 11) still open.
10. Issues opened after this handoff was first written: #33 (delegate worker phases to DeepSeek via opencode, deferred), #34 (local coding model on the DGX Spark, spike), #35 (Windows / Git Bash support in `install.sh`, deferred).

## Session 2026-12-03 (auto mode, voice, dotfiles merge design)

- **`gh pr create` blocked in cardine**: cause verified from cardine transcripts — the auto-mode classifier (`[Destructive or Unwanted Actions]`), not the guard hook, not settings; `permissions.allow` does not override the classifier. Fix `13cd3be`: `autoMode.allow` = `"$defaults"` + a rule for routine gh collaboration (create/edit PRs from a non-default branch, comment on PRs/issues, create/edit issues; merge/close/delete/approve and protected pushes excluded). Installed on this machine. **Live check open**: the user reports on the next cardine PR.
- **cardine Rule 19** (`7ad8a42` in cardine, pushed): merge confirmed by an explicit user statement or `gh pr view` state `MERGED`; the fixed question only when ambiguous; branch deletion only after a confirmed merge.
- **Voice**: `2509fd1` enforced `language: italian` + `voice.enabled`; `215ddc3` stopped enforcing `voice` (Claude Code runs on the office server `sera01`, driven remotely from herdr-app; `/voice` records on the machine running Claude Code → ALSA `snd_func_concat` error there). `language: italian` stays enforced. `voice` key removed by hand from this machine's `~/.claude/settings.json`. The user dictates on the local Linux Mint PC with Handy (installed, works into herdr-app).
- **README** `981f402`: model routing, voice dictation, full enforced-settings list. Tests: 109 pass. All commits pushed; `~/.agent-dotfiles` in sync with `main`.
- Note: the classifier denied a `git push origin main` after "procedi con la correzione" (not an explicit push request) — the push-policy `soft_deny` working as designed.

### Dotfiles merge — design approved, plan written, execution NOT started

- Spec (approved 2026-12-03): `docs/superpowers/specs/2026-12-03-dotfiles-merge-design.md` (`e5d9dbb`).
- Plan: `docs/superpowers/plans/2026-12-03-dotfiles-merge.md` (`7332c4d`), 12 tasks. Tasks 1–10 via `superpowers:subagent-driven-development` (Sonnet implementers + Sonnet per-task reviewers, Opus final whole-branch review), on a feature branch, then PR. Tasks 11 (align `sera01` with the user) and 12 (rename repo to `dotfiles`, archive mydotfiles, move dirs — last action of a session) are interactive, main agent only.
- **Next step:** user said "parti" after reviewing the plan → create the feature branch and start Task 1.
- User decisions recap (all in the spec): this repo is the base; mydotfiles agent files discarded; `env` + `agents` components (`--only`, `--check`); Debian/Ubuntu/Mint/DGX OS on x86_64/aarch64 (DGX Spark is arm64); Windows stays in #35; apt list + gh (GitHub repo) + curl; dstat dropped; Node via nvm LTS; neovim always latest via the user's script (`mydotfiles/nvim/install-nvim.sh`, untracked there; to be copied + translated); Docker only if missing; herdr + hc + opencode + Claude Code; repo rename B (`dotfiles`, anchor `~/.agent-dotfiles` unchanged); README fully rewritten with title `dotfiles`.
- **Security:** this server's live `~/.zshrc` holds a GitHub PAT and an OpenRouter key in clear; they were printed in the 2026-12-03 session transcript. User advised to rotate both and move them to `~/.config/exports/` before Task 11. Never print `~/.zshrc` contents again.
- Dev profile enabled for this repo on 2026-12-03 (`install.sh --enable-dev . --lang bash`; `CLAUDE.local.md` is git-excluded). First session will ask to approve the external import — accept.
- Pending outside this project: cardine live check of the `autoMode.allow` rule on the next PR, and of the new Rule 19 on the next merge (user reports).

Optional: move root `HANDOFF-2026-11-23-bootstrap.md` into `docs/`.
