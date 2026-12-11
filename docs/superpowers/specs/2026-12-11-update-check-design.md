# Update check at shell start — design

Date: 2026-12-11. Status: draft for approval; approach 1 chosen by the user.

## Intent

The user wants the machine to keep itself current without having to remember to run anything. Like
oh-my-zsh: when an interactive shell opens, a check finds available updates for the dotfiles repo
and for every tool in the `install.sh` inventory, proposes them, and applies them when the user says
yes. The dotfiles repo is checked and updated first, because a pull can change the inventory itself.

Today `install.sh` installs a component only when it is `missing` (or in non-report-only `drift`); a
component that is `ok` is never updated, and `_status` functions only test that a binary exists.

## Goals

- Find available updates for: the `~/.dotfiles` repo, the script-installed tools in `ENV_TOOLS`
  (except `claude`), oh-my-zsh and the zsh plugins.
- Count upgradable apt packages and report them only (user decision: never upgrade apt, never ask
  for sudo from the shell start).
- At most one check per day per machine, run in the background so the shell opens without delay.
- At the next interactive shell, show what was found (component, installed → latest) and ask one
  `[Y/n]` question; on yes, apply.
- The same logic is usable without the shell hook: `install.sh --check-updates` (read-only, writes
  the cache) and `install.sh --upgrade` (applies). `install.sh --check` also reports `outdated`
  items.

## Non-goals

