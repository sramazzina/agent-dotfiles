# HANDOFF — 2026-11-25 — project migration (#14) and dotfiles merge progress (last update 2026-12-11; supersedes HANDOFF-2026-11-25-resume.md)

Conversation language with the user: Italian. Artifacts: English. Dev clone: `/home/sramazzina/work/sramazzina/agent-dotfiles` (the older handoff named a wrong path under `work/serasoft/`). Installed clone: `~/.dotfiles` since PR #53 (sera01 migrated 2026-12-11; other known servers still at `~/.agent-dotfiles`; may lag the dev clone by docs-only commits — pull when convenient). All projects live under `/home/sramazzina/work/serasoft/`.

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

### Dotfiles merge — Tasks 1–10 DONE, merged (PR #46, squash `7f42f55`, 2026-12-09)

- Spec `docs/superpowers/specs/2026-12-03-dotfiles-merge-design.md`, plan `docs/superpowers/plans/2026-12-03-dotfiles-merge.md` (both amended during execution, see below). Issues #36–#45 (one per Task 1–10, created after the fact, closed by the PR).
- Delivered: `install.sh` = `env` (gate, apt + universe, bat/fd links, gh + Docker repos, tools, oh-my-zsh, `.zshrc` link, login shell) then `agents`; `--only agents|env`; read-only `--check` (`ok/missing/drift/skipped`, exit 0 aligned / 1 not / 2 gate). Code in `lib/{common,agents,env,github_release}.sh`, `tools/*.sh`, `packages/apt.txt`, `shell/zsh/`. README rewritten. 215 hermetic tests (PATH shims; opt-in stateful shims prove bare run 1 → quiet run 2 → `--check` aligned). shellcheck: no warnings beyond the 21 already on `main`.
- Decisions taken during execution (now in spec/README): uv + bun added (script tools; bun run with `SHELL=/bin/sh` so it never edits `~/.zshrc`), `unzip` in apt list; serena-agent installed by env (`uv tool install --python 3.13 --prerelease allow serena-agent`, unpinned); nvm resolves its latest release at install time; **neovim pinned to 0.12.7** (`NVIM_VERSION` in `tools/neovim.sh`, user decision 2026-12-04; status ok/drift/missing, applied only when not ok); login shell not zsh and universe disabled report `drift`; env puts `~/.local/bin`, `~/.opencode/bin`, `~/.bun/bin` and nvm's Node bin on PATH for the run; `GITHUB_TOKEN` never on argv (incl. `tools/install-nvim.sh`, wget via 0600 `WGETRC` temp file) and unset in tests.
- Known minors left: `install-nvim.sh` curl `--retry` may resend without auth; wget temp config left on SIGINT; apt `nodejs` + nvm is report-only drift (installer never removes it).
- First real-machine run: sera01, 2026-12-09/10 (see Task 11 below). Mint PC and DGX Spark (arm64) still open.
- Branch `feat/dotfiles-merge` deleted locally and on the remote (2026-12-09, on the user's explicit request).

### Task 11 — align `sera01` (2026-12-09/10, DONE: `--check` aligned, 29 ok)

Done:
- Installed clone pulled; first `--check`: 22 ok, 6 missing, 1 drift.
- User rotated the GitHub PAT and the OpenRouter key and moved them to `~/.config/exports/secrets` (agent set mode `600`; it was `664`). How they leaked on 2026-12-03, from the transcripts: a `diff mydotfiles/.zshrc ~/.zshrc` in the main session printed the export lines; a subagent printed the test `calls.log` that held the real token on a `curl` argv (fixed in PR #46).
- `install.sh` run by the user (sudo needed for apt). `tool_nvm` and `tool_procs` failed with HTTP 401: the shell still exported the old, revoked `GITHUB_TOKEN`. Rerun of `--only env` with the new token: exit 0. Old shells (and Claude sessions started before) keep the stale token until restarted.
- `~/.zshrc` is now the repo link. Its backup (old secrets in clear) was deleted on the user's request.
- Found on the real run: `tool_nvm_status` always `missing` with real nvm 0.41 → #47, PR #48 merged (`4dccf62`, 216 tests).
- PR #48 went out with the "Generated with Claude Code" footer (agent followed the harness reminder over the Commit hygiene rule; footer removed). Fix at the source: #49, PR #50 merged (`4f331f2`, 217 tests) enforces `attribution: {commit: "", pr: "", sessionUrl: false}`; applied on sera01, and the harness reminder now says no attribution. Memory note `no-attribution-footer` added.
- `gh`: the old revoked PAT stored in `~/.config/gh/hosts.yml` made `gh auth status` exit 1 (installer logged `skipped: gh-auth`). User ran `env -u GITHUB_TOKEN -u GH_TOKEN gh auth logout -h github.com -u sramazzina` (gh refuses logout while `GITHUB_TOKEN` is set), then `gh config set git_protocol ssh -h github.com` (the logout reset it to https). `gh auth status` now exit 0 via `GITHUB_TOKEN`.
- New login shell checked by the user: zsh, theme, `GITHUB_TOKEN` set, node = nvm default 22, `gh` ok.
- apt `nodejs`/`npm` removed by the user (only those two were manual; 149 auto deps; nothing in systemd/cron used `/usr/bin/node`). `npm` left in `config-files` state (harmless; `sudo apt purge npm` to clear).
- All installer backups in `~/.agent-dotfiles-backups/` deleted on the user's request.
- Old-secret cleanup (all values were the rotated ones; same-length in-place masks `ghp_REDACTEDXXX…`, files stay valid): Claude transcripts of 2026-12-03 (main session + Task 7 subagent, 14 tokens), `~/.claude/agent-dashboard/dashboard.db` (50, `integrity_check` ok), `~/.local/share/opencode/opencode.db` (2, after stopping the herdr-started `opencode serve --service` + `opencode-pty daemon`, running since 2026-11-20 with the old env). Orphan `~/.config/zsh/exports/keys` (old OpenRouter key, loaded by nothing) deleted with its folder. Rescan of `~/.claude ~/.config ~/.cache ~/.local/share`: only `~/.config/exports/secrets` holds tokens. Not scanned: system dirs, other machines.

Still open as live checks for the user: Mint PC and DGX Spark (arm64) runs.

### Task 12 — rename to `dotfiles` (2026-12-10)

- Step 1: no change needed. README already used the `dotfiles` URL (rewritten in Task 10); `README.md:13` links the historical spec filename; `docs/verification.md` names a historical fixture; the `install.sh:2` header comment keeps "agent-dotfiles" (user decision: not worth a branch + PR). Anchor `~/.agent-dotfiles` and `~/.agent-dotfiles-backups` keep their names by design.
- Step 2: GitHub repo renamed `sramazzina/agent-dotfiles` → `sramazzina/dotfiles` (old URL redirects).
- Step 3: `origin` = `git@github.com:sramazzina/dotfiles.git` in the dev clone and in `~/.agent-dotfiles`; `git fetch` ok in both.
- Step 5: `sramazzina/mydotfiles` archived.
- Step 6 (last action of the session): dev clone moves to `/home/sramazzina/work/sramazzina/dotfiles`; Claude project folder `~/.claude/projects/-home-sramazzina-work-sramazzina-agent-dotfiles` → `-home-sramazzina-work-sramazzina-dotfiles`; Serena: `.serena/project.yml` has `project_name: "agent-dotfiles"` (untracked, rename to `dotfiles`) and `~/.serena/serena_config.yml` lists the old path under `projects` (update it). Start the next session from the new directory and verify these.
- Step 6 verified on 2026-12-10 (new session): directory, `origin`, Claude project folder, `.serena/project.yml` and `serena_config.yml` all correct. Cleanup on the user's request: `mydotfiles` entry removed from `~/.serena/serena_config.yml` (no other entry points to a missing dir); local clone `~/work/sramazzina/mydotfiles` deleted (no unpushed commits or stashes; untracked `nvim/install-nvim.sh` was the Italian predecessor of `tools/install-nvim.sh`); stale Claude project folders `-home-sramazzina-work-serasoft-agent-dotfiles`, `-home-sramazzina-work-sramazzina-mydotfiles`, `-home-sramazzina-work-sramazzina-mydotfiles-hop-dev-git-info` deleted. Also deleted on the user's request (2026-12-11): `-home-sramazzina-work-customers-rfid-gate` and `-home-sramazzina-work-serasoft-faketory` (only `memory/`, project dirs missing on sera01).

Still open: other machines update `origin` (README "Other machines" section); live runs on the Mint PC and the DGX Spark (arm64).

- **Security:** secrets now live in `~/.config/exports/secrets` (mode `600`); the old values were rotated on 2026-12-09. Never print that file, `~/.zshrc`, or env values; compare tokens by hash only.
- Dev profile enabled for this repo on 2026-12-03 (`install.sh --enable-dev . --lang bash`; `CLAUDE.local.md` is git-excluded). Dev-profile reminders learned the hard way: create one issue per plan Task before execution; run `shellcheck` on changed Bash; include the Rule 15 Serena line in implementer prompts; at the end open the PR directly (no merge/PR menu), the user merges.
- Pending outside this project: cardine live check of the `autoMode.allow` rule on the next PR, and of the new Rule 19 on the next merge (user reports).

Optional: move root `HANDOFF-2026-11-23-bootstrap.md` into `docs/`.

## Session 2026-12-11 (anchor rename, PR #53 merged)

- Anchor renamed `~/.agent-dotfiles` → `~/.dotfiles` (spec `docs/superpowers/specs/2026-12-11-anchor-rename-design.md`, plan `docs/superpowers/plans/2026-12-11-anchor-rename.md`, issues #51 #52, squash `c428abd`). Backups go to `~/.dotfiles-backups`. A leftover `~/.agent-dotfiles` is reported as `drift: legacy anchor …`, never touched. `--enable-dev` rewrites legacy `@~/.agent-dotfiles/` imports. README "Migrate an existing machine to `~/.dotfiles`" has the tested order (pull; old-path install; `--enable-dev` per project; `rm` link + `mv`; install). `docs/HANDOFF-2026-11-25-other-servers.md` step 1 points to it.
- The user already uses `~/.dotfiles` on one fresh machine (not one of the known servers).
- sera01 migrated on 2026-12-11 with the README procedure, no sudo needed: legacy imports rewritten in 10 projects (found by scanning `~/work` for `CLAUDE.local.md`; includes `debezium-lab`, not in the table above, and this repo); `--check` aligned, 29 ok, no legacy line. Dangling old links (`.zshrc`, theme, `CLAUDE.md`, `dev.md`, skill) were backed up to `~/.dotfiles-backups/20261211-133213/`. Stale entries for the old paths remain in `~/.claude.json` (`githubRepoPaths`, two `projects` keys): Claude Code internal state, harmless, left alone. Restart Claude sessions and shells started before the migration.
- Parked minors from the reviews (follow-up issue only if the user wants): rewritten `CLAUDE.local.md` gets mode 0600 (mktemp); a symlinked `CLAUDE.local.md` is replaced by a file; `--enable-dev --dry-run --lang` preview logs `appended` where the real run logs `unchanged`; `scan_stale` does not see skill links still pointing into the old path; test polish (no-backup assert in legacy real-dir test, `CHECK_OUT` not local, CRLF dedupe, write-failure path); README cosmetics (hook-gap wording, `~` vs `$HOME` in the prefix table, list starting at 0); `~/.dotfiles` is a common name, an unrelated one gets backed up (documented in README).
- Pre-existing on `main`: `test_second_run_quiet` fails on sera01 (`unexpected 'missing: '` in run 1, prerequisite not on PATH); not investigated.
- **Next feature (brainstorm started, user request):** `install.sh` upgrade of installed components when newer versions exist. Survey: no upgrade path exists today; `env_step` applies only on `missing` (or non-report-only `drift`), so `ok` components are never updated. Per component: apt packages and gh/Docker repos (apt, no version check); claude, herdr, herdr-core, opencode, uv, bun (curl installers, status = binary exists); serena (`uv tool install`); nvm (latest tag at install, `nvm install --lts`); neovim pinned `NVIM_VERSION=0.12.7` (only pin, drift reinstalls); lazygit, lazydocker, procs (latest GitHub release via `lib/github_release.sh`); oh-my-zsh and zsh plugins (curl / `git clone --depth 1`, no pull). Flags in `install.sh:21-47`: `--dry-run`, `--check`, `--only`, `--enable-dev`, `--lang`. Brainstorming still to do: what "upgrade" should cover and how.

## Session 2026-12-11 (afternoon: first Mint and WSL runs, PR #56 merged)

- First real `install.sh` runs on a Linux Mint 22 machine and on a fresh WSL Ubuntu machine. Diagnosis via throwaway scripts run by the user (outside the repo).
- **#54** (false `drift: apt_universe` on Mint): `apt-cache policy | grep -q` under `pipefail` → SIGPIPE 141 with large output (8.6 KB on Mint, 3 KB on sera01, so never seen there). Fixed by capturing the output first.
- **#55** (`tool_nvm` fails on fresh machines): the repo `.zshrc` exports `XDG_CONFIG_HOME` and `NVM_DIR=$HOME/.nvm`; the nvm installer refuses a non-default `NVM_DIR` that does not exist. Fixed: `mkdir -p ~/.nvm` and `NVM_DIR="$HOME/.nvm"` passed explicitly to the installer.
- PR #56 merged (`1a8e3c1`), 227 tests (known `test_second_run_quiet` failure unchanged). Branch deleted. sera01 `~/.dotfiles` pulled.
- Mint machine: aligned except report-only `drift: tool_nvm (apt nodejs also installed)` (user's choice whether to remove apt `nodejs`/`npm`); universe drift disappears after `git pull`. context7 registered: `--check` never registers MCP servers, only the real run does (and needs `CONTEXT7_API_KEY` exported). Claude Code not yet logged in there (`skipped: claude-auth`), expected.
- Reported only, not fixed: `lib/agents.sh:224` has the same `producer | grep -q` pattern under pipefail on rc files (theoretical, files far below 64 KiB).
- Next: the user runs `install.sh` on `nvidia01` (DGX Spark, arm64, first arm64 real run). The upgrade-feature brainstorm (previous section) is still pending.
- Later the same day: WSL and `nvidia01` (DGX Spark, arm64 — first real arm64 run) aligned after `git pull` + `install.sh`. All known machines are now aligned (sera01, Mint PC, WSL, nvidia01). On `nvidia01` context7 looked missing only because `--check` was run instead of the real run; possible small UX follow-up (user to decide): make the check-mode message say `missing: mcp context7 (not registered: run install.sh)`.
- **Next session: start the upgrade-feature brainstorm** (`superpowers:brainstorming`, survey in the "Session 2026-12-11 (anchor rename …)" section above).

## Session 2026-12-11 (evening: update check, PR #64 merged)

- **Update check at shell start** (spec `docs/superpowers/specs/2026-12-11-update-check-design.md`, plan `docs/superpowers/plans/2026-12-11-update-check.md`, issues #57–#61, squash `062bbcf`): `install.sh --check-updates` / `--upgrade`; `--check` prints `outdated:`; dotfiles repo first (main, clean, ff-only, one re-exec); version checks for every `ENV_TOOLS` tool except claude, Node LTS (update-only), oh-my-zsh, zsh plugins; neovim pin and apt are notices only. `shell/zsh/update-check.zsh` sourced right before the SDKMAN lines (they must stay last — user requirement, tested): once a day background check (`setsid`, ssh `BatchMode`), next shell asks `Update now? [Y/n]` (30 s timeout). oh-my-zsh's own updater disabled. User manual `docs/user-manual.md` (README is now an overview). 280 tests pass (known `test_second_run_quiet` failure unchanged).
- sera01: `~/.dotfiles` pulled to `062bbcf`; the hook is live in new interactive shells. Other machines get it with `git pull` (no `install.sh` run needed for the hook; run it for the rest as usual).
- glow on sera01 was a snap (cannot write `~/.config/glow`): removed by the user; reinstall comes with #62.
- Subagent hygiene: background polling loops like `until pgrep -f "tests/run.sh"` match themselves and never end (left agents "waiting on 1 shell"). Tell implementers to run the suite in the foreground.
- The local `main` held the unpushed handoff commit `4738aca`; its content went in with the #64 squash (verified), local `main` reset to `origin/main`.

**Next (user: urgent):** #62 — glow (GitHub release, snap = drift), tree-sitter-cli (npm global on nvm Node), neovim starter config from kickstart.nvim `init.lua` (latest, no pin; only when `~/.config/nvim` does not exist; add missing kickstart prerequisites to `packages/apt.txt`). Then #63 follow-ups (non-blocking). Stale remote branch `origin/feat/bash-language-layer` noticed, not touched.

## Session 2026-12-11 (late: #62 planned, execution not started)

- Branch `feat/inventory-additions` (local only, not pushed) holds the approved short design `docs/superpowers/specs/2026-12-11-inventory-additions-design.md` (`24649f3`) and the plan `docs/superpowers/plans/2026-12-11-inventory-additions.md` (`48b5ab7`). Task issues: #65 glow, #66 tree-sitter-cli, #67 nvim starter config + apt prerequisites (all part of #62).
- Finding: kickstart.nvim `master` now uses the built-in `vim.pack` (Neovim >= 0.12, our pin 0.12.7 is fine), not lazy.nvim; nvim-treesitter `main` needs tree-sitter CLI + a C compiler. Missing apt prerequisites: make, gcc, xclip.
- **Next:** the user approved the plan direction and asked to start execution right after clearing context: `git switch feat/inventory-additions`, then `superpowers:subagent-driven-development` on the plan (Sonnet implementers and per-task reviewers, final review on Opus, suite in the foreground, never `pgrep -f` polling loops), then open the PR (Closes #65 #66 #67 #62). The user wants this fast.

## Session 2026-12-11 (night: #62 done, PR #68 merged)

- #62 delivered via subagent-driven execution (Sonnet implementers and task reviewers, final review on Opus): PR #68 merged (squash `445d896`), closes #62 #65 #66 #67. Branch `feat/inventory-additions` deleted locally and on the remote.
- `tools/glow.sh` (GitHub release v3.1.0 assets `glow_<ver>_Linux_{x86_64,arm64}.tar.gz` + `checksums.txt`; snap-only glow = report-only drift, `GLOW_SNAP_DIR`); `tools/tree-sitter.sh` (`npm install -g` with the nvm default Node's npm by absolute path; registry.npmjs.org update check); env step `nvim_config` (kickstart.nvim `master` `init.lua` seeded only when `${XDG_CONFIG_HOME:-$HOME/.config}/nvim` does not exist; temp file then move); `make`, `gcc`, `xclip` in `packages/apt.txt`. 294 tests pass, 0 fail: `test_second_run_quiet` passes again (stateful nvm fixture now creates `node`/`npx` stubs).
- Unverified: the `tree-sitter --version` format (`tree-sitter <semver> (<sha>)`) was taken from upstream `crates/cli/build.rs`, because tree-sitter was not installed on sera01; the glow `--version` format was not checked on a real binary either. A mismatch shows as `unknown` in the update check. Confirm on the first real run.
- Parked minors (accepted by the final review): `*/snap/*` also matches `~/snap` paths; glow test duplicates the clean-PATH setup; tree-sitter sudo assertion is substring-only; `NPM_CONFIG_PREFIX`/`.npmrc` prefix edge; seeded `init.lua` has mode 0600 (mktemp); temp `.nvim-init.*` left on SIGINT; empty `~/.config` left after a failed download; no `--dry-run` test for `nvim_config`.
- Subagent hygiene: one implementer claimed a report file it never wrote; the controller re-ran the suite. Keep "write the report with the Write tool" explicit in dispatches.
- sera01: `~/.dotfiles` pulled to `445d896`. **Next for the user:** run `~/.dotfiles/install.sh` (sudo for the new apt packages), then `--check`, and report `tree-sitter --version`. Other machines: `git pull` + `install.sh`.
- Still open: #63 follow-ups (non-blocking); stale remote branch `origin/feat/bash-language-layer`.
