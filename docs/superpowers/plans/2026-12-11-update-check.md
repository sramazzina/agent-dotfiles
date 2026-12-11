# Update Check at Shell Start Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `install.sh` finds available updates for the dotfiles repo and the inventoried tools, an interactive zsh proposes them once a day and applies them on yes, and a user manual documents everything.

**Architecture:** A new library `lib/updates.sh` holds the update contract (`<id>_outdated`, `<id>_upgrade`, `<id>_always_upgrade`, `<id>_notice`), the cache, and two new `install.sh` modes (`--check-updates`, `--upgrade`). Each component file gains its `_outdated` function next to its `_status`/`_apply`. A zsh file `shell/zsh/update-check.zsh`, sourced by `.zshrc`, does only throttling, the background start, and the prompt.

**Tech Stack:** Bash (install.sh, lib, tools), zsh (hook), git, curl + jq (GitHub API through `lib/github_release.sh`), the repo's own test runner `tests/run.sh` with PATH shims (`tests/lib.sh`, `tests/lib_env.sh`), shellcheck.

**Spec:** `docs/superpowers/specs/2026-12-11-update-check-design.md`

## Global Constraints

- Bash language layer: library files are source-only (no side effects, no shell-option changes); external commands substitutable through environment variables or PATH shims; no hard-coded absolute paths (derive from `REPO_ROOT` or the sourced file's location).
- `GITHUB_TOKEN` never on argv and never in the cache: GitHub calls go through `gh_latest_release_json` / `gh_latest_tag`.
- Tests are hermetic (no network, no real `$HOME`); every new behavior has a test in `tests/test_*.sh` run by `tests/run.sh`. No test may modify `shell/zsh/.zshrc` (the runner fails it).
- `shellcheck` on every changed Bash file: no warnings beyond those already on `main`.
- apt packages: count and notice only; no `apt update`, no `apt upgrade`, no sudo from the update check.
- Claude Code (`tool_claude`) is excluded from the update check (self-updating).
- neovim stays pinned (`NVIM_VERSION` in `tools/neovim.sh`): a newer release is a notice, never installed.
- Dotfiles repo: acts only on branch `main`, clean tracked worktree, `git pull --ff-only`; never merges.
- Check interval default 1 day; prompt timeout 30 seconds; cache dir `${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/`.
- The two SDKMAN lines (`export SDKMAN_DIR=…` and the `sdkman-init.sh` source) stay the last lines of `shell/zsh/.zshrc` (user requirement).
- One task = one commit; commit locally, never push (Rule 16).
- Implementer prompts carry the Rule 15 line (Serena symbolic tools first; context7 for library APIs).

## Deviation from the spec (planner's call)

The spec says `_outdated` prints `<installed> <latest>`. Git components have no version pair (they are "N commits behind"), so `_outdated` prints one free-form human detail instead (`0.44.1 → 0.45.0`, `3 commits`), or `skip <reason>` when the component must not be touched (e.g. dotfiles on a branch). The comparison happens inside each `_outdated` through `version_newer`. Same meaning, one format for every component.

## Review Focus

1. Offline machine or GitHub rate limit during the background check: nothing printed at shell start, `last-check` still written, retry next interval. Tests: Task 1 `test_check_updates_offline_writes_last_check`, Task 4 `test_hook_silent_when_cache_has_no_items`.
2. Non-interactive zsh (`zsh -c`, Claude Code's Bash tool): the hook does nothing and starts no background job. Test: Task 4 `test_hook_noop_when_not_interactive`.
3. Dotfiles clone with local changes, on another branch, or diverged from `origin/main`: never pulled, reported as skipped. Tests: Task 2 `test_dotfiles_skip_*`.
4. A shell killed while the prompt is open: the next shell can still prompt (lock released with the process). Test: Task 4 `test_hook_stale_lock_file_does_not_block`.
5. Version strings with prefixes or suffixes (`uv 0.5.1 (abc 2024-01-01)`, tag `bun-v1.2.5`, tag `v0.45.0`): equal versions are never reported as outdated. Tests: Task 1 `test_version_newer`, Task 3 `test_outdated_equal_versions_silent`.

---

### Task 1: Update framework, `--check-updates` / `--upgrade`, GitHub-release tools, notices

**Files:**
- Create: `lib/updates.sh`
- Modify: `install.sh` (source `lib/updates.sh`; flags; usage), `lib/env.sh` (`env_step` check branch prints `outdated:`), `tools/lazygit.sh`, `tools/lazydocker.sh`, `tools/procs.sh`, `tools/neovim.sh`
- Modify: `tests/lib_env.sh` (new shim `apt` with knob `SHIM_APT_UPGRADABLE`, a count; default 0)
- Test: `tests/test_updates.sh`

**Interfaces:**
- Produces (all in `lib/updates.sh` unless noted):
  - `version_newer <installed> <latest>` → exit 0 iff `<latest>` is a strictly newer version. Normalizes both: takes the first token matching `[0-9]+(\.[0-9]+)*` (so `v0.45.0`, `bun-v1.2.5`, `uv 0.5.1 (…)` all work). Compares with `sort -V`.
  - Component contract (documented in the file header, like `env_step`'s): `<id>_outdated` prints nothing (current), one detail line (update available), or `skip <reason>`; returns non-zero when it cannot tell. Runs inside `$(...)`: print only. Optional `<id>_upgrade` (default: `<id>_apply`). Optional marker `<id>_always_upgrade` (no `_outdated`; re-applied by every `--upgrade`). Optional `<id>_notice` prints one notice line or nothing (never applied).
  - `UPDATE_IDS` array: `dotfiles` (Task 2), then `tool_<name>` for each `ENV_TOOLS` name except `claude`, then `oh_my_zsh`, `zsh_plugins` (Task 2). Ids whose `_outdated`/`_always_upgrade`/`_notice` is not defined are skipped silently, so Tasks 2–3 only add functions. Plus notice id `apt_upgradable`.
  - `updates_collect` → prints cache-format lines: `item <id> <detail>`, `skip <id> <reason>`, `unknown <id>`, `note <text>`. Calls `_outdated` only when `<id>_status` (if defined) prints `ok` as first word.
  - `UPDATE_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles"`; files `last-check` (epoch seconds, one line) and `updates` (only `item` and `note` lines).
  - `updates_check_main` (mode `--check-updates`): takes `flock -n` on `$UPDATE_CACHE_DIR/check.lock` (another check running → exit 0 silently); runs `env_load_tools` and `updates_collect`; writes `updates` atomically (temp + `mv`); always writes `last-check`, also when collection failed; prints a human summary; exit 0.
  - `updates_upgrade_main` (mode `--upgrade`): for each id in `UPDATE_IDS` order, live `_outdated`; detail line → `<id>_upgrade` or `<id>_apply`, logs `upgraded: <id> (<detail>)` or `failed: <id>` (sets `FAILED=1`, continues); `skip` → `skipped: <id> (<reason>)`; non-zero → `unknown: <id>`; then every `_always_upgrade` id is applied (`upgraded: <id> (always)`); then prints notices; removes `updates`; returns. (The dotfiles re-exec step is added in Task 2.)
  - `apt_upgradable_notice` → `apt list --upgradable` (substitutable via `APT_CMD`, default `apt`), counts lines containing `upgradable from`, prints `N apt packages upgradable (sudo apt upgrade)` when N > 0. Capture output first, then count (no `producer | grep` under pipefail; see #54).
  - `env_step` in `--check`: after the status line, if `${id}_outdated` is defined and status is `ok`, a detail line prints `outdated: <id> (<detail>)`. Not counted, does not change the exit code.
- Produces (tools): `tool_lazygit_outdated`, `tool_lazydocker_outdated`, `tool_procs_outdated` (installed from `<tool> --version`, latest from `gh_latest_tag <repo>`); `tool_neovim_notice` (latest from `gh_latest_tag neovim/neovim`; prints `neovim <latest> available, pinned <NVIM_VERSION>` when newer than the pin).
- `install.sh`: `--check-updates` and `--upgrade` are mutually exclusive with each other and with `--check`, `--dry-run`, `--only`, `--enable-dev` (usage + exit 2).

- [ ] **Step 1: Write the failing tests** in `tests/test_updates.sh` (reuse `setup_home`, `setup_env_shims`, `SHIM_CURL_MAP` fixtures as in `tests/test_env_release_tools.sh`; fake installed binaries print a version):
  - `test_version_newer`: `version_newer 0.44.1 0.45.0` → 0; `version_newer 0.45.0 v0.45.0` → 1; `version_newer "uv 0.5.1 (abc 2024-01-01)" 0.5.1` → 1; `version_newer 1.2.3 bun-v1.2.5` → 0; `version_newer 1.10.0 1.9.0` → 1.
  - `test_check_updates_lists_outdated_release_tool`: lazygit prints `version=0.44.1`, API tag `v0.45.0`; `install.sh --check-updates` → exit 0, `updates` contains `item tool_lazygit 0.44.1 → 0.45.0`, `last-check` holds a number.
  - `test_check_updates_current_tool_not_listed`: lazygit 0.45.0, tag `v0.45.0` → no `tool_lazygit` line in `updates`.
  - `test_check_updates_offline_writes_last_check`: `SHIM_FAIL=curl` → exit 0, `updates` has no `item` line, `last-check` written, output contains `unknown: tool_lazygit`.
  - `test_check_updates_missing_tool_skipped`: no lazygit binary → no `tool_lazygit` line anywhere in the output or cache.
  - `test_check_updates_apt_notice`: `SHIM_APT_UPGRADABLE=12` → `updates` contains `note 12 apt packages upgradable (sudo apt upgrade)`; no `sudo` line in `calls.log`.
  - `test_check_updates_neovim_pin_notice`: nvim reports `NVIM v0.12.7`, tag `v0.12.8` → `note neovim 0.12.8 available, pinned 0.12.7`; `install-nvim.sh` never called.
  - `test_upgrade_applies_only_outdated`: lazygit outdated, procs current → `calls.log` downloads the lazygit asset and not the procs asset; output `upgraded: tool_lazygit`; `updates` removed.
  - `test_upgrade_failure_continues`: lazygit asset download fails, lazydocker outdated → exit 1, `failed: tool_lazygit`, `upgraded: tool_lazydocker`.
  - `test_check_shows_outdated_without_changing_exit`: aligned machine + lazygit outdated → `install.sh --check` exit 0, output contains `outdated: tool_lazygit (0.44.1 → 0.45.0)` and `aligned`.
  - `test_update_flags_exclusive`: `--upgrade --check`, `--check-updates --only env`, `--upgrade --dry-run` → exit 2.

- [ ] **Step 2: Run them, verify they fail**
  Run: `tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_(version_newer|check_updates|upgrade|check_shows|update_flags)'`
  Expected: every listed test FAIL.

- [ ] **Step 3: Implement** `lib/updates.sh`, the flags in `install.sh`, the `env_step` check line, the tool functions, and the `apt` shim per the Interfaces block. The new modes run after `env_platform_gate` (exit 2 on unsupported platforms, as today) and put the same dirs on PATH as `env_main`.

- [ ] **Step 4: Run the whole suite and shellcheck**
  Run: `tests/run.sh | grep -c '^FAIL'` → `1` (only the known `test_second_run_quiet`); `shellcheck install.sh lib/*.sh tools/*.sh` → no new warnings vs `main`.

- [ ] **Step 5: Commit**
  `git commit -m "feat(updates): update check framework, --check-updates and --upgrade"`

---

### Task 2: Git components — dotfiles repo (first, with re-exec), oh-my-zsh, zsh plugins

**Files:**
- Modify: `lib/updates.sh` (dotfiles component, re-exec step), `lib/env.sh` (`oh_my_zsh_outdated/_upgrade`, `zsh_plugins_outdated/_upgrade`)
- Test: `tests/test_updates_git.sh` (real `git` on throwaway repos under `$TEST_HOME`: a bare "origin" plus clones; no network)

**Interfaces:**
- Consumes: Task 1 contract, `UPDATE_IDS`, `updates_upgrade_main`.
- Produces:
  - `git_behind <dir>` → `git -C <dir> fetch -q`, prints the count of `HEAD..@{u}`; returns 1 on fetch error. `git_ahead <dir>` → count of `@{u}..HEAD` (after a fetch).
  - `dotfiles_status` → `ok` when `$REPO_ROOT` is on `main` and `git status --porcelain --untracked-files=no` is empty; otherwise `skipped not on main` / `skipped local changes`.
  - `dotfiles_outdated` → `<N> commits` when behind and not ahead; `skip diverged from origin/main` when both; nothing when current. Note: `updates_collect` must turn a non-ok `dotfiles_status` into a `skip dotfiles <reason>` line (not silence), since the user cares why the repo was not updated.
  - `dotfiles_upgrade` → `git -C "$REPO_ROOT" pull --ff-only -q`.
  - Re-exec in `updates_upgrade_main`: when `DOTFILES_UPGRADE_REEXEC` is unset and `dotfiles_outdated` prints a detail and `dotfiles_upgrade` succeeds → `exec env DOTFILES_UPGRADE_REEXEC=1 "$REPO_ROOT/install.sh" --upgrade`. When `DOTFILES_UPGRADE_REEXEC=1`: skip the dotfiles item, run the normal install (`env_main` then `agents_main`, as a plain run) first, then the component upgrades. If the pull fails: `failed: dotfiles`, continue with the old code.
  - `oh_my_zsh_outdated` (`$HOME/.oh-my-zsh`) and `zsh_plugins_outdated` (each `ZSH_PLUGINS` clone; detail e.g. `zsh-autosuggestions 2 commits`); `_upgrade` = `git pull --ff-only -q` in each clone that is behind.

- [ ] **Step 1: Write the failing tests**
  - `test_dotfiles_behind_listed_first`: clone 3 commits behind origin → `updates` first `item` line is `item dotfiles 3 commits`.
  - `test_dotfiles_skip_local_changes`: tracked file modified → `skip dotfiles local changes` in output; `upgrade` leaves `HEAD` unchanged.
  - `test_dotfiles_skip_not_main`: clone on branch `wip` → `skipped: dotfiles (not on main)`; no pull.
  - `test_dotfiles_skip_diverged`: one local commit + one remote commit → `skip diverged from origin/main`; after `--upgrade` the local commit is still `HEAD` (no merge commit).
  - `test_upgrade_reexecs_once_after_pull`: behind clone whose new remote commit adds a marker line to `install.sh` (prints `REEXEC-MARK`) → `--upgrade` output contains `REEXEC-MARK` exactly once and exits (no loop).
  - `test_upgrade_reexec_runs_normal_install_first`: after re-exec, the output contains an `unchanged:` env line before the first `upgraded:` line.
  - `test_omz_and_plugin_behind_upgraded`: `~/.oh-my-zsh` and `zsh-autosuggestions` clones 1 commit behind → both listed; after `--upgrade` both `HEAD`s equal their upstream.

- [ ] **Step 2: Run them, verify they fail**
  Run: `tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_(dotfiles|upgrade_reexec|omz)'` → all FAIL.

- [ ] **Step 3: Implement** per the Interfaces block. The test copy of the repo must be a real git clone so `REPO_ROOT` is a work tree (build it from `git ls-files` of the real repo into a temp bare origin).

- [ ] **Step 4: Run the whole suite and shellcheck** (same commands and expectations as Task 1).

- [ ] **Step 5: Commit**
  `git commit -m "feat(updates): dotfiles repo, oh-my-zsh and zsh plugins update check"`

---

### Task 3: Remaining tools — uv, bun, opencode, herdr, herdr-core, serena, nvm, Node LTS

**Files:**
- Modify: `tools/uv.sh`, `tools/bun.sh`, `tools/opencode.sh`, `tools/herdr.sh`, `tools/herdr-core.sh`, `tools/serena.sh`, `tools/nvm.sh`
- Test: `tests/test_updates_tools.sh`

**Interfaces:**
- Consumes: Task 1 contract and `version_newer`.
- Produces: per tool, either `tool_<name>_outdated` (+ optional `tool_<name>_upgrade`) or the marker `tool_<name>_always_upgrade`. Before writing each one, verify the real version command output and the real "latest" source (GitHub release of the tool, the vendor's version endpoint, or PyPI JSON), and record both in the tool file header with the date, as the existing headers do. Expected starting points, to confirm:
  - uv: `uv --version` vs `gh_latest_tag astral-sh/uv`; upgrade `_apply` (or `uv self update`, if it respects `UV_NO_MODIFY_PATH` — verify).
  - bun: `bun --version` vs `gh_latest_tag oven-sh/bun` (tags `bun-vX.Y.Z`); upgrade `_apply` (keeps the `SHELL=/bin/sh` protection; `test_bun_does_not_touch_zshrc` must still pass).
  - opencode, herdr, herdr-core: find a reliable latest-version source; if none exists for a tool, give it `tool_<name>_always_upgrade` (user decision, spec option B) and say so in its header.
  - serena: installed version from `uv tool list` (`serena-agent vX`), latest from PyPI JSON `https://pypi.org/pypi/serena-agent/json` including prereleases (the installer uses `--prerelease allow`); upgrade `uv tool upgrade --prerelease allow serena-agent` (verify flags with context7 / `uv tool upgrade --help`).
  - nvm: `nvm --version` vs `gh_latest_tag nvm-sh/nvm`; upgrade `_apply`.
  - Node LTS, as a separate id `tool_node_lts` in `UPDATE_IDS` right after `tool_nvm` (defined in `tools/nvm.sh`; no `_status`/`_apply` in `ENV_TOOLS`, update-only): `nvm version "lts/*"` vs `nvm version-remote --lts`; upgrade `nvm install --lts --reinstall-packages-from=current` then `nvm alias default 'lts/*'` (so `env_path_nvm` and new shells use the new LTS; planner's call).

- [ ] **Step 1: Write the failing tests** (version-printing shims for each binary; `SHIM_CURL_MAP` fixtures for API/PyPI):
  - `test_outdated_equal_versions_silent`: every tool reports the same version as its latest source → no `item` line for any of them.
  - `test_outdated_each_tool_listed`: every tool with `_outdated` one patch behind → one `item tool_<name>` line each, detail `<installed> → <latest>` with normalized numbers.
  - `test_always_upgrade_tools_reapplied`: for each tool with `_always_upgrade` (as decided in Step 3), `--upgrade` with nothing else outdated still fetches its installer URL and logs `upgraded: tool_<name> (always)`; `--check-updates` never lists it.
  - `test_node_lts_upgrade_sets_default`: nvm shim records calls; LTS behind → calls contain `install --lts --reinstall-packages-from=current` then `alias default lts/*`.
  - `test_serena_upgrade_allows_prerelease`: serena behind → `calls.log` contains `tool upgrade --prerelease allow serena-agent`.

- [ ] **Step 2: Run them, verify they fail**
  Run: `tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_(outdated|always_upgrade|node_lts|serena_upgrade)'` → all FAIL.

- [ ] **Step 3: Implement** per the Interfaces block; adjust `test_always_upgrade_tools_reapplied`'s tool list to the decision made per tool, and report the decision for each of opencode, herdr, herdr-core.

- [ ] **Step 4: Run the whole suite and shellcheck** (same as Task 1).

- [ ] **Step 5: Commit**
  `git commit -m "feat(updates): version checks for curl, uv-tool and nvm managed tools"`

---

### Task 4: Shell hook and `.zshrc`

**Files:**
- Create: `shell/zsh/update-check.zsh`
- Modify: `shell/zsh/.zshrc` (activate `zstyle ':omz:update' mode disabled` before `source $ZSH/oh-my-zsh.sh`; source the hook immediately before the SDKMAN comment block)
- Test: `tests/test_update_hook.sh` (runs `zsh -f` against a temp copy of the hook; zsh must be installed: if `zsh` is missing the test FAILS with a clear message, it does not skip)

**Interfaces:**
- Consumes: `install.sh --check-updates` / `--upgrade` (Tasks 1–3), cache files `last-check` and `updates` (format from Task 1).
- Produces: `.zshrc` line `source "${${(%):-%x}:A:h}/update-check.zsh"` (resolves the `~/.zshrc` link to the repo dir; no hard-coded path). The hook defines and calls one function `dotfiles_update_check`. Environment knobs:
  - `DOTFILES_UPDATE=off` → do nothing.
  - `DOTFILES_UPDATE_DAYS` (default `1`), `DOTFILES_UPDATE_TIMEOUT` (default `30` seconds).
  - `DOTFILES_INSTALL` (default: `install.sh` two dirs above the hook file) — tests point it to a stub.
  - `DOTFILES_UPDATE_TTY=1` → treat the shell as interactive with TTYs (tests only; document it as such in the file).
- Behavior, in order: return unless (`[[ -o interactive ]]` and `-t 0` and `-t 1`) or `DOTFILES_UPDATE_TTY=1`. If `updates` has `item` lines: take a non-blocking lock with `zsystem flock -t 0` on `$cache/prompt.lock` (released when the shell dies; another shell holding it → return silently), print the list in the spec's format (`[dotfiles] updates available:`, items, `note:` lines), ask `Update now? [Y/n]` with `read -t $DOTFILES_UPDATE_TIMEOUT`: `y`/`Y`/empty → run `"$DOTFILES_INSTALL" --upgrade` in the foreground; `n`/`N` → remove `updates`; timeout → print a newline, keep `updates`. If `updates` has only `note` lines: print them once, remove `updates`. Else if `last-check` is missing or older than the interval (`EPOCHSECONDS` from `zsh/datetime`): start `"$DOTFILES_INSTALL" --check-updates >/dev/null 2>&1 &!` and print nothing.

- [ ] **Step 1: Write the failing tests** (`DOTFILES_INSTALL` stub appends its arguments to `calls.log`; `XDG_CACHE_HOME` under `$TEST_HOME`):
  - `test_hook_noop_when_not_interactive`: `zsh -f -c 'source hook'` without `DOTFILES_UPDATE_TTY`, stale `last-check` → no output, `calls.log` empty after 1 s.
  - `test_hook_starts_background_check_when_stale`: TTY knob, no `last-check` → no output; within 2 s `calls.log` contains `--check-updates`.
  - `test_hook_no_check_when_fresh`: `last-check` = now → `calls.log` stays empty.
  - `test_hook_prompt_yes_runs_upgrade`: `updates` = `item tool_lazygit 0.44.1 → 0.45.0` + a note; stdin `y` → output contains `[dotfiles] updates available:`, `lazygit` detail and `note:`; `calls.log` contains `--upgrade`.
  - `test_hook_prompt_no_clears_cache`: stdin `n` → no `--upgrade`, `updates` removed.
  - `test_hook_prompt_timeout_keeps_cache`: `DOTFILES_UPDATE_TIMEOUT=1`, stdin open but silent (e.g. `sleep 3 |`) → no `--upgrade`, `updates` still present.
  - `test_hook_silent_when_cache_has_no_items`: empty `updates`, fresh `last-check` → no output at all.
  - `test_hook_notes_only_printed_once`: `updates` with only a note → printed, file removed, a second run prints nothing.
  - `test_hook_stale_lock_file_does_not_block`: `prompt.lock` exists with no holder → prompt still shown.
  - `test_hook_opt_out`: `DOTFILES_UPDATE=off` → nothing printed or started.
  - `test_zshrc_sdkman_lines_last`: the last two non-empty lines of `shell/zsh/.zshrc` are the `export SDKMAN_DIR=` line and the `sdkman-init.sh` source line.
  - `test_zshrc_omz_update_disabled_before_source`: an uncommented `zstyle ':omz:update' mode disabled` line appears before `source $ZSH/oh-my-zsh.sh`; the hook source line appears after `load_exports` and before the SDKMAN block.

- [ ] **Step 2: Run them, verify they fail**
  Run: `tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_(hook|zshrc)_'` → all FAIL.

- [ ] **Step 3: Implement** the hook and the two `.zshrc` edits per the Interfaces block (verify `zsystem flock` options in `man zshmodules` on this machine).

- [ ] **Step 4: Run the whole suite** (same as Task 1; `shellcheck` does not apply to the zsh file — run `zsh -n shell/zsh/update-check.zsh shell/zsh/.zshrc` → no output).

- [ ] **Step 5: Commit**
  `git commit -m "feat(shell): propose dotfiles and tool updates at interactive shell start"`

---

### Task 5: User manual and README

**Files:**
- Create: `docs/user-manual.md`
- Modify: `README.md` (overview + link; detail moves to the manual)

**Interfaces:**
- Consumes: the final behavior of Tasks 1–4 (read the code, not this plan, for exact flags, messages and knobs).

- [ ] **Step 1: Write `docs/user-manual.md`** with these sections: Quick start; `install.sh` modes and flags (all of them, incl. `--check-updates` and `--upgrade`, exit codes, mutually exclusive combinations); `--check` statuses (`ok`, `missing`, `drift`, `skipped`, `outdated`); Automatic update check (when it runs, interval, background check, prompt and timeout, yes/no/timeout effects, notices, opt-out and knobs, cache location, what happens to the dotfiles repo and why it may be skipped, the sudo case after a pull); Software components — one table row per managed component (apt packages as a group, gh and Docker repositories, every `ENV_TOOLS` tool, Node LTS, oh-my-zsh, zsh plugins and theme, `.zshrc`, login shell, the agents component items): purpose, install location, how installed, how its version is checked, how it is upgraded (or notice-only / always-upgrade / self-updating / not upgraded); Troubleshooting (offline, GitHub rate limit and `GITHUB_TOKEN`, stale shells after a token change, lock). English, concise technical register.

- [ ] **Step 2: Update `README.md`**: add a "User manual" link near the top; replace the detailed "Tools" table and the per-flag detail with a short overview pointing to the manual; add the two new flags to the flag block; keep the developer-facing sections (repo layout, adding a tool — now also mentioning `_outdated`/`_upgrade`/`_always_upgrade`/`_notice` — tests, rule layers) in the README.

- [ ] **Step 3: Verify**: every `install.sh --help` flag appears in the manual (`for f in $(install.sh --help | grep -o -- '--[a-z-]*' | sort -u); do grep -q -- "$f" docs/user-manual.md || echo "missing $f"; done` → no output); every `ENV_TOOLS` name appears in the manual's components table; every relative link in README and manual resolves to an existing file.

- [ ] **Step 4: Commit**
  `git commit -m "docs: user manual with update check and component inventory"`