- No apt upgrade, no gh/Docker repository changes, no `sudo` prompt from the shell hook.
- No Claude Code update: it updates itself.
- No change to the neovim pin policy: a newer neovim is reported as a notice ("pinned 0.12.7, 0.12.8
  available"), never installed; bumping `NVIM_VERSION` stays a repo change.
- No cross-machine orchestration: each machine checks itself.
- No per-component selection in the shell prompt (one yes/no for everything). `install.sh --upgrade`
  may accept names later; not in scope.

## Anti-goals (failure even if it works)

- The shell start becomes slower, or prints anything when there is nothing to update.
- The check runs in non-interactive shells (Claude Code's Bash tool, scripts, `zsh -c`), or asks the
  same question in three terminals opened together.
- A failed network call, rate limit, or offline machine produces an error at every shell start.
- An update leaves a tool half-installed or the dotfiles repo in a merge/conflict state.
- Two update prompts at shell start (ours and oh-my-zsh's own).
- Secrets on argv or in the cache (same rules as today: `GITHUB_TOKEN` only through header files).

## Constraints

- Bash for `install.sh` and `lib/`; the hook in `.zshrc` is zsh. Rules of the bash language layer
  apply: library files are source-only; external commands substitutable through environment
  variables so tests use shims; no hard-coded absolute paths.
- Tests stay hermetic (PATH shims, no network), in the existing `tests/` bats-style suite.
- GitHub API calls go through `lib/github_release.sh` (`GITHUB_TOKEN` used when set).
- Must work on x86_64 and arm64 (nvidia01), Ubuntu and Mint, WSL.

## Approaches considered

1. **Version check inside `install.sh` plus a thin shell hook** — *chosen.* Each tool gets an
   `_outdated` function; `install.sh` gains `--check-updates` and `--upgrade`; `.zshrc` holds only
   throttling, background start, and the prompt. One inventory (`ENV_TOOLS`), testable with the
   existing shims, and the prompt can say exactly what changes. Cost: one version function per tool,
   since each exposes its version differently.
2. **Reminder without version comparison** (oh-my-zsh `reminder` mode): every N days ask "update
   everything?" and run each tool's own updater. Simpler, but it does not see updates and asks even
   when nothing is new — not what the user described.
3. **topgrade**: rejected, GPL-3.0 (Rule 14); also unaware of this inventory and of the neovim pin.

## Design

### Component contract

Each updatable component gains an optional function `<id>_outdated`. It prints nothing when the
component is current, or one line `<installed> <latest>` when a newer version exists. It returns
non-zero when it cannot tell (network error, unparsable version); the caller then reports
`unknown: <id>` and moves on. Like `_status`, it runs inside `$(...)` and must only print.
Components without `_outdated` are not part of the update check, with one exception: tools whose
latest version cannot be found from a reliable source (expected: herdr, herdr-core, opencode; the
builder first looks for a GitHub release or a native version command) define `<id>_always_upgrade`.
They never trigger the prompt on their own, but every `--upgrade` that runs re-runs their installer
(user decision, option B). A component whose `_status` is not
`ok` (missing, drift) is skipped by the update check: installing it is the normal install run's job.
`unknown: <id>` lines appear in `--check-updates` and `--upgrade` output only, never in the shell
prompt (so an unreachable source never shows up at shell start). Upgrading a component means calling
its existing `_apply` (all current `_apply` functions install the latest version), unless a
component defines `<id>_upgrade` for a native updater.

Expected sources (the builder verifies each one against the real tool and documents it in the tool
file header, as the existing files do):

| Component | Installed version | Latest version | Upgrade |
|---|---|---|---|
| dotfiles repo | `git rev-parse HEAD` | `git fetch origin main`, commits behind | `git pull --ff-only`, then re-run (see below) |
| lazygit, lazydocker, procs | `<tool> --version` | `gh_latest_tag` | `_apply` |
| uv, bun, opencode, herdr, herdr-core | `<tool> --version` | GitHub release tag, or the vendor's version endpoint | `_apply` or native updater |
| serena (serena-agent) | `uv tool list` | PyPI JSON (prereleases allowed, as the installer) | `uv tool upgrade serena-agent` |
| nvm | `nvm --version` | `gh_latest_tag nvm-sh/nvm` | `_apply` |
| Node LTS | `nvm version "lts/*"` | `nvm version-remote --lts` | `nvm install --lts` |
| neovim | `nvim --version` | `gh_latest_tag neovim/neovim` | none: notice only (pinned) |
| oh-my-zsh, zsh plugins | `git rev-parse HEAD` in each clone | `git fetch`, commits behind | `git pull --ff-only` |
| apt packages | — | `apt list --upgradable` count (no `apt update`, no sudo) | none: notice only |

Node LTS and nvm may be one component or two; builder's call.

### `install.sh` modes

- `--check-updates`: read-only. Runs every `_outdated`, writes the result to the cache (below),
  prints a human summary. Never applies.
- `--upgrade`: re-runs every `_outdated` live (it does not trust the cache, which can be a day old
  and predate a dotfiles pull; the list applied may therefore differ slightly from the one shown in
  the prompt). Step 1, dotfiles repo: if behind and the fast-forward succeeds, `exec` the updated
  `install.sh` (normal install run, then `--upgrade` again) so the rest runs with the new code and
  the new inventory; the exec sets a guard variable so the re-run skips step 1 and cannot loop.
  Step 2: for each outdated component, upgrade; one failure sets `FAILED=1` and
  does not stop the others (same rule as `env_step`). Ends with the apt notice. Clears the cache.
- `--check`: also prints `outdated: <id> (<installed> → <latest>)` for components with updates.
  `outdated` does not change the `--check` exit code (aligned stays 0); builder confirms this does
  not break existing callers.

Dotfiles repo safety: the check and the pull only act when the clone is on `main` with a clean
worktree; otherwise the repo is reported (`skipped: dotfiles (not on main)` / `(local changes)`) and
never touched. `--ff-only` only; a diverged clone is reported, never merged.

The normal install run after a pull may need sudo when the pull added an apt package or repository.
That is accepted: the user said yes to the update, and it happens only when the repo asks for it.

### Cache and throttling

- Directory: `${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/`.
- `last-check`: timestamp of the last finished check (success or failure).
- `updates`: the result of the last check, one line per item (`<id> <installed> <latest>` and notice
  lines); empty or absent when nothing is pending. Contains no secrets.
- Interval: 1 day, overridable by an environment variable (e.g. `DOTFILES_UPDATE_DAYS`).
- A failed check still writes `last-check`, so an offline machine retries the next day, not at every
  shell.
- Concurrency: one check at a time per machine (lock with `flock` or an atomic `mkdir`); the prompt
  is shown in one shell only (the first to take the lock on `updates`).

### Shell hook (`.zshrc`)

Runs only when the shell is interactive and stdin/stdout are TTYs. Opt-out with an environment
variable (e.g. `DOTFILES_UPDATE=off`). Order at shell start:

1. If `updates` has pending items: print them, ask `Update now? [Y/n]` with a 30-second timeout
   (unwatched herdr/tmux panes must not hang). A timeout counts as "no" for this shell but keeps
   `updates`, so the next interactive shell asks again.
   - Yes: run `~/.dotfiles/install.sh --upgrade` in the foreground.
   - No: clear `updates`; the next check (next interval) proposes again.
   - Notice-only lines (apt count, neovim pin) are printed with the list but never asked about on
     their own; when they are the only content, they are printed once and cleared.
2. Else, if `last-check` is older than the interval: start `install.sh --check-updates` in the
   background, detached from the shell (no job message, output discarded), and print nothing.

oh-my-zsh's own updater is turned off in the repo `.zshrc` (`zstyle ':omz:update' mode disabled`),
since oh-my-zsh is now part of our check.

The hook code lives in a separate file sourced by `.zshrc` (builder picks the name, e.g.
`shell/zsh/update-check.zsh`), so `.zshrc` gets one line and the logic can be tested. It is sourced near the end of `.zshrc`, after
oh-my-zsh, plugin init and `load_exports` (the check needs `GITHUB_TOKEN`), and immediately BEFORE the
SDKMAN block: the two SDKMAN lines (`export SDKMAN_DIR=…` and the `sdkman-init.sh` source) must stay
the last lines of the file, as SDKMAN's documentation requires (user requirement; a test asserts it). the `zstyle ':omz:update' mode
disabled` line goes before `source $ZSH/oh-my-zsh.sh`.

### Output example

```
[dotfiles] updates available:
  dotfiles     3 commits
  lazygit      0.44.1 → 0.45.0
  opencode     1.2.3 → 1.2.5
  note: 12 apt packages upgradable (sudo apt upgrade)
  note: neovim 0.12.8 available, pinned 0.12.7
Update now? [Y/n]
```

## Left to the builder

- Exact version source and parsing for each tool (verify against the real binaries; record in each
  tool file header).
- Whether Node LTS is a separate component from nvm.
- Lock mechanism, hook file name, environment variable names.
- Native updater vs `_apply` per tool, where both exist.
- Test layout, following `tests/test_env_tools.sh` and the existing shim helpers.
- README: short pointer to the user manual (below); keep the README an overview.

## User manual (user request, added at approval)

The project gains a user manual, `docs/user-manual.md` (Markdown, user's choice), referenced from the
README. It holds the detailed user documentation: every `install.sh` mode and flag (including the new
`--check-updates` and `--upgrade`), the shell update check (what it does, when, the prompt, timeout,
opt-out, cache location), the `--check` statuses, and a detailed list of every software component the
installer manages: name, what it is for, where it is installed, how it is installed, how its version
is checked, and how it is upgraded (or why it is notice-only / always-upgrade). Detail that today
lives only in the README moves to the manual; the README keeps an overview and the link.
